#import "KMAlarmManager.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMLocalMusicService.h"
#import "KMPlayerManager.h"
#import "KMSessionStore.h"
#import "KMToast.h"

NSString *const kKMAlarmSettingsDidChangeNotification = @"KMAlarmSettingsDidChangeNotification";
NSString *const kKMAlarmShouldShowNowPlayingNotification = @"KMAlarmShouldShowNowPlayingNotification";
NSString *const kKMAlarmPlaybackStateDidChangeNotification = @"KMAlarmPlaybackStateDidChangeNotification";
NSString *const kKMAlarmUserInfoFlagKey = @"kumone_alarm";

static NSString *const kKMAlarmEnabledKey = @"kumone.alarm.enabled";
static NSString *const kKMAlarmHourKey = @"kumone.alarm.hour";
static NSString *const kKMAlarmMinuteKey = @"kumone.alarm.minute";
static NSString *const kKMAlarmRepeatDailyKey = @"kumone.alarm.repeatDaily";

static const NSTimeInterval kKMAlarmDebounceSeconds = 30.0;
static const NSTimeInterval kKMAlarmRetryIntervalSeconds = 3.0;
static const NSInteger kKMAlarmMaxAttempts = 4;
static const NSTimeInterval kKMAlarmBudgetSeconds = 12.0;

@interface KMAlarmManager ()
@property (nonatomic, assign) BOOL isAlarmRingingFallback;
@property (nonatomic, assign) BOOL isTriggering;
@property (nonatomic, assign) KMAlarmPlaybackSource lastPlaybackSource;
@property (nonatomic, copy) NSString *lastStatusMessage;
@property (nonatomic, assign) NSInteger lastAttemptCount;

@property (nonatomic, assign) CFAbsoluteTime lastTriggerAt;
@property (nonatomic, assign) CFAbsoluteTime triggerStartedAt;
@property (nonatomic, assign) NSUInteger triggerGeneration;

@property (nonatomic, strong) AVPlayer *fallbackPlayer;
@property (nonatomic, strong) AVPlayerItem *fallbackItem;
@end

@implementation KMAlarmManager

+ (instancetype)shared {
	static KMAlarmManager *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMAlarmManager alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
		if ([defaults objectForKey:kKMAlarmHourKey] == nil) {
			_alarmHour = 7;
		} else {
			_alarmHour = MAX(0, MIN(23, [defaults integerForKey:kKMAlarmHourKey]));
		}
		if ([defaults objectForKey:kKMAlarmMinuteKey] == nil) {
			_alarmMinute = 30;
		} else {
			_alarmMinute = MAX(0, MIN(59, [defaults integerForKey:kKMAlarmMinuteKey]));
		}
		if ([defaults objectForKey:kKMAlarmRepeatDailyKey] == nil) {
			_alarmRepeatDaily = YES;
		} else {
			_alarmRepeatDaily = [defaults boolForKey:kKMAlarmRepeatDailyKey];
		}
		_alarmEnabled = [defaults boolForKey:kKMAlarmEnabledKey];
		_lastStatusMessage = @"";
		[self syncExpiredOneShotStateIfNeeded];

		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handlePlayerTrackDidChange:)
													 name:kKMPlayerTrackDidChangeNotification
												   object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handlePlayerStateDidChange:)
													 name:kKMPlayerStateDidChangeNotification
												   object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleApplicationDidBecomeActive:)
													 name:UIApplicationDidBecomeActiveNotification
												   object:nil];
	}
	return self;
}

- (void)dealloc {
	[self stopFallbackRingtone];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Settings & persistence

- (void)saveDefaults {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults setBool:self.alarmEnabled forKey:kKMAlarmEnabledKey];
	[defaults setInteger:self.alarmHour forKey:kKMAlarmHourKey];
	[defaults setInteger:self.alarmMinute forKey:kKMAlarmMinuteKey];
	[defaults setBool:self.alarmRepeatDaily forKey:kKMAlarmRepeatDailyKey];
	[defaults synchronize];
}

- (void)setAlarmEnabled:(BOOL)enabled {
	if (_alarmEnabled == enabled) {
		return;
	}
	_alarmEnabled = enabled;
	[self saveDefaults];
	[self rescheduleNotification];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
														object:self];
}

- (void)setAlarmHour:(NSInteger)alarmHour {
	NSInteger clamped = MAX(0, MIN(23, alarmHour));
	if (_alarmHour == clamped) {
		return;
	}
	_alarmHour = clamped;
	[self saveDefaults];
	if (self.alarmEnabled) {
		[self rescheduleNotification];
	}
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
														object:self];
}

- (void)setAlarmMinute:(NSInteger)alarmMinute {
	NSInteger clamped = MAX(0, MIN(59, alarmMinute));
	if (_alarmMinute == clamped) {
		return;
	}
	_alarmMinute = clamped;
	[self saveDefaults];
	if (self.alarmEnabled) {
		[self rescheduleNotification];
	}
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
														object:self];
}

- (void)setAlarmRepeatDaily:(BOOL)alarmRepeatDaily {
	if (_alarmRepeatDaily == alarmRepeatDaily) {
		return;
	}
	_alarmRepeatDaily = alarmRepeatDaily;
	[self saveDefaults];
	if (self.alarmEnabled) {
		[self rescheduleNotification];
	}
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
														object:self];
}

- (void)setAlarmEnabled:(BOOL)enabled
				   hour:(NSInteger)hour
				 minute:(NSInteger)minute
			repeatDaily:(BOOL)repeatDaily {
	_alarmEnabled = enabled;
	_alarmHour = MAX(0, MIN(23, hour));
	_alarmMinute = MAX(0, MIN(59, minute));
	_alarmRepeatDaily = repeatDaily;
	[self saveDefaults];
	[self rescheduleNotification];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
														object:self];
}

- (NSString *)formattedTimeString {
	return [NSString stringWithFormat:@"%02ld:%02ld",
			(long)self.alarmHour, (long)self.alarmMinute];
}

- (NSString *)summaryText {
	if (!self.alarmEnabled) {
		return @"未开启";
	}
	return [NSString stringWithFormat:@"%@ %@",
			self.alarmRepeatDaily ? @"每天" : @"仅一次",
			[self formattedTimeString]];
}

#pragma mark - RTC UILocalNotification scheduling

- (NSDate *)nextFireDateFromDate:(NSDate *)referenceDate {
	NSDate *now = referenceDate ?: [NSDate date];
	NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
	[cal setTimeZone:[NSTimeZone defaultTimeZone]];

	NSDateComponents *comps = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit)
									 fromDate:now];
	comps.hour = self.alarmHour;
	comps.minute = self.alarmMinute;
	comps.second = 0;

	NSDate *candidate = [cal dateFromComponents:comps];
	if (candidate == nil || [candidate compare:now] != NSOrderedDescending) {
		NSDateComponents *addDay = [[NSDateComponents alloc] init];
		addDay.day = 1;
		candidate = [cal dateByAddingComponents:addDay toDate:(candidate ?: now) options:0];
	}
	return candidate;
}

- (BOOL)isAlarmNotification:(UILocalNotification *)notification {
	if (notification == nil || ![notification.userInfo isKindOfClass:[NSDictionary class]]) {
		return NO;
	}
	id flag = [notification.userInfo objectForKey:kKMAlarmUserInfoFlagKey];
	return ([flag respondsToSelector:@selector(boolValue)] && [flag boolValue]);
}

- (void)cancelAlarmNotifications {
	UIApplication *app = [UIApplication sharedApplication];
	NSArray *scheduled = [app scheduledLocalNotifications];
	NSInteger cancelled = 0;
	for (UILocalNotification *notif in scheduled) {
		if ([self isAlarmNotification:notif]) {
			[app cancelLocalNotification:notif];
			cancelled += 1;
		}
	}
	if (cancelled > 0) {
		[[KMDiagnostics shared] log:@"alarm: cancelled %ld scheduled notification(s)", (long)cancelled];
	}
}

- (UILocalNotification *)buildAlarmNotificationWithFireDate:(NSDate *)fireDate repeatDaily:(BOOL)repeatDaily {
	UILocalNotification *notif = [[UILocalNotification alloc] init];
	notif.fireDate = fireDate;
	notif.timeZone = [NSTimeZone defaultTimeZone];
	notif.repeatInterval = repeatDaily ? NSDayCalendarUnit : 0;
	notif.alertBody = @"音乐闹钟：正在为您播放每日推荐";
	notif.alertAction = @"打开播放";
	notif.soundName = @"alarm_fallback.caf";
	notif.userInfo = @{
		kKMAlarmUserInfoFlagKey: @YES,
		@"version": @1,
	};
	return notif;
}

- (void)rescheduleNotification {
	[self cancelAlarmNotifications];
	if (!self.alarmEnabled) {
		return;
	}
	NSDate *fireDate = [self nextFireDateFromDate:[NSDate date]];
	UILocalNotification *notif = [self buildAlarmNotificationWithFireDate:fireDate
																repeatDaily:self.alarmRepeatDaily];
	[[UIApplication sharedApplication] scheduleLocalNotification:notif];
	[[KMDiagnostics shared] log:@"alarm: scheduled %@ (repeat=%d, fireDate=%@)",
		[self formattedTimeString], self.alarmRepeatDaily ? 1 : 0, fireDate];
}

- (void)syncExpiredOneShotStateIfNeeded {
	if (!self.alarmEnabled || self.alarmRepeatDaily || self.isTriggering || self.isAlarmRingingFallback) {
		return;
	}
	BOOL hasValidFutureNotification = NO;
	NSArray *scheduled = [[UIApplication sharedApplication] scheduledLocalNotifications];
	for (UILocalNotification *notif in scheduled) {
		if ([self isAlarmNotification:notif] &&
			notif.fireDate != nil &&
			[notif.fireDate timeIntervalSinceNow] > -5.0) {
			hasValidFutureNotification = YES;
			break;
		}
	}
	if (!hasValidFutureNotification) {
		_alarmEnabled = NO;
		[self saveDefaults];
		[self cancelAlarmNotifications];
		[[KMDiagnostics shared] log:@"alarm: auto-disabled expired one-shot alarm"];
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
															object:self];
	}
}

- (void)handleApplicationDidBecomeActive:(NSNotification *)notification {
	(void)notification;
	[self syncExpiredOneShotStateIfNeeded];
}

- (UILocalNotification *)scheduleTestNotificationAfterSeconds:(NSTimeInterval)seconds {
	[self cancelAlarmNotifications];
	NSDate *fireDate = [NSDate dateWithTimeIntervalSinceNow:MAX(3.0, seconds)];
	UILocalNotification *notif = [self buildAlarmNotificationWithFireDate:fireDate
																repeatDaily:NO];
	[[UIApplication sharedApplication] scheduleLocalNotification:notif];
	[[KMDiagnostics shared] log:@"alarm: scheduled test RTC notification in %.1fs (%@)",
		seconds, fireDate];
	return notif;
}

#pragma mark - AppDelegate entry points

- (void)handleLaunchOptions:(NSDictionary *)launchOptions {
	if (launchOptions == nil) {
		[self syncExpiredOneShotStateIfNeeded];
		return;
	}
	UILocalNotification *notif = [launchOptions objectForKey:UIApplicationLaunchOptionsLocalNotificationKey];
	if ([self isAlarmNotification:notif]) {
		[[KMDiagnostics shared] log:@"alarm: launched from local notification"];
		[self triggerAlarmPlayback];
	} else {
		[self syncExpiredOneShotStateIfNeeded];
	}
}

- (void)handleLocalNotification:(UILocalNotification *)notification {
	if ([self isAlarmNotification:notification]) {
		[[KMDiagnostics shared] log:@"alarm: received local notification in app"];
		[self triggerAlarmPlayback];
	}
}

#pragma mark - Playback trigger + Wi-Fi retry + 3-tier fallback

- (void)activateAudioSessionForAlarm {
	AVAudioSession *session = [AVAudioSession sharedInstance];
	NSError *error = nil;
	if (![session setCategory:AVAudioSessionCategoryPlayback error:&error]) {
		[[KMDiagnostics shared] log:@"alarm: setCategory failed: %@", error];
	}
	error = nil;
	if (![session setActive:YES error:&error]) {
		[[KMDiagnostics shared] log:@"alarm: setActive failed: %@", error];
	}
}

- (void)triggerAlarmPlayback {
	[self triggerAlarmPlaybackBypassingDebounce:NO];
}

- (void)triggerAlarmPlaybackBypassingDebounce:(BOOL)bypassDebounce {
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{
			[self triggerAlarmPlaybackBypassingDebounce:bypassDebounce];
		});
		return;
	}

	CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
	if (!bypassDebounce && self.lastTriggerAt > 0.0 && (now - self.lastTriggerAt) < kKMAlarmDebounceSeconds) {
		[[KMDiagnostics shared] log:@"alarm: trigger debounced (%.1fs since last)",
			now - self.lastTriggerAt];
		return;
	}
	self.lastTriggerAt = now;

	if (!self.alarmRepeatDaily && self.alarmEnabled) {
		_alarmEnabled = NO;
		[self saveDefaults];
		[self cancelAlarmNotifications];
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmSettingsDidChangeNotification
															object:self];
	}

	[[KMPlayerManager shared] cancelSleepTimer];
	[self stopFallbackRingtone];
	[self activateAudioSessionForAlarm];

	self.triggerGeneration += 1;
	NSUInteger gen = self.triggerGeneration;
	self.isTriggering = YES;
	self.triggerStartedAt = now;
	self.lastAttemptCount = 0;
	self.lastPlaybackSource = KMAlarmPlaybackSourceNone;
	self.lastStatusMessage = @"闹钟触发，正在获取每日推荐…";
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmPlaybackStateDidChangeNotification
														object:self];

	[[KMDiagnostics shared] log:@"alarm: triggered gen=%lu loggedIn=%d forceFail=%d",
		(unsigned long)gen, [[KMSessionStore shared] loggedIn] ? 1 : 0,
		self.debugForceDailyFailure ? 1 : 0];

	if (![[KMSessionStore shared] loggedIn]) {
		[self executeFallbackForGeneration:gen reason:@"not logged in"];
		return;
	}

	// Hard 12-second total budget ceiling so hung sockets cannot silence the alarm.
	__weak KMAlarmManager *weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kKMAlarmBudgetSeconds * NSEC_PER_SEC)),
				   dispatch_get_main_queue(), ^{
		KMAlarmManager *strongSelf = weakSelf;
		if (strongSelf == nil || !strongSelf.isTriggering || strongSelf.triggerGeneration != gen) {
			return;
		}
		[strongSelf executeFallbackForGeneration:gen reason:@"12s budget timeout"];
	});

	[self attemptDailyFetch:1 generation:gen];
}

- (void)attemptDailyFetch:(NSInteger)attempt generation:(NSUInteger)gen {
	if (!self.isTriggering || self.triggerGeneration != gen) {
		return;
	}
	self.lastAttemptCount = attempt;
	[[KMDiagnostics shared] log:@"alarm: fetching daily (attempt %ld/%ld, gen=%lu)",
		(long)attempt, (long)kKMAlarmMaxAttempts, (unsigned long)gen];

	__weak KMAlarmManager *weakSelf = self;
	void (^handleResult)(NSArray *, NSError *) = ^(NSArray *tracks, NSError *error) {
		KMAlarmManager *strongSelf = weakSelf;
		if (strongSelf == nil || !strongSelf.isTriggering || strongSelf.triggerGeneration != gen) {
			return;
		}
		if (error == nil && [tracks count] > 0) {
			strongSelf.isTriggering = NO;
			strongSelf.triggerGeneration += 1;
			strongSelf.lastPlaybackSource = KMAlarmPlaybackSourceDaily;
			strongSelf.lastStatusMessage = @"音乐闹钟：每日推荐";
			[[KMDiagnostics shared] log:@"alarm: daily ready (%lu tracks, attempt=%ld), playing",
				(unsigned long)[tracks count], (long)attempt];

			[[KMPlayerManager shared] playQueue:tracks startIndex:0];
			[KMToast showMessage:@"音乐闹钟：每日推荐"];
			[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmShouldShowNowPlayingNotification
																object:strongSelf];
			[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmPlaybackStateDidChangeNotification
																object:strongSelf];
			return;
		}

		CFAbsoluteTime elapsed = CFAbsoluteTimeGetCurrent() - strongSelf.triggerStartedAt;
		NSString *errDesc = error ? [error localizedDescription] : @"empty daily list";
		[[KMDiagnostics shared] log:@"alarm: daily attempt %ld failed (%.2fs elapsed): %@",
			(long)attempt, elapsed, errDesc];

		if (attempt < kKMAlarmMaxAttempts && (elapsed + kKMAlarmRetryIntervalSeconds) < (kKMAlarmBudgetSeconds + 0.5)) {
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kKMAlarmRetryIntervalSeconds * NSEC_PER_SEC)),
						   dispatch_get_main_queue(), ^{
				KMAlarmManager *retrySelf = weakSelf;
				if (retrySelf == nil) {
					return;
				}
				[retrySelf attemptDailyFetch:(attempt + 1) generation:gen];
			});
		} else {
			[strongSelf executeFallbackForGeneration:gen reason:errDesc];
		}
	};

	if (self.debugForceDailyFailure) {
		NSError *simErr = [NSError errorWithDomain:@"com.kumone.ios6.alarm"
											  code:-1009
										  userInfo:@{NSLocalizedDescriptionKey: @"模拟断网：每日推荐获取失败"}];
		dispatch_async(dispatch_get_main_queue(), ^{
			handleResult(nil, simErr);
		});
		return;
	}

	[[KMAPIClient sharedClient] fetchPlaylistTracks:@"daily" completion:handleResult];
}

- (void)playFallbackLocalTracks:(NSArray *)localTracks reason:(NSString *)reason {
	NSInteger startIdx = (NSInteger)(arc4random() % (uint32_t)[localTracks count]);
	self.lastPlaybackSource = KMAlarmPlaybackSourceLocal;
	self.lastStatusMessage = @"网络未就绪，已播放本地音乐";
	[[KMDiagnostics shared] log:@"alarm: fallback -> local music (%lu tracks, start=%ld, reason=%@)",
		(unsigned long)[localTracks count], (long)startIdx, reason ?: @"-"];

	[[KMPlayerManager shared] playQueue:localTracks startIndex:startIdx];
	[KMToast showMessage:@"网络未就绪，已播放本地音乐"];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmShouldShowNowPlayingNotification
														object:self];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmPlaybackStateDidChangeNotification
														object:self];
}

- (void)executeFallbackForGeneration:(NSUInteger)gen reason:(NSString *)reason {
	if (!self.isTriggering || self.triggerGeneration != gen) {
		return;
	}
	self.isTriggering = NO;
	self.triggerGeneration += 1;
	NSUInteger fallbackGen = self.triggerGeneration;

	NSArray *localTracks = [[KMLocalMusicService shared] loadCachedLocalTracks];
	if ([localTracks count] > 0) {
		[self playFallbackLocalTracks:localTracks reason:reason];
		return;
	}

	[[KMDiagnostics shared] log:@"alarm: no cached local tracks, scanning asynchronously for fallback (reason=%@)",
		reason ?: @"-"];
	__weak KMAlarmManager *weakSelf = self;
	[[KMLocalMusicService shared] scanAndCacheLocalTracksWithCompletion:^(NSArray *tracks, NSError *error) {
		(void)error;
		KMAlarmManager *strongSelf = weakSelf;
		if (strongSelf == nil || strongSelf.triggerGeneration != fallbackGen) {
			return;
		}
		if ([tracks count] > 0) {
			[strongSelf playFallbackLocalTracks:tracks reason:reason];
			return;
		}
		[[KMDiagnostics shared] log:@"alarm: local library empty, fallback -> alarm_fallback.caf loop (reason=%@)",
			reason ?: @"-"];
		[strongSelf startFallbackRingtone];
	}];
}

#pragma mark - Tier 4: Built-in alarm_fallback.caf loop

- (void)startFallbackRingtone {
	[self stopFallbackRingtone];
	[self activateAudioSessionForAlarm];

	NSURL *url = [[NSBundle mainBundle] URLForResource:@"alarm_fallback" withExtension:@"caf"];
	if (url == nil) {
		[[KMDiagnostics shared] log:@"alarm: alarm_fallback.caf missing from bundle!"];
		return;
	}
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	if (item == nil) {
		[[KMDiagnostics shared] log:@"alarm: failed to create AVPlayerItem for %@", url];
		return;
	}
	AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
	self.fallbackItem = item;
	self.fallbackPlayer = player;
	self.isAlarmRingingFallback = YES;
	self.lastPlaybackSource = KMAlarmPlaybackSourceRingtone;
	self.lastStatusMessage = @"已响铃（内置铃声兜底）";

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(fallbackRingtoneDidEnd:)
												 name:AVPlayerItemDidPlayToEndTimeNotification
											   object:item];
	[player play];
	[KMToast showMessage:@"网络与本地曲库不可用，已播放内置铃声"];
	[[KMDiagnostics shared] log:@"alarm: playing alarm_fallback.caf loop"];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmPlaybackStateDidChangeNotification
														object:self];
}

- (void)fallbackRingtoneDidEnd:(NSNotification *)notification {
	if (notification.object != self.fallbackItem || self.fallbackPlayer == nil) {
		return;
	}
	[self.fallbackPlayer seekToTime:kCMTimeZero];
	[self.fallbackPlayer play];
}

- (void)stopFallbackRingtone {
	if (self.fallbackItem != nil) {
		[[NSNotificationCenter defaultCenter] removeObserver:self
														name:AVPlayerItemDidPlayToEndTimeNotification
													  object:self.fallbackItem];
		self.fallbackItem = nil;
	}
	if (self.fallbackPlayer != nil) {
		[self.fallbackPlayer pause];
		[self.fallbackPlayer replaceCurrentItemWithPlayerItem:nil];
		self.fallbackPlayer = nil;
		[[KMDiagnostics shared] log:@"alarm: stopped fallback ringtone"];
	}
	if (self.isAlarmRingingFallback) {
		self.isAlarmRingingFallback = NO;
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMAlarmPlaybackStateDidChangeNotification
															object:self];
	}
}

#pragma mark - Player interaction

- (void)handlePlayerTrackDidChange:(NSNotification *)notification {
	(void)notification;
	if (self.isAlarmRingingFallback) {
		[self stopFallbackRingtone];
	}
}

- (void)handlePlayerStateDidChange:(NSNotification *)notification {
	(void)notification;
	if (self.isAlarmRingingFallback && [[KMPlayerManager shared] isPlaying]) {
		[self stopFallbackRingtone];
	}
}

@end
