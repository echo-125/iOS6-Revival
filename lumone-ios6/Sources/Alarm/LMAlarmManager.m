#import "LMAlarmManager.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "LMLibraryService.h"
#import "LMLocalMusicService.h"
#import "LMNetEaseProvider.h"
#import "LMPlaylist.h"
#import "LMTrack.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingCenter.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

NSString *const kLMAlarmDidStartPlaybackNotification = @"LMAlarmDidStartPlaybackNotification";
static NSString *const kLMAlarmFlagKey = @"lumone_alarm";

@interface LMAlarmManager ()
@property (nonatomic, strong) AVAudioPlayer *ringPlayer;
@property (nonatomic, assign) BOOL previewRinging;
@property (nonatomic, assign) CFAbsoluteTime lastTriggerAt;
@property (nonatomic, assign) NSInteger triggerCount;
// Cancellation generation for the async retry chains. Bumping it invalidates
// every attempt/retry block already in flight, so a second trigger (or a
// disabled alarm) cannot be overwritten by a stale chain finishing late.
@property (nonatomic, assign) NSUInteger triggerGeneration;
// Background assertion held from trigger until the first track actually starts
// (or the ring fallback takes over). Without it iOS suspends the app mid-resolve
// and the alarm plays nothing at all.
@property (nonatomic, assign) UIBackgroundTaskIdentifier backgroundTask;
@property (nonatomic, assign) BOOL firstTrackWatchActive;
@property (nonatomic, copy) NSString *firstTrackKey;
@property (nonatomic, assign) NSUInteger firstTrackWatchGeneration;
@end

@implementation LMAlarmManager

+ (instancetype)shared {
	static LMAlarmManager *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ shared = [[LMAlarmManager alloc] init]; });
	return shared;
}

- (BOOL)enabled {
	return [[NSUserDefaults standardUserDefaults] boolForKey:@"lumone.alarm.enabled"];
}

- (NSInteger)alarmMinutes {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	// 0 is a valid value: it is midnight (00:00). Only a genuinely absent key
	// means "unset", so test for presence rather than for m > 0, which silently
	// promoted every midnight alarm to 07:00.
	if ([d objectForKey:@"lumone.alarm.minutes"] == nil) {
		return 7 * 60;
	}
	NSInteger m = [d integerForKey:@"lumone.alarm.minutes"];
	if (m < 0 || m >= 1440) {
		return 7 * 60;
	}
	return m;
}

- (BOOL)repeatDaily {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	if ([d objectForKey:@"lumone.alarm.repeatDaily"] != nil) {
		return [d boolForKey:@"lumone.alarm.repeatDaily"];
	}
	if ([d objectForKey:@"lumone.alarm.repeat"] != nil) {
		return ([d integerForKey:@"lumone.alarm.repeat"] == 0);
	}
	return YES;
}

- (void)setRepeatDaily:(BOOL)repeat {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:repeat forKey:@"lumone.alarm.repeatDaily"];
	[d setInteger:(repeat ? 0 : 1) forKey:@"lumone.alarm.repeat"];
	[d synchronize];
	// The repeat flag is baked into the scheduled notification (repeatInterval),
	// so switching modes without re-scheduling leaves the old cadence in place:
	// picking "仅一次" still fired every day.
	if ([self enabled]) {
		[self scheduleWithMinutes:[self alarmMinutes] repeatDaily:repeat];
	}
}

- (LMAlarmSourceType)sourceType {
	NSInteger raw = [[NSUserDefaults standardUserDefaults] integerForKey:@"lumone.alarm.sourceType"];
	if (raw < LMAlarmSourceDaily || raw > LMAlarmSourceLocal) {
		return LMAlarmSourceDaily;
	}
	return (LMAlarmSourceType)raw;
}

- (NSString *)playlistId {
	return [[NSUserDefaults standardUserDefaults] stringForKey:@"lumone.alarm.playlistId"] ?: @"";
}

- (NSString *)sourceName {
	return [[NSUserDefaults standardUserDefaults] stringForKey:@"lumone.alarm.sourceName"] ?: @"";
}

- (void)setAlarmSourceType:(LMAlarmSourceType)type
				playlistId:(NSString *)playlistId
				sourceName:(NSString *)sourceName {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setInteger:type forKey:@"lumone.alarm.sourceType"];
	if ([playlistId length] > 0) {
		[d setObject:playlistId forKey:@"lumone.alarm.playlistId"];
	} else {
		[d removeObjectForKey:@"lumone.alarm.playlistId"];
	}
	if ([sourceName length] > 0) {
		[d setObject:sourceName forKey:@"lumone.alarm.sourceName"];
	} else {
		[d removeObjectForKey:@"lumone.alarm.sourceName"];
	}
	[d synchronize];
	if (self.enabled) {
		[self scheduleWithMinutes:self.alarmMinutes repeatDaily:self.repeatDaily];
	}
}

- (NSString *)sourceDisplayName {
	switch (self.sourceType) {
		case LMAlarmSourcePersonalFM: return @"私人 FM";
		case LMAlarmSourceIntelligence: return @"心动模式";
		case LMAlarmSourceLocal: return @"本地曲库";
		case LMAlarmSourcePlaylist:
			return ([self.sourceName length] > 0) ? self.sourceName : @"指定歌单";
		case LMAlarmSourceDaily:
		default:
			return @"每日推荐";
	}
}

- (BOOL)isPreviewRinging {
	return self.previewRinging && self.ringPlayer != nil && self.ringPlayer.isPlaying;
}

- (void)removeScheduledNotifications {
	for (UILocalNotification *n in [[UIApplication sharedApplication] scheduledLocalNotifications]) {
		id flag = [n.userInfo objectForKey:kLMAlarmFlagKey];
		if ([flag respondsToSelector:@selector(boolValue)] && [flag boolValue]) {
			[[UIApplication sharedApplication] cancelLocalNotification:n];
		}
	}
}

- (void)scheduleWithMinutes:(NSInteger)minutes repeatDaily:(BOOL)repeat {
	[self removeScheduledNotifications];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:YES forKey:@"lumone.alarm.enabled"];
	[d setInteger:minutes forKey:@"lumone.alarm.minutes"];
	[d setBool:repeat forKey:@"lumone.alarm.repeatDaily"];
	[d setInteger:(repeat ? 0 : 1) forKey:@"lumone.alarm.repeat"];
	[d synchronize];

	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDate *now = [NSDate date];
	NSDateComponents *today = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit) fromDate:now];
	today.hour = minutes / 60;
	today.minute = minutes % 60;
	today.second = 0;
	NSDate *fire = [cal dateFromComponents:today];
	if ([fire timeIntervalSinceDate:now] <= 0) {
		// Add one *calendar* day, not 86400 seconds: across a DST boundary the
		// fixed 24h offset lands on the wrong wall-clock time (or skips/repeats
		// an hour), so the alarm fires an hour early or late.
		NSDateComponents *oneDay = [[NSDateComponents alloc] init];
		oneDay.day = 1;
		NSDate *next = [cal dateByAddingComponents:oneDay toDate:fire options:0];
		if (next != nil) {
			fire = next;
		} else {
			fire = [fire dateByAddingTimeInterval:24 * 3600];
		}
	}

	UILocalNotification *n = [[UILocalNotification alloc] init];
	n.fireDate = fire;
	n.timeZone = [NSTimeZone localTimeZone];
	n.alertBody = [NSString stringWithFormat:@"Lumone 闹钟 · %@", [self sourceDisplayName]];
	n.alertAction = @"打开";
	n.soundName = @"alarm_fallback.caf";
	n.userInfo = @{kLMAlarmFlagKey: @YES};
	if (repeat) n.repeatInterval = NSDayCalendarUnit;
	[[UIApplication sharedApplication] scheduleLocalNotification:n];
	LMLog(@"alarm: scheduled %02ld:%02ld repeat=%d src=%@ fire=%@", (long)(minutes/60), (long)(minutes%60),
		repeat, [self sourceDisplayName], fire);
}

- (void)cancel {
	[self removeScheduledNotifications];
	[[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"lumone.alarm.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
	LMLog(@"alarm: cancelled");
}

#pragma mark - trigger chain

- (void)beginBackgroundAssertion {
	// Re-entrant: a second trigger while the first is still resolving just keeps
	// the existing assertion alive.
	if (self.backgroundTask != UIBackgroundTaskInvalid) {
		return;
	}
	UIApplication *app = [UIApplication sharedApplication];
	__weak LMAlarmManager *weakSelf = self;
	self.backgroundTask = [app beginBackgroundTaskWithExpirationHandler:^{
		LMAlarmManager *self_ = weakSelf;
		if (self_ == nil) return;
		LMLog(@"alarm: background assertion expired");
		dispatch_async(dispatch_get_main_queue(), ^{
			[self_ endBackgroundAssertion];
		});
	}];
}

- (void)endBackgroundAssertion {
	if (self.backgroundTask == UIBackgroundTaskInvalid) {
		return;
	}
	UIBackgroundTaskIdentifier task = self.backgroundTask;
	self.backgroundTask = UIBackgroundTaskInvalid;
	[[UIApplication sharedApplication] endBackgroundTask:task];
}

// Watches for the first track actually starting. The coordinator plays
// asynchronously; if the very first item fails to resolve or the player errors
// out, nothing has been heard yet, so we degrade to the local library and then
// to the bundled ring instead of leaving the user in silence.
- (void)beginFirstTrackWatch {
	NSString *key = [[[LMPlaybackCoordinator shared] currentTrack] globalKey];
	self.firstTrackKey = key;
	self.firstTrackWatchGeneration = self.triggerGeneration;
	self.firstTrackWatchActive = YES;
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(handlePlaybackFailure:)
		name:kLMPlaybackDidFailNotification object:nil];
	__weak LMAlarmManager *weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			LMAlarmManager *self_ = weakSelf;
			if (self_ == nil || !self_.firstTrackWatchActive) return;
			// Playback never even started within 10s: treat as a silent failure.
			[self_ handleFirstTrackFailure:@"timeout"];
		});
}

- (void)stopFirstTrackWatch {
	if (!self.firstTrackWatchActive) return;
	self.firstTrackWatchActive = NO;
	[[NSNotificationCenter defaultCenter] removeObserver:self
		name:kLMPlaybackDidFailNotification object:nil];
}

- (void)handlePlaybackFailure:(NSNotification *)note {
	NSDictionary *info = [note userInfo];
	NSString *key = [info objectForKey:@"globalKey"];
	if ([key isKindOfClass:[NSString class]] && [key length] > 0 &&
		![key isEqualToString:(self.firstTrackKey ?: @"")]) {
		return; // A later track failed; the alarm already made sound.
	}
	[self handleFirstTrackFailure:@"playback error"];
}

- (void)handleFirstTrackFailure:(NSString *)reason {
	if (!self.firstTrackWatchActive) return;
	if (self.firstTrackWatchGeneration != self.triggerGeneration) return;
	[self stopFirstTrackWatch];
	LMLog(@"alarm: first track failed (%@) -> degrading", reason);
	[self fallbackLocal];
}

- (void)startAlarmQueue:(NSArray *)tracks context:(NSString *)queueContext sourceLabel:(NSString *)label {
	if ([tracks count] == 0) return;
	[LMPlaybackCoordinator shared].queueContext = queueContext;
	[[LMPlaybackCoordinator shared] setQueue:tracks startIndex:0];
	[[LMPlaybackCoordinator shared] play];
	[self stopFallbackRing];
	self.lastSource = label;
	// Audio is on its way: start listening for a first-track failure and hold
	// the background assertion until the coordinator reports real playback.
	[self beginFirstTrackWatch];
	dispatch_async(dispatch_get_main_queue(), ^{
		[[NSNotificationCenter defaultCenter] postNotificationName:kLMAlarmDidStartPlaybackNotification
			object:self];
	});
}

- (void)handleAlarmTrigger {
	CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
	if (self.lastTriggerAt > 0.0 && (now - self.lastTriggerAt) < 30.0) {
		LMLog(@"alarm: debounced (30s)");
		return;
	}
	self.lastTriggerAt = now;
	self.triggerCount += 1;
	// Invalidate every attempt/retry block still in flight from a previous
	// trigger before starting a new chain.
	self.triggerGeneration += 1;
	LMLog(@"alarm: trigger #%ld source=%@ gen=%lu", (long)self.triggerCount,
		[self sourceDisplayName], (unsigned long)self.triggerGeneration);

	[[LMPlaybackCoordinator shared] cancelSleepTimer];
	[self stopFirstTrackWatch];
	[self stopFallbackRing];
	// Hold the app awake from the moment of the trigger: resolving a playback
	// URL needs the network, and without the assertion iOS suspends us before
	// the first note.
	[self beginBackgroundAssertion];

	// One-shot alarms self-disable after firing.
	if (!self.repeatDaily) {
		[[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"lumone.alarm.enabled"];
		[[NSUserDefaults standardUserDefaults] synchronize];
	}

#ifdef LM_ENABLE_AUTOTEST
	if (self.debugForceDailyFailure) {
		[self fallbackLocal];
		return;
	}
#endif
	switch (self.sourceType) {
		case LMAlarmSourcePersonalFM:
			[self attemptFM:0];
			break;
		case LMAlarmSourceIntelligence:
			[self attemptIntelligence:0];
			break;
		case LMAlarmSourcePlaylist:
			if ([self.playlistId length] > 0) {
				[self attemptPlaylist:0];
			} else {
				[self attemptDaily:0];
			}
			break;
		case LMAlarmSourceLocal:
			[self fallbackLocal];
			break;
		case LMAlarmSourceDaily:
		default:
			[self attemptDaily:0];
			break;
	}
}

- (void)attemptDaily:(NSInteger)attempt {
	NSUInteger gen = self.triggerGeneration;
	__weak LMAlarmManager *weakSelf = self;
	[[LMLibraryService shared] fetchDailyRecommendWithCompletion:^(NSArray *tracks, NSError *error) {
		(void)error;
		LMAlarmManager *self_ = weakSelf;
		if (self_ == nil || gen != self_.triggerGeneration) return;
		if ([tracks count] > 0) {
			[self_ startAlarmQueue:tracks context:nil sourceLabel:@"每日推荐"];
			LMLog(@"alarm: level1 daily recommend (%lu tracks)", (unsigned long)[tracks count]);
			return;
		}
		if (attempt < 3) {
			LMLog(@"alarm: daily unavailable, retry %ld", (long)(attempt + 1));
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
					LMAlarmManager *s = weakSelf;
					if (s == nil || gen != s.triggerGeneration) return;
					[s attemptDaily:attempt + 1];
				});
			return;
		}
		[self_ fallbackLocal];
	}];
}

- (void)attemptFM:(NSInteger)attempt {
	NSUInteger gen = self.triggerGeneration;
	__weak LMAlarmManager *weakSelf = self;
	[[LMLibraryService shared] fetchPersonalFMWithCompletion:^(NSArray *tracks, NSError *error) {
		(void)error;
		LMAlarmManager *self_ = weakSelf;
		if (self_ == nil || gen != self_.triggerGeneration) return;
		if ([tracks count] > 0) {
			[self_ startAlarmQueue:tracks context:@"fm" sourceLabel:@"私人 FM"];
			LMLog(@"alarm: level1 personal fm (%lu tracks)", (unsigned long)[tracks count]);
			return;
		}
		if (attempt < 3) {
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
					LMAlarmManager *s = weakSelf;
					if (s == nil || gen != s.triggerGeneration) return;
					[s attemptFM:attempt + 1];
				});
			return;
		}
		[self_ fallbackLocal];
	}];
}

- (void)attemptIntelligence:(NSInteger)attempt {
	NSUInteger gen = self.triggerGeneration;
	__weak LMAlarmManager *weakSelf = self;
	void (^retryOrFallback)(void) = ^{
		LMAlarmManager *self_ = weakSelf;
		if (self_ == nil || gen != self_.triggerGeneration) return;
		if (attempt < 3) {
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
					LMAlarmManager *s = weakSelf;
					if (s == nil || gen != s.triggerGeneration) return;
					[s attemptIntelligence:attempt + 1];
				});
		} else {
			[self_ fallbackLocal];
		}
	};
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:30
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			(void)hasMore;
			LMAlarmManager *self_ = weakSelf;
			if (self_ == nil || gen != self_.triggerGeneration) return;
			if (error != nil || [playlists count] == 0) {
				retryOrFallback();
				return;
			}
			LMPlaylist *likedList = nil;
			for (LMPlaylist *pl in playlists) {
				if ([pl isLikedSongsList]) { likedList = pl; break; }
			}
			if (likedList == nil) likedList = [playlists objectAtIndex:0];
			long long pid = [likedList.playlistId longLongValue];
			[[LMNetEaseProvider shared] fetchLikedTrackIDsWithCompletion:^(NSSet *likedIds, NSError *idErr) {
				(void)idErr;
				LMAlarmManager *s = weakSelf;
				if (s == nil || gen != s.triggerGeneration) return;
				NSArray *allIds = [likedIds allObjects];
				if ([allIds count] > 0) {
					NSNumber *seed = [allIds objectAtIndex:arc4random_uniform((uint32_t)[allIds count])];
					[[LMNetEaseProvider shared] fetchIntelligenceTracksWithSeedId:[seed longLongValue]
						playlistId:pid completion:^(NSArray *tracks, NSError *iErr) {
							(void)iErr;
							LMAlarmManager *s2 = weakSelf;
							if (s2 == nil || gen != s2.triggerGeneration) return;
							if ([tracks count] > 0) {
								[s2 startAlarmQueue:tracks context:nil sourceLabel:@"心动模式"];
								LMLog(@"alarm: level1 intelligence (%lu tracks)", (unsigned long)[tracks count]);
							} else {
								retryOrFallback();
							}
						}];
					return;
				}
				[[LMLibraryService shared] fetchPlaylistTracks:likedList.playlistId
					completion:^(NSArray *plTracks, NSError *plErr) {
						(void)plErr;
						LMAlarmManager *s3 = weakSelf;
						if (s3 == nil || gen != s3.triggerGeneration) return;
						if ([plTracks count] == 0) {
							retryOrFallback();
							return;
						}
						LMTrack *first = [plTracks objectAtIndex:0];
						[[LMNetEaseProvider shared] fetchIntelligenceTracksWithSeedId:first.trackId
							playlistId:pid completion:^(NSArray *tracks, NSError *iErr) {
								(void)iErr;
								LMAlarmManager *s4 = weakSelf;
								if (s4 == nil || gen != s4.triggerGeneration) return;
								if ([tracks count] > 0) {
									[s4 startAlarmQueue:tracks context:nil sourceLabel:@"心动模式"];
								} else {
									retryOrFallback();
								}
							}];
					}];
			}];
		}];
}

- (void)attemptPlaylist:(NSInteger)attempt {
	NSUInteger gen = self.triggerGeneration;
	NSString *pid = self.playlistId;
	NSString *label = ([self.sourceName length] > 0) ? self.sourceName : @"歌单";
	__weak LMAlarmManager *weakSelf = self;
	[[LMLibraryService shared] fetchPlaylistTracks:pid completion:^(NSArray *tracks, NSError *error) {
		(void)error;
		LMAlarmManager *self_ = weakSelf;
		if (self_ == nil || gen != self_.triggerGeneration) return;
		if ([tracks count] > 0) {
			[self_ startAlarmQueue:tracks context:nil sourceLabel:label];
			LMLog(@"alarm: level1 playlist %@ (%lu tracks)", label, (unsigned long)[tracks count]);
			return;
		}
		if (attempt < 3) {
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
					LMAlarmManager *s = weakSelf;
					if (s == nil || gen != s.triggerGeneration) return;
					[s attemptPlaylist:attempt + 1];
				});
			return;
		}
		[self_ fallbackLocal];
	}];
}

- (void)fallbackLocal {
#ifdef LM_ENABLE_AUTOTEST
	if (self.debugForceLocalFailure) {
		[self playFallbackRing];
		return;
	}
#endif
	NSArray *cached = [[LMLocalMusicService shared] allLocalTracks];
	if ([cached count] > 0) {
		NSUInteger startIdx = (NSUInteger)(arc4random() % [cached count]);
		[LMPlaybackCoordinator shared].queueContext = nil;
		[[LMPlaybackCoordinator shared] setQueue:cached startIndex:startIdx];
		[[LMPlaybackCoordinator shared] play];
		[self stopFallbackRing];
		self.lastSource = @"本地缓存";
		LMLog(@"alarm: level2 local cache (%lu tracks, start=%lu)", (unsigned long)[cached count],
			(unsigned long)startIdx);
		dispatch_async(dispatch_get_main_queue(), ^{
			[[NSNotificationCenter defaultCenter] postNotificationName:kLMAlarmDidStartPlaybackNotification
				object:self];
		});
		return;
	}
	[[LMLocalMusicService shared] refresh];
	NSArray *scanned = [[LMLocalMusicService shared] allLocalTracks];
	if ([scanned count] > 0) {
		[self startAlarmQueue:scanned context:nil sourceLabel:@"异步扫描"];
		LMLog(@"alarm: level3 async scan (%lu tracks)", (unsigned long)[scanned count]);
		return;
	}
	[self playFallbackRing];
}

- (void)playFallbackRing {
	// Idempotent entry: a preview, a retry and a real trigger can all race to the
	// fallback. Without stopping first we would leave the previous player
	// running and lose the reference to it.
	[self stopFallbackRing];
	NSURL *url = [[NSBundle mainBundle] URLForResource:@"alarm_fallback" withExtension:@"caf"];
	if (url == nil) {
		LMLog(@"alarm: fallback caf missing from bundle");
		self.lastSource = @"铃声缺失";
		[self endBackgroundAssertion];
		return;
	}
	NSError *playerError = nil;
	AVAudioPlayer *p = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&playerError];
	if (p == nil) {
		LMLog(@"alarm: fallback caf unreadable (%@)", playerError);
		self.lastSource = @"铃声缺失";
		[self endBackgroundAssertion];
		return;
	}
	// The fallback ring plays in the same AVAudioSession as the music engine. If
	// the session was never activated the player exists but stays silent, which
	// is precisely the "alarm fires but nothing is heard" report.
	[[LMNowPlayingCenter shared] activateAudioSession];
	p.numberOfLoops = -1;
	p.volume = 1.0;
	BOOL started = [p play];
	if (!started) {
		LMLog(@"alarm: fallback caf refused to play");
		self.lastSource = @"铃声播放失败";
		[self endBackgroundAssertion];
		return;
	}
	self.ringPlayer = p;
	self.lastSource = @"铃声降级";
	LMLog(@"alarm: level4 fallback ring");
	// The ring is audible now, so the background assertion has done its job.
	[self endBackgroundAssertion];
}

- (void)previewFallbackRing {
	self.previewRinging = YES;
	[self playFallbackRing];
}

- (void)resetTriggerDebounce { self.lastTriggerAt = 0.0; }

- (void)stopFallbackRing {
	self.previewRinging = NO;
	if (self.ringPlayer != nil) {
		[self.ringPlayer stop];
		self.ringPlayer = nil;
	}
}

@end
