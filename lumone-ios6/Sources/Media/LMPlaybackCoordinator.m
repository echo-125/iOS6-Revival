#import "LMPlaybackCoordinator.h"
#import "LMMediaEngine.h"
#import "LMAudioProxy.h"
#import "LMAudioProxySession.h"
#import "LMNetEaseProvider.h"
#import "LMTrack.h"
#import "LMPlaybackResource.h"
#import "LMStoragePaths.h"
#import "LMSessionStore.h"
#import "LMNowPlayingCenter.h"
#import "LMImageLoader.h"
#import "LMUnblockAggregator.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

static const NSInteger kLMMaxTrackRetries = 2;
static const NSTimeInterval kLMRetryDelay = 0.6;

NSString *const kLMPlaybackDidFailNotification = @"kLMPlaybackDidFailNotification";

@interface LMPlaybackCoordinator ()
@property (nonatomic, assign) NSInteger consecutiveFailures;
@property (nonatomic, assign) BOOL sleepAfterTrack;
@property (nonatomic, strong) dispatch_source_t sleepTimer;
@property (nonatomic, assign) NSTimeInterval sleepRemaining;
@property (nonatomic, assign) NSUInteger queueGeneration;
@property (nonatomic, copy) NSString *currentProxyToken;
@property (nonatomic, assign) NSInteger trackRetryCount;
@property (nonatomic, copy) NSString *currentSource;
@property (nonatomic, assign) BOOL currentIsProxied;
@property (nonatomic, assign) BOOL currentIsLocal;
// Bumped on every manual queue navigation (next/previous/play-at-index). A
// resolution callback that comes back with a stale generation must not touch
// the player: that is how a slow resolve for track A used to start playing on
// top of the track the user had already skipped to.
@property (nonatomic, assign) NSUInteger playGeneration;
@end

@implementation LMPlaybackCoordinator

+ (instancetype)shared {
	static LMPlaybackCoordinator *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMPlaybackCoordinator alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_queue = @[];
		_currentIndex = -1;
		_mode = LMPlaybackModeSequential;
		__weak LMPlaybackCoordinator *weakSelf = self;
		[LMMediaEngine shared].onEnded = ^{
			[weakSelf handleEnded];
		};
		[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(handleAudioInterruption:)
			name:AVAudioSessionInterruptionNotification object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(handleRouteChange:)
			name:AVAudioSessionRouteChangeNotification object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	if (_sleepTimer != nil) {
		dispatch_source_cancel(_sleepTimer);
		_sleepTimer = nil;
	}
}

+ (NSString *)modeName:(LMPlaybackMode)mode {
	switch (mode) {
		case LMPlaybackModeRepeatOne: return @"repeat-one";
		case LMPlaybackModeShuffle: return @"shuffle";
		default: return @"sequential";
	}
}

- (LMTrack *)currentTrack {
	if (self.currentIndex < 0 || self.currentIndex >= (NSInteger)[self.queue count]) {
		return nil;
	}
	return [self.queue objectAtIndex:self.currentIndex];
}

- (BOOL)isPlaying { return [[LMMediaEngine shared] isPlaying]; }

- (void)notifyState {
	if (self.onStateChange) self.onStateChange();
}

#pragma mark - queue

- (void)setQueue:(NSArray *)queue startIndex:(NSInteger)index {
	self.queue = queue ?: @[];
	self.currentIndex = (index >= 0 && index < (NSInteger)[self.queue count]) ? index : 0;
	self.consecutiveFailures = 0;
	[self saveQueueSoon];
	[self notifyState];
}

- (void)play {
	[self playTrackAtIndex:self.currentIndex completion:nil];
}

- (void)pause {
	[[LMMediaEngine shared] pause];
	if ([LMMediaEngine shared].player != nil) {
		LMTrack *t = self.currentTrack;
		NSURL *cover = ([t.coverPath length] > 0)
			? [[LMNetEaseProvider shared] coverURLForPath:t.coverPath size:500] : nil;
		// Pass the existing artwork through: a nil coverURL clears the lock
		// screen image, so every pause blanked the Now Playing cover.
		[[LMNowPlayingCenter shared] updateWithTrack:t
			currentTime:[[LMMediaEngine shared] currentTime] rate:0.0f coverURL:cover];
	}
	[self notifyState];
}

- (void)togglePlayPause {
	if ([[LMMediaEngine shared] isPlaying]) {
		[self pause];
	} else if ([LMMediaEngine shared].player != nil) {
		[[LMMediaEngine shared] play];
		[self notifyState];
	} else {
		[self play];
	}
}

- (void)next {
	if ([self.queue count] == 0) return;
	if (self.mode == LMPlaybackModeShuffle && ![self.queueContext isEqualToString:@"fm"] &&
		[self.queue count] > 1) {
		NSInteger randIdx = (NSInteger)(arc4random_uniform((uint32_t)[self.queue count] - 1));
		if (randIdx >= self.currentIndex) randIdx += 1;
		self.currentIndex = randIdx;
		[self saveQueueSoon];
		[self playTrackAtIndex:randIdx completion:nil];
		return;
	}
	NSInteger next = self.currentIndex + 1;
	if (next >= (NSInteger)[self.queue count]) {
		if ([self.queueContext isEqualToString:@"fm"]) {
			__weak LMPlaybackCoordinator *weakSelf = self;
			[[LMNetEaseProvider shared] fetchPersonalFMWithCompletion:^(NSArray *tracks, NSError *error) {
				LMPlaybackCoordinator *self_ = weakSelf;
				if (self_ == nil) return;
				if (error == nil && [tracks count] > 0) {
					[self_ setQueue:tracks startIndex:0];
					[self_ play];
				} else if ([self_.queue count] > 0) {
					self_.currentIndex = 0;
					[self_ saveQueueSoon];
					[self_ playTrackAtIndex:0 completion:nil];
				}
			}];
			return;
		}
		next = 0;
	}
	self.currentIndex = next;
	[self saveQueueSoon];
	[self playTrackAtIndex:next completion:nil];
}

- (void)previous {
	if ([self.queue count] == 0) return;
	NSInteger prev = self.currentIndex - 1;
	if (prev < 0) prev = (NSInteger)[self.queue count] - 1;
	self.currentIndex = prev;
	[self saveQueueSoon];
	[self playTrackAtIndex:prev completion:nil];
}

- (void)seekTo:(NSTimeInterval)seconds {
	BOOL playing = [[LMMediaEngine shared] isPlaying];
	[[LMMediaEngine shared] seekTo:seconds completion:^{
		LMTrack *t = self.currentTrack;
		// Report the real playback rate: hard-coding 1.0f told the lock screen a
		// paused player was advancing, so the elapsed time ran on off-screen.
		[[LMNowPlayingCenter shared] updateWithTrack:t
			currentTime:[[LMMediaEngine shared] currentTime]
			rate:(playing ? 1.0f : 0.0f) coverURL:nil];
	}];
}

- (void)handleEnded {
	if (self.sleepAfterTrack) {
		self.sleepAfterTrack = NO;
		[self pause];
		return;
	}
	if (self.mode == LMPlaybackModeRepeatOne) {
		[[LMMediaEngine shared] seekTo:0 completion:^{
			[[LMMediaEngine shared] play];
		}];
		return;
	}
	[self next];
}

#pragma mark - play track

- (void)playTrackAtIndex:(NSInteger)index completion:(void (^)(BOOL, NSTimeInterval))completion {
	if (index < 0 || index >= (NSInteger)[self.queue count]) {
		if (completion) completion(NO, 0.0);
		return;
	}
	self.currentIndex = index;
	// Every entry into the play path opens a new generation. Callbacks from an
	// older generation (a slow provider resolve, a retry timer) are dropped
	// instead of racing the track the user actually selected.
	self.playGeneration += 1;
	NSUInteger gen = self.playGeneration;
	LMTrack *track = [self.queue objectAtIndex:index];
	[[LMMediaEngine shared] stop];
	// Release the previous track's proxy session immediately; otherwise a long
	// browsing session accumulates one live session per track played.
	[self invalidateCurrentProxyToken];
	self.currentSource = track.isLocal ? @"local" : nil;
	self.currentIsLocal = track.isLocal;
	self.currentIsProxied = NO;

	// Local library tracks play straight from their file URL (no provider call).
	if (track.isLocal && track.localAssetURL != nil) {
		LMPlaybackResource *local = [[LMPlaybackResource alloc] init];
		local.urlString = [track.localAssetURL absoluteString];
		NSString *ext = [[track.localAssetURL pathExtension] lowercaseString];
		local.mime = ([ext isEqualToString:@"m4a"] || [ext isEqualToString:@"aac"] ||
			[ext isEqualToString:@"mp4"]) ? @"audio/mp4" : @"audio/mpeg";
		local.source = @"local";
		local.kind = LMResourceKindDirectURL;
		[self playResource:local track:track generation:gen completion:completion];
		return;
	}

	__weak LMPlaybackCoordinator *weakSelf = self;
	[[LMNetEaseProvider shared] resolvePlaybackResourceForTrack:track
		completion:^(LMPlaybackResource *resource, NSError *error) {
			LMPlaybackCoordinator *self_ = weakSelf;
			if (self_ == nil || gen != self_.playGeneration) return;
			if (error != nil || resource == nil || [resource.urlString length] == 0) {
				// Grey/no-copyright/trial: fall back to the pluggable unblock sources.
				[[LMUnblockAggregator shared] resolveTrack:track
					completion:^(LMPlaybackResource *unblockRes, NSError *unblockErr) {
						(void)unblockErr;
						LMPlaybackCoordinator *self2 = weakSelf;
						if (self2 == nil || gen != self2.playGeneration) return;
						if (unblockRes != nil && [unblockRes.urlString length] > 0) {
							LMLog(@"unblock: %@ -> %@", [track globalKey], unblockRes.source);
							[self2 playResource:unblockRes track:track generation:gen
								completion:completion];
						} else {
							[self2 trackFailed:track generation:gen completion:completion];
						}
					}];
				return;
			}
			[self_ playResource:resource track:track generation:gen completion:completion];
		}];
}

- (void)invalidateCurrentProxyToken {
	NSString *token = self.currentProxyToken;
	self.currentProxyToken = nil;
	if ([token length] > 0) {
		[[LMAudioProxy shared] invalidateToken:token];
	}
}

- (void)playResource:(LMPlaybackResource *)resource track:(LMTrack *)track
	generation:(NSUInteger)gen
		  completion:(void (^)(BOOL, NSTimeInterval))completion {
	self.currentSource = resource.source;
	self.currentIsProxied = (resource.kind == LMResourceKindProxied);
	self.currentIsLocal = [resource.source isEqualToString:@"local"];
	__weak LMPlaybackCoordinator *weakSelf = self;
	NSURL *playURL = nil;
	if (resource.kind == LMResourceKindDirectURL) {
		playURL = [NSURL URLWithString:resource.urlString];
	} else {
		NSDictionary *registered = [[LMAudioProxy shared] registerURL:resource.urlString
			headers:resource.requiredHeaders
			trackId:[track globalKey]
			contentType:resource.mime];
		NSString *localURL = [registered objectForKey:@"localURL"];
		NSString *token = [registered objectForKey:@"token"];
		self.currentProxyToken = token;
		if ([localURL length] == 0) {
			[self trackFailed:track generation:gen completion:completion];
			return;
		}
		playURL = [NSURL URLWithString:localURL];
		// R03: wire a re-resolve hook that refreshes this proxy session.
		LMAudioProxySession *session = [[LMAudioProxy shared] sessionForToken:token];
		__weak LMTrack *weakTrack = track;
		session.reResolveBlock = ^BOOL(NSString **newURL, NSDictionary **newHeaders) {
			LMPlaybackCoordinator *self_ = weakSelf;
			if (self_ == nil) return NO;
			if (self_.testReResolveBlock != nil) {
				return self_.testReResolveBlock(newURL, newHeaders);
			}
			return [self_ synchronousReResolveForTrack:weakTrack newURL:newURL newHeaders:newHeaders];
		};
	}

	[[LMNowPlayingCenter shared] activateAudioSession];
	// The switch budget is measured around the main-thread critical section only:
	// building the item and attaching KVO. The AVFoundation-ready callback below
	// is asynchronous and must not be charged to it.
	[[LMMediaEngine shared] loadURL:playURL autoPlay:YES completion:^(BOOL ok, NSTimeInterval readyMs, NSError *error) {
		(void)error;
		LMPlaybackCoordinator *self_ = weakSelf;
		if (self_ == nil || gen != self_.playGeneration) return;
		if (ok) {
			self_.consecutiveFailures = 0;
			self_.trackRetryCount = 0;
			NSURL *cover = nil;
			if ([track.coverPath length] > 0) {
				cover = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:500];
			}
			[[LMNowPlayingCenter shared] updateWithTrack:track
				currentTime:[[LMMediaEngine shared] currentTime] rate:1.0f coverURL:cover];
			if (completion) completion(YES, readyMs);
		} else {
			[self_ trackFailed:track generation:gen completion:completion];
		}
		[self_ notifyState];
	}];
}

- (BOOL)synchronousReResolveForTrack:(LMTrack *)track
							  newURL:(NSString **)newURL
						  newHeaders:(NSDictionary **)newHeaders {
	if (track == nil) return NO;
	__block LMPlaybackResource *resolved = nil;
	dispatch_semaphore_t sem = dispatch_semaphore_create(0);
	[[LMNetEaseProvider shared] resolvePlaybackResourceForTrack:track
		completion:^(LMPlaybackResource *resource, NSError *error) {
			resolved = resource;
			dispatch_semaphore_signal(sem);
		}];
	dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)));
	if (resolved != nil && [resolved.urlString length] > 0) {
		if (newURL) *newURL = resolved.urlString;
		if (newHeaders) *newHeaders = resolved.requiredHeaders;
		LMLog(@"R03: re-resolved %@", [track globalKey]);
		return YES;
	}
	// The official channel could not refresh the URL (auth expiry, region lock).
	// Fall back to the unlock sources so a long-lived session does not die at the
	// 1500 s TTL boundary: without this the only outcome was a 410 the player
	// treats as permanently broken.
	__block LMPlaybackResource *unblocked = nil;
	dispatch_semaphore_t usem = dispatch_semaphore_create(0);
	[[LMUnblockAggregator shared] resolveTrack:track
		completion:^(LMPlaybackResource *resource, NSError *error) {
			(void)error;
			unblocked = resource;
			dispatch_semaphore_signal(usem);
		}];
	dispatch_semaphore_wait(usem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(10.0 * NSEC_PER_SEC)));
	if (unblocked != nil && [unblocked.urlString length] > 0) {
		if (newURL) *newURL = unblocked.urlString;
		if (newHeaders) *newHeaders = unblocked.requiredHeaders;
		LMLog(@"R03: re-resolved via unblock %@ -> %@", [track globalKey], unblocked.source);
		return YES;
	}
	return NO;
}

- (void)trackFailed:(LMTrack *)track generation:(NSUInteger)gen
		 completion:(void (^)(BOOL, NSTimeInterval))completion {
	if (gen != self.playGeneration) return;
	// 2 retries x 0.6s, then advance/skip.
	if (self.trackRetryCount < kLMMaxTrackRetries) {
		self.trackRetryCount += 1;
		NSInteger retryIndex = self.currentIndex;
		LMLog(@"retry: %@ attempt %ld/%ld", [track globalKey],
			(long)self.trackRetryCount, (long)kLMMaxTrackRetries);
		__weak LMPlaybackCoordinator *weakSelf = self;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLMRetryDelay * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
				LMPlaybackCoordinator *self_ = weakSelf;
				if (self_ == nil || gen != self_.playGeneration) return;
				[self_ retryTrackFromDisk:retryIndex generation:gen completion:completion];
			});
		return;
	}
	self.trackRetryCount = 0;
	self.consecutiveFailures += 1;
	LMLog(@"track failed permanently: %@", [track globalKey]);
	[[NSNotificationCenter defaultCenter] postNotificationName:kLMPlaybackDidFailNotification
		object:self userInfo:@{@"globalKey": [track globalKey] ?: @"",
			@"reason": @"resolve/load failed"}];
	if (completion) completion(NO, 0.0);
	// Stop only after three consecutive unusable tracks; below that the queue
	// must keep moving or a single unplayable track freezes playback forever.
	// The old code fell through here without calling -next, so a <3 failure
	// streak left a dead player and no further attempts.
	if (self.consecutiveFailures >= 3) {
		self.consecutiveFailures = 0;
		self.mode = LMPlaybackModeSequential; // degrade repeat-one
		[self pause];
		if (self.onToast) self.onToast(@"连续 3 首播放失败，已暂停");
		return;
	}
	[self next];
}

// A retry must not reopen the play generation (that would reset trackRetryCount
// and retry forever — the previous behaviour). It re-enters the resolve/load
// path with the *same* generation, so the counter keeps counting.
- (void)retryTrackFromDisk:(NSInteger)index generation:(NSUInteger)gen
				completion:(void (^)(BOOL, NSTimeInterval))completion {
	if (gen != self.playGeneration) return;
	if (index < 0 || index >= (NSInteger)[self.queue count]) return;
	LMTrack *track = [self.queue objectAtIndex:index];
	[self invalidateCurrentProxyToken];
	self.currentSource = track.isLocal ? @"local" : nil;
	self.currentIsLocal = track.isLocal;
	self.currentIsProxied = NO;
	if (track.isLocal && track.localAssetURL != nil) {
		LMPlaybackResource *local = [[LMPlaybackResource alloc] init];
		local.urlString = [track.localAssetURL absoluteString];
		NSString *ext = [[track.localAssetURL pathExtension] lowercaseString];
		local.mime = ([ext isEqualToString:@"m4a"] || [ext isEqualToString:@"aac"] ||
			[ext isEqualToString:@"mp4"]) ? @"audio/mp4" : @"audio/mpeg";
		local.source = @"local";
		local.kind = LMResourceKindDirectURL;
		[self playResource:local track:track generation:gen completion:completion];
		return;
	}
	__weak LMPlaybackCoordinator *weakSelf = self;
	[[LMNetEaseProvider shared] resolvePlaybackResourceForTrack:track
		completion:^(LMPlaybackResource *resource, NSError *error) {
			LMPlaybackCoordinator *self_ = weakSelf;
			if (self_ == nil || gen != self_.playGeneration) return;
			if (error != nil || resource == nil || [resource.urlString length] == 0) {
				[self_ trackFailed:track generation:gen completion:completion];
				return;
			}
			[self_ playResource:resource track:track generation:gen completion:completion];
		}];
}

#pragma mark - sleep timer

- (BOOL)sleepTimerActive { return (self.sleepTimer != nil); }

- (NSTimeInterval)sleepRemainingSeconds {
	return self.sleepTimer != nil ? self.sleepRemaining : 0.0;
}

- (void)startSleepTimer:(NSTimeInterval)seconds {
	[self cancelSleepTimer];
	if (seconds <= 0) return;
	self.sleepRemaining = seconds;
	self.sleepTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
	dispatch_source_set_timer(self.sleepTimer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, 0);
	__weak LMPlaybackCoordinator *weakSelf = self;
	dispatch_source_set_event_handler(self.sleepTimer, ^{
		LMPlaybackCoordinator *self_ = weakSelf;
		if (self_ == nil) return;
		self_.sleepRemaining -= 1.0;
		if (self_.sleepRemaining <= 0) {
			[self_ cancelSleepTimer];
			[self_ pause];
		}
	});
	dispatch_resume(self.sleepTimer);
	LMLog(@"sleep: timer %.0fs", seconds);
}

- (void)startSleepAfterCurrentTrack {
	[self cancelSleepTimer];
	self.sleepAfterTrack = YES;
	LMLog(@"sleep: after current track");
}

- (void)cancelSleepTimer {
	if (self.sleepTimer != nil) {
		dispatch_source_cancel(self.sleepTimer);
		self.sleepTimer = nil;
	}
	self.sleepAfterTrack = NO;
}

#pragma mark - persistence

- (void)saveQueueSoon {
	self.queueGeneration += 1;
	NSUInteger gen = self.queueGeneration;
	__weak LMPlaybackCoordinator *weakSelf = self;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			LMPlaybackCoordinator *self_ = weakSelf;
			if (self_ == nil || self_.queueGeneration != gen) return;
			[self_ saveQueueNow];
		});
}

- (void)saveQueueNow {
	NSMutableArray *dicts = [NSMutableArray array];
	for (LMTrack *t in self.queue) {
		[dicts addObject:[t dictionaryRepresentation]];
	}
	NSDictionary *payload = @{
		@"schema_version": @1,
		@"index": @(self.currentIndex),
		@"mode": @(self.mode),
		@"tracks": dicts,
	};
	NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
	NSString *path = [[LMStoragePaths shared] queueFilePath];
	[[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
		withIntermediateDirectories:YES attributes:nil error:NULL];
	[data writeToFile:path atomically:YES];
	LMLog(@"queue: saved %lu tracks idx=%ld mode=%@", (unsigned long)[dicts count],
		(long)self.currentIndex, [LMPlaybackCoordinator modeName:self.mode]);
}

- (BOOL)restoreQueueIfNeeded {
	if ([self.queue count] > 0) {
		return NO;
	}
	return [self reloadQueueFromDisk];
}

- (BOOL)reloadQueueFromDisk {
	NSData *data = [NSData dataWithContentsOfFile:[[LMStoragePaths shared] queueFilePath]];
	if (data == nil) return NO;
	id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
	if (![parsed isKindOfClass:[NSDictionary class]]) return NO;
	NSArray *raw = [(NSDictionary *)parsed objectForKey:@"tracks"];
	NSMutableArray *tracks = [NSMutableArray array];
	for (id item in raw) {
		LMTrack *t = [LMTrack trackWithDictionary:item];
		BOOL identifiable = (t != nil) && (t.isLocal || t.trackId > 0);
		if (identifiable) [tracks addObject:t];
	}
	if ([tracks count] == 0) return NO;
	self.queue = tracks;
	self.currentIndex = [[(NSDictionary *)parsed objectForKey:@"index"] integerValue];
	self.mode = [[(NSDictionary *)parsed objectForKey:@"mode"] integerValue];
	if (self.currentIndex < 0 || self.currentIndex >= (NSInteger)[tracks count]) self.currentIndex = 0;
	LMLog(@"queue: restored %lu tracks idx=%ld", (unsigned long)[tracks count], (long)self.currentIndex);
	return YES;
}

#pragma mark - system events

- (void)handleAudioInterruption:(NSNotification *)note {
	NSNumber *type = [[note userInfo] objectForKey:AVAudioSessionInterruptionTypeKey];
	if ([type integerValue] == AVAudioSessionInterruptionTypeBegan) {
		[[LMMediaEngine shared] pause];
		LMLog(@"audio: interruption began -> paused");
		[self notifyState];
	} else if ([type integerValue] == AVAudioSessionInterruptionTypeEnded) {
		LMLog(@"audio: interruption ended (manual resume allowed)");
	}
}

- (void)handleRouteChange:(NSNotification *)note {
	NSNumber *reason = [[note userInfo] objectForKey:AVAudioSessionRouteChangeReasonKey];
	if ([reason integerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
		[[LMMediaEngine shared] pause];
		LMLog(@"audio: headphone unplugged -> paused");
		[self notifyState];
	}
}

@end
