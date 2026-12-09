#import "KMPlayerManager.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#import "KMLocalMusicService.h"
#import "KMLyricIndex.h"
#import "KMLyricLine.h"
#import "KMToast.h"
#import "KMTrack.h"

NSString *const kKMPlayerTrackDidChangeNotification = @"KMPlayerTrackDidChangeNotification";
NSString *const kKMPlayerStateDidChangeNotification = @"KMPlayerStateDidChangeNotification";
NSString *const kKMPlayerLyricDidChangeNotification = @"KMPlayerLyricDidChangeNotification";
NSString *const kKMPlayerArtworkDidChangeNotification = @"KMPlayerArtworkDidChangeNotification";
NSString *const kKMPlayerItemDidBecomeReadyNotification = @"KMPlayerItemDidBecomeReadyNotification";
NSString *const kKMPlayerProgressDidChangeNotification = @"KMPlayerProgressDidChangeNotification";
NSString *const kKMPlayerSleepTimerDidChangeNotification = @"KMPlayerSleepTimerDidChangeNotification";

static const NSUInteger kKMMaxConsecutiveFailures = 3;
static const NSUInteger kKMItemRetries = 2;
static const NSTimeInterval kKMItemRetryDelay = 0.6;
static const NSTimeInterval kKMProgressInterval = 0.5;
static const NSTimeInterval kKMPersistDebounceSeconds = 0.8;
static const NSTimeInterval kKMSkipDebounceSeconds = 0.05;
static const NSInteger kKMLockScreenArtworkSize = 400;

static void *kKMItemStatusContext = &kKMItemStatusContext;
static void *kKMItemKeepUpContext = &kKMItemKeepUpContext;
static void *kKMPreloadStatusContext = &kKMPreloadStatusContext;
static void *kKMPreloadKeepUpContext = &kKMPreloadKeepUpContext;

@interface KMPlayerManager ()
@property (nonatomic, strong) AVPlayer *avPlayer;
@property (nonatomic, strong) AVPlayerItem *avItem;
@property (nonatomic, strong) id avTimeObserver;
@property (nonatomic, strong) dispatch_queue_t nowPlayingQueue;

@property (nonatomic, strong) NSArray *queue;
@property (nonatomic, strong) NSMutableArray *shuffleOrder;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) KMPlaybackMode playbackMode;
@property (nonatomic, assign) BOOL isFMMode;
@property (nonatomic, assign) BOOL fetchingMoreFM;
@property (nonatomic, assign) NSUInteger consecutiveFailures;
@property (nonatomic, assign) NSUInteger itemRetries;
@property (nonatomic, assign) BOOL sessionConfigured;
@property (nonatomic, assign) BOOL interrupted;
@property (nonatomic, assign) BOOL wasPlayingBeforeInterruption;
@property (nonatomic, strong) KMLyricIndex *lyricIndex;

// Main-thread optimistic / cached playback snapshots (never touch AVPlayer locks from main thread).
@property (nonatomic, assign) BOOL hasActiveItem;
@property (nonatomic, assign) BOOL cachedIsPlaying;
@property (nonatomic, assign) BOOL isLoading;
@property (nonatomic, assign) NSTimeInterval cachedCurrentTime;
@property (nonatomic, assign) NSTimeInterval cachedDuration;
@property (nonatomic, assign) double lastSwitchLatencyMs;
@property (nonatomic, assign) NSUInteger switchGeneration;
@property (nonatomic, strong) NSObject *generationLock;

@property (nonatomic, copy) NSString *currentAudioSource;
@property (nonatomic, assign) NSInteger currentAudioBitrate;
@property (nonatomic, copy) NSString *lyricSourceLabel;

@property (nonatomic, strong) KMImageRequest *artworkRequest;
@property (nonatomic, strong) UIImage *currentArtwork;
@property (nonatomic, copy) NSString *currentArtworkTrackKey;
@property (nonatomic, copy) NSString *artworkTrackKey;
@property (nonatomic, copy) NSString *lastLyricText;
@property (nonatomic, assign) NSInteger lastLyricIndex;

@property (nonatomic, strong) dispatch_queue_t persistQueue;
@property (nonatomic, strong) dispatch_queue_t teardownQueue;
@property (nonatomic, assign) NSUInteger persistGeneration;
@property (nonatomic, copy) NSString *queueFilePath;

@property (nonatomic, assign) KMSleepTimerMode sleepTimerMode;
@property (nonatomic, assign) NSInteger sleepRemainingSeconds;
@property (nonatomic, strong) dispatch_source_t sleepTimer;

@property (nonatomic, strong) AVPlayer *preloadPlayer;
@property (nonatomic, strong) AVPlayerItem *preloadItem;
@property (nonatomic, copy) NSString *preloadTrackKey;
@property (nonatomic, strong) KMAudioEntry *preloadEntry;
@property (nonatomic, assign) NSTimeInterval preloadExpiresAt;
@property (nonatomic, assign) NSUInteger preloadGeneration;
@property (nonatomic, strong) KMImageRequest *preloadArtworkRequest;
@property (nonatomic, strong) NSMutableDictionary *prefetchedLyrics;
@property (nonatomic, assign) BOOL lastSwitchWasPreloaded;
@end

@implementation KMPlayerManager

+ (instancetype)shared {
	static KMPlayerManager *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMPlayerManager alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_queue = @[];
		_shuffleOrder = [NSMutableArray array];
		_currentIndex = NSNotFound;
		_playbackMode = KMPlaybackModeSequential;
		_isFMMode = NO;
		_lastLyricIndex = NSNotFound;
		_lyricIndex = [[KMLyricIndex alloc] init];
		_prefetchedLyrics = [NSMutableDictionary dictionaryWithCapacity:2];
		_generationLock = [[NSObject alloc] init];
		_nowPlayingQueue = dispatch_queue_create("com.kumone.ios6.nowplaying", NULL);
		_persistQueue = dispatch_queue_create("com.kumone.ios6.queuepersist", NULL);
		_teardownQueue = dispatch_queue_create("com.kumone.ios6.teardown", NULL);
		_queueFilePath = [self buildQueueFilePath];
		[self configureAudioSession];
		[self setupAVPlayerOnMainThread];
		[self installSessionNotifications];
		[[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
	}
	return self;
}

- (void)dealloc {
	[self stopSleepCountdownSource];
	[self clearPreloadedItem];
	AVPlayer *player = self.avPlayer;
	AVPlayerItem *item = self.avItem;
	id observer = self.avTimeObserver;
	self.avTimeObserver = nil;
	if (item != nil) {
		[[NSNotificationCenter defaultCenter] removeObserver:self
														name:AVPlayerItemDidPlayToEndTimeNotification
													  object:item];
		@try { [item removeObserver:self forKeyPath:@"status" context:kKMItemStatusContext]; } @catch (NSException *e) {}
		@try { [item removeObserver:self forKeyPath:@"playbackLikelyToKeepUp" context:kKMItemKeepUpContext]; } @catch (NSException *e) {}
	}
	if (observer != nil && player != nil) {
		[player removeTimeObserver:observer];
	}
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[[UIApplication sharedApplication] endReceivingRemoteControlEvents];
}

- (void)setupAVPlayerOnMainThread {
	self.avPlayer = [[AVPlayer alloc] init];
	[self attachTimeObserverToPlayer:self.avPlayer];
}

- (void)attachTimeObserverToPlayer:(AVPlayer *)player {
	if (player == nil) {
		return;
	}
	__weak KMPlayerManager *weakSelf = self;
	self.avTimeObserver = [player addPeriodicTimeObserverForInterval:CMTimeMakeWithSeconds(kKMProgressInterval, NSEC_PER_SEC)
																queue:dispatch_get_main_queue()
														   usingBlock:^(CMTime time) {
		KMPlayerManager *innerSelf = weakSelf;
		if (innerSelf == nil || innerSelf.avItem == nil || innerSelf.avPlayer != player) {
			return;
		}
		NSTimeInterval sec = CMTimeGetSeconds(time);
		if (isnan(sec) || sec < 0.0) {
			sec = 0.0;
		}
		NSTimeInterval dur = CMTimeGetSeconds([innerSelf.avItem duration]);
		if (isnan(dur) || dur <= 0.0) {
			dur = 0.0;
		}
		AVPlayerItemStatus status = [innerSelf.avItem status];
		BOOL playing = (innerSelf.avPlayer.rate > 0.0f && status == AVPlayerItemStatusReadyToPlay);
		innerSelf.cachedCurrentTime = sec;
		if (dur > 0.0) {
			innerSelf.cachedDuration = dur;
		}
		innerSelf.cachedIsPlaying = playing;
		if (status == AVPlayerItemStatusReadyToPlay && innerSelf.isLoading) {
			innerSelf.isLoading = NO;
		}
		[innerSelf syncLyricForCurrentTime];
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerProgressDidChangeNotification
															object:innerSelf];
	}];
}

- (NSUInteger)bumpSwitchGeneration {
	@synchronized (self.generationLock) {
		self.switchGeneration += 1;
		return self.switchGeneration;
	}
}

- (NSUInteger)currentSwitchGeneration {
	@synchronized (self.generationLock) {
		return self.switchGeneration;
	}
}

#pragma mark - Audio session

- (void)configureAudioSession {
	AVAudioSession *session = [AVAudioSession sharedInstance];
	NSError *error = nil;
	if (![session setCategory:AVAudioSessionCategoryPlayback error:&error]) {
		[[KMDiagnostics shared] log:@"session: setCategory failed: %@", error];
	}
	error = nil;
	if (![session setActive:YES error:&error]) {
		[[KMDiagnostics shared] log:@"session: setActive failed: %@", error];
	}
	self.sessionConfigured = YES;
	[[KMDiagnostics shared] log:@"session: Playback active"];
}

- (void)installSessionNotifications {
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	[center addObserver:self
			   selector:@selector(handleInterruption:)
				   name:AVAudioSessionInterruptionNotification
				 object:nil];
	[center addObserver:self
			   selector:@selector(handleRouteChange:)
				   name:AVAudioSessionRouteChangeNotification
				 object:nil];
	[center addObserver:self
			   selector:@selector(handleAppWillBackground:)
				   name:UIApplicationDidEnterBackgroundNotification
				 object:nil];
	[center addObserver:self
			   selector:@selector(handleAppWillBackground:)
				   name:UIApplicationWillTerminateNotification
				 object:nil];
}

- (void)handleAppWillBackground:(NSNotification *)notification {
	if ([[notification name] isEqualToString:UIApplicationDidEnterBackgroundNotification]) {
		if (![self isPlaying] && !self.isLoading && self.preloadItem != nil) {
			[[KMDiagnostics shared] log:@"preload: cleared on background while paused"];
			[self clearPreloadedItem];
		}
	}
	[self writeSavedQueueNowAsync:YES];
}

- (void)handleInterruption:(NSNotification *)notification {
	NSNumber *type = [[notification userInfo] objectForKey:AVAudioSessionInterruptionTypeKey];
	if (![type isKindOfClass:[NSNumber class]]) {
		return;
	}
	NSUInteger value = [type unsignedIntegerValue];
	if (value == AVAudioSessionInterruptionTypeBegan) {
		BOOL wasPlaying = ([self isPlaying] || self.isLoading);
		self.wasPlayingBeforeInterruption = wasPlaying;
		self.interrupted = YES;
		self.cachedIsPlaying = NO;
		[[KMDiagnostics shared] log:@"session: interruption began (wasPlaying=%d), pausing",
			wasPlaying ? 1 : 0];
		[self.avPlayer pause];
		[self postStateChange];
	} else if (value == AVAudioSessionInterruptionTypeEnded) {
		self.interrupted = NO;
		BOOL shouldResume = self.wasPlayingBeforeInterruption;
		self.wasPlayingBeforeInterruption = NO;
		NSNumber *opts = [[notification userInfo] objectForKey:AVAudioSessionInterruptionOptionKey];
		if ([opts isKindOfClass:[NSNumber class]]) {
			shouldResume = shouldResume && (([opts unsignedIntegerValue] & AVAudioSessionInterruptionOptionShouldResume) != 0);
		}
		if (shouldResume) {
			[[KMDiagnostics shared] log:@"session: interruption ended, reactivating & resuming"];
			[[AVAudioSession sharedInstance] setActive:YES error:nil];
			[self.avPlayer play];
			if (self.avItem != nil && [self.avItem status] == AVPlayerItemStatusReadyToPlay) {
				self.cachedIsPlaying = (self.avPlayer.rate > 0.0f);
			}
		} else {
			[[KMDiagnostics shared] log:@"session: interruption ended, keeping paused"];
			self.cachedIsPlaying = NO;
		}
		[self postStateChange];
	}
}

- (void)handleRouteChange:(NSNotification *)notification {
	NSNumber *reason = [[notification userInfo] objectForKey:AVAudioSessionRouteChangeReasonKey];
	if (![reason isKindOfClass:[NSNumber class]]) {
		return;
	}
	if ([reason unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
		self.cachedIsPlaying = NO;
		[[KMDiagnostics shared] log:@"session: route lost (headphones unplugged), pausing"];
		[self.avPlayer pause];
		[self postStateChange];
	}
}

#pragma mark - KVO-safe item lifecycle (main thread)

- (void)detachCurrentItemObservers {
	AVPlayerItem *item = self.avItem;
	if (item == nil) {
		return;
	}
	[[NSNotificationCenter defaultCenter] removeObserver:self
													name:AVPlayerItemDidPlayToEndTimeNotification
												  object:item];
	@try {
		[item removeObserver:self forKeyPath:@"status" context:kKMItemStatusContext];
	}
	@catch (NSException *exception) {
		[[KMDiagnostics shared] log:@"kvo: remove status failed: %@", [exception reason]];
	}
	@try {
		[item removeObserver:self forKeyPath:@"playbackLikelyToKeepUp" context:kKMItemKeepUpContext];
	}
	@catch (NSException *exception) {
		[[KMDiagnostics shared] log:@"kvo: remove keepUp failed: %@", [exception reason]];
	}
	self.avItem = nil;
}

- (void)teardownCurrentItem {
	[self detachCurrentItemObservers];
	AVPlayer *oldPlayer = self.avPlayer;
	if (oldPlayer == nil) {
		return;
	}
	[oldPlayer pause];
	if (oldPlayer.currentItem != nil) {
		id observer = self.avTimeObserver;
		self.avTimeObserver = nil;
		if (observer != nil) {
			[oldPlayer removeTimeObserver:observer];
		}
		[self setupAVPlayerOnMainThread];
		dispatch_async(self.teardownQueue, ^{
			[oldPlayer replaceCurrentItemWithPlayerItem:nil];
		});
	}
}

- (void)observeItem:(AVPlayerItem *)item {
	if (item == nil) {
		return;
	}
	[item addObserver:self forKeyPath:@"status"
			  options:NSKeyValueObservingOptionNew
			  context:kKMItemStatusContext];
	[item addObserver:self forKeyPath:@"playbackLikelyToKeepUp"
			  options:NSKeyValueObservingOptionNew
			  context:kKMItemKeepUpContext];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(itemDidPlayToEnd:)
												 name:AVPlayerItemDidPlayToEndTimeNotification
											   object:item];
}

#pragma mark - Queue & persistence

- (NSString *)buildQueueFilePath {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *cachesDir = ([paths count] > 0)
		? [paths objectAtIndex:0]
		: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches"];
	[[NSFileManager defaultManager] createDirectoryAtPath:cachesDir
							  withIntermediateDirectories:YES
											   attributes:nil
													error:NULL];
	return [cachesDir stringByAppendingPathComponent:@"last_queue.json"];
}

- (NSString *)savedQueueFilePath {
	return self.queueFilePath;
}

- (void)persistQueueAsync {
	[self writeSavedQueueNowAsync:NO];
}

- (void)writeSavedQueueNowAsync:(BOOL)immediate {
	NSArray *queueCopy = [self.queue copy];
	NSInteger index = self.currentIndex;
	KMPlaybackMode mode = self.playbackMode;
	BOOL isFM = self.isFMMode;
	NSString *path = self.queueFilePath;
	if ([queueCopy count] == 0 || index == NSNotFound) {
		return;
	}
	self.persistGeneration += 1;
	NSUInteger token = self.persistGeneration;

	dispatch_block_t work = ^{
		if (!immediate && token != self.persistGeneration) {
			return;
		}
		@autoreleasepool {
			NSMutableArray *serialized = [NSMutableArray arrayWithCapacity:[queueCopy count]];
			for (KMTrack *track in queueCopy) {
				@autoreleasepool {
					if ([track isKindOfClass:[KMTrack class]]) {
						[serialized addObject:[track dictionaryRepresentation]];
					}
				}
			}
			NSDictionary *payload = @{
				@"tracks": serialized,
				@"currentIndex": @(index),
				@"playbackMode": @(mode),
				@"isFM": @(isFM),
			};
			NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
			if (data != nil) {
				[data writeToFile:path atomically:YES];
			}
		}
	};

	if (immediate) {
		dispatch_async(self.persistQueue, work);
	} else {
		dispatch_time_t when = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kKMPersistDebounceSeconds * NSEC_PER_SEC));
		dispatch_after(when, self.persistQueue, work);
	}
}

- (BOOL)restoreLastQueueIfNeeded {
	if ([self.queue count] > 0 && self.currentIndex != NSNotFound) {
		return NO;
	}
	NSMutableArray *restored = [NSMutableArray array];
	NSInteger index = 0;
	KMPlaybackMode mode = KMPlaybackModeSequential;
	BOOL isFM = NO;
	@autoreleasepool {
		NSData *data = [NSData dataWithContentsOfFile:self.queueFilePath];
		if (data == nil) {
			return NO;
		}
		id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (![parsed isKindOfClass:[NSDictionary class]]) {
			return NO;
		}
		NSArray *rawTracks = [parsed objectForKey:@"tracks"];
		if (![rawTracks isKindOfClass:[NSArray class]] || [rawTracks count] == 0) {
			return NO;
		}
		for (id item in rawTracks) {
			@autoreleasepool {
				if (![item isKindOfClass:[NSDictionary class]]) continue;
				KMTrack *track = [KMTrack trackWithDictionary:item];
				if (track != nil && [track hasValidIdentifier]) {
					[restored addObject:track];
				}
			}
		}
		if ([restored count] == 0) {
			return NO;
		}

		index = [[parsed objectForKey:@"currentIndex"] integerValue];
		if (index < 0 || index >= (NSInteger)[restored count]) {
			index = 0;
		}
		NSInteger modeRaw = [[parsed objectForKey:@"playbackMode"] integerValue];
		mode = (modeRaw >= KMPlaybackModeSequential && modeRaw <= KMPlaybackModeShuffle)
			? (KMPlaybackMode)modeRaw : KMPlaybackModeSequential;
		isFM = [[parsed objectForKey:@"isFM"] boolValue];
	}

	self.queue = restored;
	self.currentIndex = index;
	self.playbackMode = mode;
	self.isFMMode = isFM;
	self.hasActiveItem = NO;
	self.cachedIsPlaying = NO;
	self.isLoading = NO;
	self.cachedCurrentTime = 0.0;
	KMTrack *restoredTrack = [self currentTrack];
	self.cachedDuration = (restoredTrack != nil && restoredTrack.durationMs > 0)
		? ((double)restoredTrack.durationMs / 1000.0)
		: 0.0;
	self.lyricSourceLabel = restoredTrack.isLocal ? @"本地音乐" : @"";
	[self rebuildShuffleOrder];
	[self updateNowPlayingInfoIncludingArtwork:NO];

	[[KMDiagnostics shared] log:@"queue: restored %lu tracks (index=%ld, fm=%d)",
		(unsigned long)[self.queue count], (long)self.currentIndex, isFM ? 1 : 0];

	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerTrackDidChangeNotification
														object:self];
	[self postStateChange];
	return YES;
}

- (void)clearSavedQueue {
	NSString *path = self.queueFilePath;
	dispatch_sync(self.persistQueue, ^{
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
	});
	[[KMDiagnostics shared] log:@"queue: cleared saved last_queue.json"];
}

- (void)playQueue:(NSArray *)tracks startIndex:(NSInteger)startIndex {
	if ([tracks count] == 0) {
		[[KMDiagnostics shared] log:@"playQueue: empty queue, ignoring"];
		return;
	}
	self.isFMMode = NO;
	self.queue = [tracks isKindOfClass:[NSMutableArray class]] ? [tracks copy] : tracks;
	self.consecutiveFailures = 0;
	if (self.playbackMode == KMPlaybackModeShuffle) {
		[self rebuildShuffleOrder];
	} else {
		[self.shuffleOrder removeAllObjects];
	}

	NSInteger index = startIndex;
	if (index < 0 || index >= (NSInteger)[self.queue count]) {
		index = 0;
	}
	[self startTrackAtIndex:index];
}

- (void)startPersonalFMWithTracks:(NSArray *)tracks {
	if ([tracks count] == 0) {
		[[KMDiagnostics shared] log:@"fm: empty batch, ignoring"];
		return;
	}
	self.isFMMode = YES;
	self.playbackMode = KMPlaybackModeSequential;
	self.queue = [tracks copy];
	self.consecutiveFailures = 0;
	[self rebuildShuffleOrder];
	[self startTrackAtIndex:0];
}

- (void)fmTrashCurrentTrack {
	if (!self.isFMMode) {
		return;
	}
	KMTrack *track = [self currentTrack];
	if (track == nil) {
		return;
	}
	long long tid = track.trackId;
	[[KMDiagnostics shared] log:@"fm: trashing track %lld (%@)", tid, track.name];
	[KMToast showMessage:@"已标记不喜欢，跳过"];
	[[KMAPIClient sharedClient] fmTrashTrackId:tid completion:^(NSError *error) {
		if (error != nil) {
			[[KMDiagnostics shared] log:@"fm: trash failed %@", [error localizedDescription]];
		}
	}];
	[self playNext];
}

- (void)refillPersonalFMIfNeededAndAdvance:(BOOL)advanceOnArrival {
	if (!self.isFMMode || self.fetchingMoreFM) {
		return;
	}
	self.fetchingMoreFM = YES;
	__weak KMPlayerManager *weakSelf = self;
	[[KMAPIClient sharedClient] fetchPersonalFM:^(NSArray *tracks, NSError *error) {
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		strongSelf.fetchingMoreFM = NO;
		if (error != nil || [tracks count] == 0) {
			[[KMDiagnostics shared] log:@"fm: refill failed %@", [error localizedDescription]];
			return;
		}
		if (!strongSelf.isFMMode) {
			return;
		}
		NSMutableArray *merged = [strongSelf.queue mutableCopy];
		[merged addObjectsFromArray:tracks];
		strongSelf.queue = [merged copy];
		[strongSelf rebuildShuffleOrder];
		[strongSelf persistQueueAsync];
		[[KMDiagnostics shared] log:@"fm: appended %lu tracks (total=%lu)",
			(unsigned long)[tracks count], (unsigned long)[strongSelf.queue count]];
		if (advanceOnArrival) {
			NSInteger next = [strongSelf nextIndex];
			if (next != NSNotFound) {
				[strongSelf startTrackAtIndex:next];
			}
		} else {
			if (strongSelf.preloadItem == nil &&
				strongSelf.avItem != nil &&
				[strongSelf.avItem status] == AVPlayerItemStatusReadyToPlay) {
				[strongSelf prefetchUpcomingTracks];
			}
			[strongSelf postStateChange];
		}
	}];
}

- (void)rebuildShuffleOrder {
	[self.shuffleOrder removeAllObjects];
	if (self.playbackMode != KMPlaybackModeShuffle) {
		return;
	}
	NSUInteger count = [self.queue count];
	for (NSUInteger i = 0; i < count; i++) {
		[self.shuffleOrder addObject:@(i)];
	}
	for (NSUInteger i = count; i > 1; i--) {
		NSUInteger j = (NSUInteger)arc4random() % i;
		[self.shuffleOrder exchangeObjectAtIndex:i - 1 withObjectAtIndex:j];
	}
}

- (void)setPlaybackMode:(KMPlaybackMode)mode {
	_playbackMode = mode;
	[self rebuildShuffleOrder];
	[self persistQueueAsync];
	[[KMDiagnostics shared] log:@"playback mode: %ld", (long)mode];
	[self postStateChange];
	if (self.avItem != nil && [self.avItem status] == AVPlayerItemStatusReadyToPlay) {
		[self prefetchUpcomingTracks];
	}
}

- (KMTrack *)currentTrack {
	if (self.currentIndex == NSNotFound || self.currentIndex >= (NSInteger)[self.queue count]) {
		return nil;
	}
	return [self.queue objectAtIndex:(NSUInteger)self.currentIndex];
}

- (BOOL)isPlaying {
	return self.avPlayer.rate > 0.0f && self.avItem != nil
		&& [self.avItem status] == AVPlayerItemStatusReadyToPlay;
}

- (BOOL)currentItemFailed {
	return (self.avItem != nil && [self.avItem status] == AVPlayerItemStatusFailed);
}

- (NSTimeInterval)currentTime {
	if (self.avItem == nil) {
		return 0.0;
	}
	return self.cachedCurrentTime;
}

- (NSTimeInterval)duration {
	if (self.avItem == nil) {
		return 0.0;
	}
	NSTimeInterval time = CMTimeGetSeconds([self.avItem duration]);
	return (isnan(time) || time <= 0.0) ? self.cachedDuration : time;
}

#pragma mark - Track switching

- (void)startTrackAtIndex:(NSInteger)index {
	[self startTrackAtIndex:index preservingRetries:NO debounced:NO];
}

- (void)startTrackAtIndex:(NSInteger)index preservingRetries:(BOOL)preservingRetries {
	[self startTrackAtIndex:index preservingRetries:preservingRetries debounced:NO];
}

- (BOOL)hasValidPreloadForTrackKey:(NSString *)trackKey {
	if ([trackKey length] == 0 || self.preloadPlayer == nil || self.preloadItem == nil) {
		return NO;
	}
	if (![self.preloadTrackKey isEqualToString:trackKey]) {
		return NO;
	}
	if ([self.preloadItem status] == AVPlayerItemStatusFailed) {
		return NO;
	}
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	if (self.preloadExpiresAt > 0.0 && now >= self.preloadExpiresAt) {
		return NO;
	}
	return YES;
}

- (NSString *)preloadedTrackKey {
	return self.preloadTrackKey;
}

- (BOOL)isPreloadedItemReady {
	return (self.preloadItem != nil && [self.preloadItem status] == AVPlayerItemStatusReadyToPlay);
}

- (BOOL)isPreloadedItemBuffered {
	return (self.preloadItem != nil &&
			[self.preloadItem status] == AVPlayerItemStatusReadyToPlay &&
			[self.preloadItem isPlaybackLikelyToKeepUp]);
}

- (void)clearPreloadedItem {
	self.preloadGeneration += 1;
	[self.preloadArtworkRequest cancel];
	self.preloadArtworkRequest = nil;
	AVPlayerItem *item = self.preloadItem;
	if (item != nil) {
		@try { [item removeObserver:self forKeyPath:@"status" context:kKMPreloadStatusContext]; } @catch (NSException *e) {}
		@try { [item removeObserver:self forKeyPath:@"playbackLikelyToKeepUp" context:kKMPreloadKeepUpContext]; } @catch (NSException *e) {}
		self.preloadItem = nil;
	}
	AVPlayer *oldPreloadPlayer = self.preloadPlayer;
	self.preloadPlayer = nil;
	if (oldPreloadPlayer != nil) {
		[oldPreloadPlayer pause];
		dispatch_async(self.teardownQueue, ^{
			[oldPreloadPlayer replaceCurrentItemWithPlayerItem:nil];
		});
	}
	self.preloadTrackKey = nil;
	self.preloadEntry = nil;
	self.preloadExpiresAt = 0.0;
}

- (void)clearMemoryCaches {
	[self clearPreloadedItem];
	[self.prefetchedLyrics removeAllObjects];
}

- (void)startTrackAtIndex:(NSInteger)index
		preservingRetries:(BOOL)preservingRetries
				debounced:(BOOL)debounced {
	if (index < 0 || index >= (NSInteger)[self.queue count]) {
		return;
	}
	CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
	NSUInteger gen = [self bumpSwitchGeneration];

	self.currentIndex = index;
	if (!preservingRetries) {
		self.itemRetries = 0;
	}
	KMTrack *track = [self.queue objectAtIndex:(NSUInteger)index];
	NSString *trackKey = [track trackIdString];
	BOOL hasPreload = [self hasValidPreloadForTrackKey:trackKey];
	BOOL preloadReady = (hasPreload && [self.preloadItem status] == AVPlayerItemStatusReadyToPlay);

	[self detachCurrentItemObservers];
	self.hasActiveItem = YES;
	self.lastSwitchWasPreloaded = hasPreload;
	self.isLoading = !preloadReady;
	self.cachedIsPlaying = NO;
	self.cachedCurrentTime = 0.0;
	if (preloadReady) {
		NSTimeInterval preDur = CMTimeGetSeconds([self.preloadItem duration]);
		self.cachedDuration = (!isnan(preDur) && preDur > 0.0) ? preDur : 0.0;
	} else {
		self.cachedDuration = 0.0;
	}
	[self cancelArtworkRequest];
	self.currentArtwork = nil;
	self.currentArtworkTrackKey = nil;
	self.currentAudioSource = hasPreload ? (self.preloadEntry.source ?: @"") : (track.isLocal ? @"local" : @"");
	self.currentAudioBitrate = hasPreload ? self.preloadEntry.bitrate : 0;
	[self.lyricIndex clear];
	self.lyricSourceLabel = track.isLocal ? @"本地音乐" : @"";
	self.lastLyricText = nil;
	self.lastLyricIndex = NSNotFound;

	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerTrackDidChangeNotification
														object:self];
	[self postStateChange];
	[self persistQueueAsync];

	double mainThreadMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
	self.lastSwitchLatencyMs = mainThreadMs;
	[[KMDiagnostics shared] log:@"switch: gen=%lu idx=%ld mainThread=%.2fms track=%@ preload=%d ready=%d",
		(unsigned long)gen, (long)index, mainThreadMs, trackKey,
		hasPreload ? 1 : 0, preloadReady ? 1 : 0];

	__weak KMPlayerManager *weakSelf = self;
	dispatch_async(dispatch_get_main_queue(), ^{
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil || gen != [strongSelf currentSwitchGeneration]) {
			return;
		}
		[strongSelf.avPlayer pause];
		if (!hasPreload) {
			[strongSelf teardownCurrentItem];
		}
		[strongSelf updateNowPlayingInfoIncludingArtwork:YES];
		[strongSelf loadLyricsForCurrentTrack];
	});

	dispatch_block_t startResolve = ^{
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil || gen != [strongSelf currentSwitchGeneration]) {
			return;
		}
		if ([strongSelf hasValidPreloadForTrackKey:trackKey]) {
			[strongSelf promotePreloadedPlayerForTrack:track generation:gen];
		} else {
			[strongSelf clearPreloadedItem];
			[strongSelf beginResolveTrack:track generation:gen];
		}
	};

	if (debounced) {
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kKMSkipDebounceSeconds * NSEC_PER_SEC)),
					   dispatch_get_main_queue(),
					   startResolve);
	} else {
		dispatch_async(dispatch_get_main_queue(), startResolve);
	}
}

- (void)promotePreloadedPlayerForTrack:(KMTrack *)track generation:(NSUInteger)gen {
	if (gen != [self currentSwitchGeneration] || self.preloadPlayer == nil || self.preloadItem == nil) {
		return;
	}
	AVPlayer *oldPlayer = self.avPlayer;
	id oldObserver = self.avTimeObserver;
	self.avTimeObserver = nil;
	if (oldObserver != nil && oldPlayer != nil) {
		[oldPlayer removeTimeObserver:oldObserver];
	}
	if (oldPlayer != nil) {
		[oldPlayer pause];
	}

	AVPlayer *newPlayer = self.preloadPlayer;
	AVPlayerItem *newItem = self.preloadItem;
	KMAudioEntry *entry = self.preloadEntry;

	@try { [newItem removeObserver:self forKeyPath:@"status" context:kKMPreloadStatusContext]; } @catch (NSException *e) {}
	@try { [newItem removeObserver:self forKeyPath:@"playbackLikelyToKeepUp" context:kKMPreloadKeepUpContext]; } @catch (NSException *e) {}
	self.preloadPlayer = nil;
	self.preloadItem = nil;
	self.preloadTrackKey = nil;
	self.preloadEntry = nil;
	self.preloadExpiresAt = 0.0;

	self.avPlayer = newPlayer;
	self.avItem = newItem;
	[self attachTimeObserverToPlayer:newPlayer];
	[self observeItem:newItem];

	self.currentAudioSource = entry.source ?: (track.isLocal ? @"local" : @"");
	self.currentAudioBitrate = entry.bitrate;

	[newPlayer play];

	if (oldPlayer != nil) {
		dispatch_async(self.teardownQueue, ^{
			[oldPlayer replaceCurrentItemWithPlayerItem:nil];
		});
	}

	AVPlayerItemStatus status = [newItem status];
	[[KMDiagnostics shared] log:@"preload-hit: promoted %@ [%@ br=%ld status=%ld]",
		[track trackIdString], self.currentAudioSource, (long)self.currentAudioBitrate, (long)status];

	if (status == AVPlayerItemStatusReadyToPlay) {
		NSTimeInterval dur = CMTimeGetSeconds([newItem duration]);
		if (isnan(dur) || dur <= 0.0) {
			dur = 0.0;
		}
		self.isLoading = NO;
		self.consecutiveFailures = 0;
		if (dur > 0.0) {
			self.cachedDuration = dur;
		}
		self.cachedIsPlaying = (newPlayer.rate > 0.0f);
		[[KMDiagnostics shared] log:@"status: ReadyToPlay duration=%.2f playing=%d (preloaded)",
			dur, self.cachedIsPlaying ? 1 : 0];
		[self updateNowPlayingInfoIncludingArtwork:YES];
		[self prefetchUpcomingTracks];
		if (self.isFMMode && (self.currentIndex + 1 >= (NSInteger)[self.queue count])) {
			[self refillPersonalFMIfNeededAndAdvance:NO];
		}
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerItemDidBecomeReadyNotification
															object:self];
		[self postStateChange];
	} else if (status == AVPlayerItemStatusFailed) {
		self.isLoading = NO;
		self.cachedIsPlaying = NO;
		[[KMDiagnostics shared] log:@"status: Failed %@ (preloaded)", [[newItem error] localizedDescription]];
		[self handleTrackFailure];
	} else {
		[self updateNowPlayingInfoIncludingArtwork:NO];
		[self postStateChange];
	}
}

- (void)beginResolveTrack:(KMTrack *)track generation:(NSUInteger)gen {
	if (gen != [self currentSwitchGeneration]) {
		return;
	}
	if (track.isLocal) {
		if (track.localAssetURL == nil) {
			[[KMDiagnostics shared] log:@"local track %@: missing assetURL", [track trackIdString]];
			self.isLoading = NO;
			[self handleTrackFailure];
			return;
		}
		KMAudioEntry *localEntry = [[KMAudioEntry alloc] init];
		localEntry.urlString = [track.localAssetURL absoluteString];
		localEntry.source = @"local";
		localEntry.bitrate = 0;
		localEntry.isTrial = NO;
		[self installItemForTrack:track withEntry:localEntry generation:gen];
		return;
	}

	NSString *trackKey = [track trackIdString];
	long long trackId = track.trackId;
	__weak KMPlayerManager *weakSelf = self;
	[[KMAPIClient sharedClient] resolveAudioForTrack:track
										  completion:^(KMAudioEntry *entry, NSError *error) {
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		if (gen != [strongSelf currentSwitchGeneration]) {
			[[KMDiagnostics shared] log:@"resolve %lld: dropped (gen changed)", trackId];
			return;
		}
		KMTrack *current = [strongSelf currentTrack];
		if (current == nil || ![[current trackIdString] isEqualToString:trackKey]) {
			[[KMDiagnostics shared] log:@"resolve %lld: dropped (track changed)", trackId];
			return;
		}
		if (error != nil || entry == nil || [entry.urlString length] == 0) {
			[[KMDiagnostics shared] log:@"track %lld: resolve failed %@",
				trackId, [error localizedDescription] ?: @"no source"];
			strongSelf.isLoading = NO;
			[strongSelf handleTrackFailure];
			return;
		}
		[strongSelf installItemForTrack:track withEntry:entry generation:gen];
	}];
}

- (void)installItemForTrack:(KMTrack *)track
				  withEntry:(KMAudioEntry *)entry
				 generation:(NSUInteger)gen {
	if (gen != [self currentSwitchGeneration]) {
		return;
	}
	NSURL *url = track.isLocal ? track.localAssetURL : [NSURL URLWithString:entry.urlString];
	if (url == nil) {
		self.isLoading = NO;
		[self handleTrackFailure];
		return;
	}

	__weak KMPlayerManager *weakSelf = self;
	dispatch_async(self.teardownQueue, ^{
		dispatch_async(dispatch_get_main_queue(), ^{
			KMPlayerManager *strongSelf = weakSelf;
			if (strongSelf == nil || gen != [strongSelf currentSwitchGeneration]) {
				return;
			}
			strongSelf.currentAudioSource = entry.source ?: @"";
			strongSelf.currentAudioBitrate = entry.bitrate;

			[strongSelf detachCurrentItemObservers];
			if (strongSelf.avPlayer != nil && strongSelf.avPlayer.currentItem != nil) {
				[strongSelf.avPlayer pause];
				[strongSelf.avPlayer replaceCurrentItemWithPlayerItem:nil];
			}
			AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
			if (item == nil) {
				strongSelf.isLoading = NO;
				[strongSelf handleTrackFailure];
				return;
			}
			strongSelf.avItem = item;
			[strongSelf observeItem:item];
			[strongSelf.avPlayer replaceCurrentItemWithPlayerItem:item];
			[strongSelf.avPlayer play];

			[[KMDiagnostics shared] log:@"track %@: %@ - %@ [%@ br=%ld trial=%d]",
				[track trackIdString], track.name, track.artist,
				strongSelf.currentAudioSource, (long)strongSelf.currentAudioBitrate, entry.isTrial ? 1 : 0];
			[strongSelf updateNowPlayingInfoIncludingArtwork:NO];
			[strongSelf postStateChange];
		});
	});
}

- (void)resetFailureCount {
	if (self.consecutiveFailures != 0) {
		self.consecutiveFailures = 0;
	}
}

- (void)handleTrackFailure {
	KMTrack *current = [self currentTrack];
	if (current != nil && !current.isLocal && current.trackId > 0) {
		[[KMAPIClient sharedClient] invalidateAudioCacheForTrackId:current.trackId];
	}
	if (self.itemRetries < kKMItemRetries) {
		self.itemRetries += 1;
		NSInteger retryIndex = self.currentIndex;
		NSUInteger attempt = self.itemRetries;
		[[KMDiagnostics shared] log:@"track failed, retrying same item (%lu/%lu)",
			(unsigned long)attempt, (unsigned long)kKMItemRetries];
		[self performSelector:@selector(retryCurrentTrackAtIndex:)
				   withObject:@(retryIndex)
				   afterDelay:kKMItemRetryDelay];
		return;
	}

	self.consecutiveFailures += 1;
	[[KMDiagnostics shared] log:@"track failed (%lu/%lu consecutive)",
		(unsigned long)self.consecutiveFailures, (unsigned long)kKMMaxConsecutiveFailures];
	if (self.consecutiveFailures >= kKMMaxConsecutiveFailures) {
		[[KMDiagnostics shared] log:@"giving up: too many consecutive failures"];
		[self pause];
		[KMToast showMessage:@"连续播放失败，已停止播放"];
		return;
	}
	[self advanceAfterFailure];
}

- (void)retryCurrentTrackAtIndex:(NSNumber *)index {
	NSInteger target = [index integerValue];
	if (target != self.currentIndex) {
		[[KMDiagnostics shared] log:@"retry: dropped (index moved to %ld)", (long)self.currentIndex];
		return;
	}
	[self startTrackAtIndex:target preservingRetries:YES debounced:NO];
}

- (void)playNext {
	if ([self.queue count] == 0) {
		return;
	}
	[self resetFailureCount];
	if (self.playbackMode == KMPlaybackModeRepeatOne && !self.isFMMode) {
		[self startTrackAtIndex:self.currentIndex preservingRetries:NO debounced:YES];
		return;
	}
	NSInteger next = [self nextIndex];
	if (next == NSNotFound) {
		if (self.isFMMode) {
			[self refillPersonalFMIfNeededAndAdvance:YES];
			return;
		}
		[[KMDiagnostics shared] log:@"queue finished"];
		[self pause];
		return;
	}
	[self startTrackAtIndex:next preservingRetries:NO debounced:YES];
	if (self.isFMMode && (next + 1 >= (NSInteger)[self.queue count])) {
		[self refillPersonalFMIfNeededAndAdvance:NO];
	}
}

- (void)playPrevious {
	if ([self.queue count] == 0) {
		return;
	}
	[self resetFailureCount];
	if ([self currentTime] > 3.0) {
		[self seekToSeconds:0.0];
		return;
	}
	if (self.isFMMode) {
		return;
	}
	NSInteger previous = [self previousIndex];
	if (previous == NSNotFound) {
		previous = self.currentIndex;
	}
	[self startTrackAtIndex:previous preservingRetries:NO debounced:YES];
}

- (void)advanceAfterFailure {
	if ([self.queue count] == 0 || self.currentIndex == NSNotFound) {
		return;
	}
	if (self.playbackMode == KMPlaybackModeRepeatOne) {
		self.playbackMode = KMPlaybackModeSequential;
	}
	NSInteger next = [self nextIndex];
	if (next == NSNotFound) {
		if (self.isFMMode) {
			[self refillPersonalFMIfNeededAndAdvance:YES];
			return;
		}
		[[KMDiagnostics shared] log:@"no further track to try"];
		[self pause];
		return;
	}
	[self startTrackAtIndex:next];
}

- (NSInteger)nextIndex {
	NSInteger count = (NSInteger)[self.queue count];
	if (count == 0 || self.currentIndex == NSNotFound) {
		return NSNotFound;
	}
	if (self.playbackMode == KMPlaybackModeShuffle) {
		NSUInteger position = [self.shuffleOrder indexOfObject:@(self.currentIndex)];
		if (position == NSNotFound || position + 1 >= [self.shuffleOrder count]) {
			return NSNotFound;
		}
		return [[self.shuffleOrder objectAtIndex:position + 1] integerValue];
	}
	NSInteger next = self.currentIndex + 1;
	if (next >= count) {
		return NSNotFound;
	}
	return next;
}

- (NSInteger)previousIndex {
	NSInteger count = (NSInteger)[self.queue count];
	if (count == 0 || self.currentIndex == NSNotFound) {
		return NSNotFound;
	}
	if (self.playbackMode == KMPlaybackModeShuffle) {
		NSUInteger position = [self.shuffleOrder indexOfObject:@(self.currentIndex)];
		if (position == NSNotFound || position == 0) {
			return NSNotFound;
		}
		return [[self.shuffleOrder objectAtIndex:position - 1] integerValue];
	}
	NSInteger previous = self.currentIndex - 1;
	if (previous < 0) {
		return NSNotFound;
	}
	return previous;
}

#pragma mark - Transport

- (void)play {
	if (self.avItem == nil) {
		// Cold-restored queue: resolve & stream the restored current track now.
		if ([self currentTrack] != nil) {
			[self startTrackAtIndex:self.currentIndex];
		}
		return;
	}
	[self.avPlayer play];
	self.cachedIsPlaying = ([self.avItem status] == AVPlayerItemStatusReadyToPlay);
	[self postStateChange];
	[self updateNowPlayingInfoIncludingArtwork:NO];
}

- (void)pause {
	[self.avPlayer pause];
	self.cachedIsPlaying = NO;
	self.isLoading = NO;
	[self postStateChange];
	[self updateNowPlayingInfoIncludingArtwork:NO];
}

- (void)togglePlayPause {
	if ([self isPlaying]) {
		[self pause];
	} else {
		[self play];
	}
}

- (void)seekToSeconds:(NSTimeInterval)seconds {
	if (self.avItem == nil) {
		return;
	}
	if (seconds < 0.0) {
		seconds = 0.0;
	}
	NSTimeInterval duration = [self duration];
	if (duration > 0.0 && seconds >= duration) {
		seconds = MAX(0.0, duration - 1.0);
	}
	self.cachedCurrentTime = seconds;
	NSUInteger gen = [self currentSwitchGeneration];
	[[KMDiagnostics shared] log:@"seek: %.2f s (duration %.2f)", seconds, duration];
	__weak KMPlayerManager *weakSelf = self;
	[self.avPlayer seekToTime:CMTimeMakeWithSeconds(seconds, NSEC_PER_SEC)
			  toleranceBefore:CMTimeMakeWithSeconds(0.5, NSEC_PER_SEC)
			   toleranceAfter:CMTimeMakeWithSeconds(0.5, NSEC_PER_SEC)
			completionHandler:^(BOOL finished) {
		dispatch_async(dispatch_get_main_queue(), ^{
			KMPlayerManager *strongSelf = weakSelf;
			if (strongSelf == nil || gen != [strongSelf currentSwitchGeneration]) {
				return;
			}
			NSTimeInterval exact = CMTimeGetSeconds([strongSelf.avPlayer currentTime]);
			if (!isnan(exact) && exact >= 0.0) {
				strongSelf.cachedCurrentTime = exact;
			}
			[[KMDiagnostics shared] log:@"seek: finished=%d at %.2f",
				finished ? 1 : 0, strongSelf.cachedCurrentTime];
			[strongSelf updateNowPlayingInfoIncludingArtwork:NO];
			[strongSelf postStateChange];
		});
	}];
}

#pragma mark - Sleep timer

- (void)stopSleepCountdownSource {
	if (self.sleepTimer != nil) {
		dispatch_source_cancel(self.sleepTimer);
		self.sleepTimer = nil;
	}
}

- (void)setSleepTimerMinutes:(NSInteger)minutes {
	if (minutes <= 0) {
		[self cancelSleepTimer];
		return;
	}
	[self setSleepTimerSeconds:(minutes * 60)];
}

- (void)setSleepTimerSeconds:(NSInteger)seconds {
	[self stopSleepCountdownSource];
	if (seconds <= 0) {
		[self cancelSleepTimer];
		return;
	}
	self.sleepTimerMode = KMSleepTimerCountdown;
	self.sleepRemainingSeconds = seconds;
	__weak KMPlayerManager *weakSelf = self;
	dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
	dispatch_source_set_timer(timer,
							  dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
							  (uint64_t)(1.0 * NSEC_PER_SEC),
							  (uint64_t)(0.1 * NSEC_PER_SEC));
	dispatch_source_set_event_handler(timer, ^{
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		if (strongSelf.sleepTimerMode != KMSleepTimerCountdown) {
			[strongSelf stopSleepCountdownSource];
			return;
		}
		strongSelf.sleepRemainingSeconds -= 1;
		if (strongSelf.sleepRemainingSeconds <= 0) {
			[strongSelf stopSleepCountdownSource];
			strongSelf.sleepTimerMode = KMSleepTimerOff;
			strongSelf.sleepRemainingSeconds = 0;
			[[KMDiagnostics shared] log:@"sleep: countdown expired, pausing"];
			[strongSelf pause];
			[KMToast showMessage:@"定时停止已触发，已暂停播放"];
		}
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerSleepTimerDidChangeNotification
															object:strongSelf];
	});
	self.sleepTimer = timer;
	dispatch_resume(timer);
	[[KMDiagnostics shared] log:@"sleep: countdown started (%lds)", (long)seconds];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerSleepTimerDidChangeNotification
														object:self];
}

- (void)setStopAfterCurrentTrack {
	[self stopSleepCountdownSource];
	[self clearPreloadedItem];
	self.sleepTimerMode = KMSleepTimerAfterCurrentTrack;
	self.sleepRemainingSeconds = 0;
	[[KMDiagnostics shared] log:@"sleep: armed stop-after-current-track"];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerSleepTimerDidChangeNotification
														object:self];
}

- (void)cancelSleepTimer {
	[self stopSleepCountdownSource];
	self.sleepTimerMode = KMSleepTimerOff;
	self.sleepRemainingSeconds = 0;
	[[KMDiagnostics shared] log:@"sleep: cancelled"];
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerSleepTimerDidChangeNotification
														object:self];
}

#pragma mark - Progress + lyrics

- (void)syncLyricForCurrentTime {
	if ([self.lyricIndex count] == 0) {
		return;
	}
	if (self.lyricIndex.isUntimed) {
		return;
	}
	NSInteger timeMs = (NSInteger)([self currentTime] * 1000.0);
	NSUInteger index = [self.lyricIndex indexForTimeMs:timeMs];
	if (index == self.lastLyricIndex) {
		return;
	}
	self.lastLyricIndex = index;
	NSString *text = [self.lyricIndex currentTextForTimeMs:timeMs];
	self.lastLyricText = text ?: @"";
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerLyricDidChangeNotification
														object:self];
}

- (void)loadLyricsForCurrentTrack {
	KMTrack *track = [self currentTrack];
	if (track == nil) {
		return;
	}
	NSUInteger gen = [self currentSwitchGeneration];
	NSString *trackKey = [track trackIdString];
	__weak KMPlayerManager *weakSelf = self;

	if (track.isLocal) {
		[[KMLocalMusicService shared] fetchLyricsForLocalTrack:track
													completion:^(KMLocalLyricResult *result) {
			KMPlayerManager *strongSelf = weakSelf;
			if (strongSelf == nil || gen != [strongSelf currentSwitchGeneration]) {
				return;
			}
			KMTrack *current = [strongSelf currentTrack];
			if (current == nil || ![[current trackIdString] isEqualToString:trackKey]) {
				return;
			}
			strongSelf.lyricSourceLabel = result.sourceLabel ?: @"本地音乐";
			if ([result.lines count] > 0) {
				[strongSelf.lyricIndex setLines:result.lines untimed:result.untimed];
				strongSelf.lastLyricIndex = NSNotFound;
				strongSelf.lastLyricText = nil;
				[[KMDiagnostics shared] log:@"lyric local (%@): %lu lines untimed=%d",
					strongSelf.lyricSourceLabel, (unsigned long)[result.lines count], result.untimed ? 1 : 0];
				[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerLyricDidChangeNotification
																	object:strongSelf];
				[strongSelf syncLyricForCurrentTime];
			} else {
				[strongSelf.lyricIndex clear];
				[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerLyricDidChangeNotification
																	object:strongSelf];
			}
		}];
		return;
	}

	if (track.trackId <= 0) {
		return;
	}
	long long trackId = track.trackId;
	NSArray *cachedLines = [self.prefetchedLyrics objectForKey:@(trackId)];
	if ([cachedLines isKindOfClass:[NSArray class]]) {
		[self.lyricIndex setLines:cachedLines untimed:NO];
		self.lastLyricIndex = NSNotFound;
		[[KMDiagnostics shared] log:@"lyric %lld: %lu lines (prefetched)", trackId, (unsigned long)[cachedLines count]];
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerLyricDidChangeNotification
															object:self];
		[self syncLyricForCurrentTime];
		return;
	}
	[[KMAPIClient sharedClient] fetchLyricForTrackId:trackId completion:^(NSArray *lines, NSError *error) {
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil || gen != [strongSelf currentSwitchGeneration]) {
			return;
		}
		KMTrack *current = [strongSelf currentTrack];
		if (current == nil || current.trackId != trackId) {
			[[KMDiagnostics shared] log:@"lyric %lld: dropped (track changed)", trackId];
			return;
		}
		if (error != nil) {
			[[KMDiagnostics shared] log:@"lyric %lld: failed %@", trackId, [error localizedDescription]];
			return;
		}
		[strongSelf.lyricIndex setLines:lines untimed:NO];
		strongSelf.lastLyricIndex = NSNotFound;
		[[KMDiagnostics shared] log:@"lyric %lld: %lu lines", trackId, (unsigned long)[lines count]];
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerLyricDidChangeNotification
															object:strongSelf];
		[strongSelf syncLyricForCurrentTime];
	}];
}

#pragma mark - Next-track silent URL + AVPlayerItem preload

- (void)installPreloadItemForTrack:(KMTrack *)track
							 entry:(KMAudioEntry *)entry
						generation:(NSUInteger)pGen {
	if (pGen != self.preloadGeneration || track == nil || entry == nil) {
		return;
	}
	NSURL *url = track.isLocal ? track.localAssetURL : [NSURL URLWithString:entry.urlString];
	if (url == nil) {
		return;
	}
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	if (item == nil) {
		return;
	}
	AVPlayer *player = [[AVPlayer alloc] initWithPlayerItem:item];
	if (player == nil) {
		return;
	}
	[item addObserver:self forKeyPath:@"status"
			  options:NSKeyValueObservingOptionNew
			  context:kKMPreloadStatusContext];
	[item addObserver:self forKeyPath:@"playbackLikelyToKeepUp"
			  options:NSKeyValueObservingOptionNew
			  context:kKMPreloadKeepUpContext];

	self.preloadPlayer = player;
	self.preloadItem = item;
	self.preloadTrackKey = [track trackIdString];
	self.preloadEntry = entry;
	self.preloadExpiresAt = (entry.expiresAt > 0.0)
		? entry.expiresAt
		: ([[NSDate date] timeIntervalSince1970] + 540.0);

	[[KMDiagnostics shared] log:@"preload: buffering %@ [%@]",
		self.preloadTrackKey, entry.source ?: @"-"];
}

- (void)prefetchUpcomingTracks {
	if (self.sleepTimerMode == KMSleepTimerAfterCurrentTrack ||
		(self.playbackMode == KMPlaybackModeRepeatOne && !self.isFMMode)) {
		[self clearPreloadedItem];
		return;
	}
	NSInteger nextIdx = [self nextIndex];
	if (nextIdx == NSNotFound || nextIdx < 0 || nextIdx >= (NSInteger)[self.queue count]) {
		[self clearPreloadedItem];
		return;
	}
	KMTrack *nextTrack = [self.queue objectAtIndex:(NSUInteger)nextIdx];
	if (nextTrack == nil) {
		[self clearPreloadedItem];
		return;
	}
	NSString *nextKey = [nextTrack trackIdString];
	if ([self hasValidPreloadForTrackKey:nextKey]) {
		return;
	}
	[self clearPreloadedItem];
	self.preloadGeneration += 1;
	NSUInteger pGen = self.preloadGeneration;

	// Pre-warm 400x400 cover into KMImageLoader 6-entry LRU cache.
	if (nextTrack.isLocal && nextTrack.localPersistentID != nil) {
		if ([[KMImageLoader shared] cachedLocalArtworkForPersistentID:nextTrack.localPersistentID
															  pixelSize:kKMLockScreenArtworkSize] == nil) {
			self.preloadArtworkRequest = [[KMImageLoader shared] loadLocalArtworkForPersistentID:nextTrack.localPersistentID
																						 pixelSize:kKMLockScreenArtworkSize
																						completion:nil];
		}
	} else if (!nextTrack.isLocal && [nextTrack.coverLargePath length] > 0) {
		NSURL *coverURL = [[KMAPIClient sharedClient] coverURLForPath:nextTrack.coverLargePath
																 size:kKMLockScreenArtworkSize];
		if (coverURL != nil && [[KMImageLoader shared] cachedImageForURL:coverURL] == nil) {
			self.preloadArtworkRequest = [[KMImageLoader shared] loadImageWithURL:coverURL completion:nil];
		}
	}

	if (nextTrack.isLocal) {
		if (nextTrack.localAssetURL != nil) {
			KMAudioEntry *localEntry = [[KMAudioEntry alloc] init];
			localEntry.urlString = [nextTrack.localAssetURL absoluteString];
			localEntry.source = @"local";
			localEntry.bitrate = 0;
			localEntry.isTrial = NO;
			[self installPreloadItemForTrack:nextTrack entry:localEntry generation:pGen];
		}
		return;
	}

	if (nextTrack.trackId <= 0) {
		return;
	}
	long long nextTrackId = nextTrack.trackId;
	__weak KMPlayerManager *weakSelf = self;

	// Pre-warm lyrics into 2-entry in-memory map.
	if ([self.prefetchedLyrics objectForKey:@(nextTrackId)] == nil) {
		[[KMAPIClient sharedClient] fetchLyricForTrackId:nextTrackId completion:^(NSArray *lines, NSError *err) {
			KMPlayerManager *strongSelf = weakSelf;
			if (strongSelf == nil || err != nil || lines == nil) {
				return;
			}
			if ([strongSelf.prefetchedLyrics count] >= 2) {
				[strongSelf.prefetchedLyrics removeAllObjects];
			}
			[strongSelf.prefetchedLyrics setObject:lines forKey:@(nextTrackId)];
		}];
	}

	[[KMDiagnostics shared] log:@"prefetch: warming URL for next track %lld", nextTrackId];
	[[KMAPIClient sharedClient] resolveAudioForTrack:nextTrack
										  completion:^(KMAudioEntry *entry, NSError *error) {
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil || pGen != strongSelf.preloadGeneration || error != nil || entry == nil) {
			return;
		}
		NSInteger curNextIdx = [strongSelf nextIndex];
		if (curNextIdx == NSNotFound || curNextIdx < 0 || curNextIdx >= (NSInteger)[strongSelf.queue count]) {
			return;
		}
		KMTrack *curNext = [strongSelf.queue objectAtIndex:(NSUInteger)curNextIdx];
		if (![[curNext trackIdString] isEqualToString:nextKey]) {
			return;
		}
		[[KMDiagnostics shared] log:@"prefetch: warmed %lld [%@]", nextTrackId, entry.source];
		[strongSelf installPreloadItemForTrack:curNext entry:entry generation:pGen];
	}];
}

#pragma mark - Lock screen (nowPlayingQueue only)

- (void)updateNowPlayingInfoIncludingArtwork:(BOOL)includingArtwork {
	KMTrack *track = [self currentTrack];
	if (track == nil) {
		dispatch_async(self.nowPlayingQueue, ^{
			[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
		});
		return;
	}

	NSString *trackKey = [track trackIdString];
	NSString *title = [track.name copy] ?: @"";
	NSString *artist = [track.artist copy] ?: @"";
	NSString *album = [track.album copy] ?: @"";
	NSTimeInterval dur = self.cachedDuration;
	NSTimeInterval cur = self.cachedCurrentTime;
	BOOL playing = self.cachedIsPlaying;
	UIImage *img = (self.currentArtwork != nil && [self.currentArtworkTrackKey isEqualToString:trackKey])
		? self.currentArtwork : nil;

	dispatch_async(self.nowPlayingQueue, ^{
		NSMutableDictionary *info = [NSMutableDictionary dictionary];
		[info setObject:title forKey:MPMediaItemPropertyTitle];
		[info setObject:artist forKey:MPMediaItemPropertyArtist];
		[info setObject:album forKey:MPMediaItemPropertyAlbumTitle];
		[info setObject:@(dur) forKey:MPMediaItemPropertyPlaybackDuration];
		[info setObject:@(cur) forKey:MPNowPlayingInfoPropertyElapsedPlaybackTime];
		[info setObject:@(playing ? 1.0 : 0.0) forKey:MPNowPlayingInfoPropertyPlaybackRate];
		if (img != nil) {
			MPMediaItemArtwork *artwork = [[MPMediaItemArtwork alloc] initWithImage:img];
			[info setObject:artwork forKey:MPMediaItemPropertyArtwork];
		}
		[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;
	});

	if (includingArtwork && img == nil) {
		[self loadArtworkForTrack:track];
	}
}

- (void)cancelArtworkRequest {
	[self.artworkRequest cancel];
	self.artworkRequest = nil;
}

- (UIImage *)currentArtworkForTrack:(KMTrack *)track {
	if (track == nil || self.currentArtwork == nil) {
		return nil;
	}
	return [self.currentArtworkTrackKey isEqualToString:[track trackIdString]]
		? self.currentArtwork : nil;
}

- (void)adoptArtwork:(UIImage *)image forTrack:(KMTrack *)track {
	if (image == nil || track == nil) {
		return;
	}
	KMTrack *current = [self currentTrack];
	NSString *trackKey = [track trackIdString];
	if (current == nil || ![[current trackIdString] isEqualToString:trackKey]) {
		return;
	}
	if (self.currentArtwork != nil && [self.currentArtworkTrackKey isEqualToString:trackKey]) {
		return;
	}
	[self cancelArtworkRequest];
	self.artworkTrackKey = trackKey;
	self.currentArtwork = image;
	self.currentArtworkTrackKey = trackKey;
	[self updateNowPlayingInfoIncludingArtwork:NO];
	[self postArtworkChangeApplied:YES trackId:track.trackId];
}

- (void)loadArtworkForTrack:(KMTrack *)track {
	NSString *trackKey = [track trackIdString];
	long long trackId = track.trackId;
	if (self.currentArtwork != nil && [self.currentArtworkTrackKey isEqualToString:trackKey]) {
		return;
	}
	self.artworkTrackKey = trackKey;

	// Fast path: 400x400 LRU hit applies immediately without waiting for network/decode!
	UIImage *lruHit = nil;
	if (track.isLocal && track.localPersistentID != nil) {
		lruHit = [[KMImageLoader shared] cachedLocalArtworkForPersistentID:track.localPersistentID
																 pixelSize:kKMLockScreenArtworkSize];
	} else if (!track.isLocal && [track.coverLargePath length] > 0) {
		NSURL *largeURL = [[KMAPIClient sharedClient] coverURLForPath:track.coverLargePath
																 size:kKMLockScreenArtworkSize];
		if (largeURL != nil) {
			lruHit = [[KMImageLoader shared] cachedImageForURL:largeURL];
		}
	}
	if (lruHit != nil) {
		self.currentArtwork = lruHit;
		self.currentArtworkTrackKey = trackKey;
		[self updateNowPlayingInfoIncludingArtwork:NO];
		[self postArtworkChangeApplied:YES trackId:trackId];
		return;
	}

	__weak KMPlayerManager *weakSelf = self;
	void (^applyArtwork)(UIImage *) = ^(UIImage *image) {
		KMPlayerManager *strongSelf = weakSelf;
		if (strongSelf == nil || image == nil) {
			return;
		}
		if (![strongSelf.artworkTrackKey isEqualToString:trackKey]) {
			[[KMDiagnostics shared] log:@"artwork %@: dropped (now %@)",
				trackKey, strongSelf.artworkTrackKey ?: @"-"];
			[strongSelf postArtworkChangeApplied:NO trackId:trackId];
			return;
		}
		KMTrack *current = [strongSelf currentTrack];
		if (current == nil || ![[current trackIdString] isEqualToString:trackKey]) {
			[[KMDiagnostics shared] log:@"artwork %@: dropped (track changed)", trackKey];
			[strongSelf postArtworkChangeApplied:NO trackId:trackId];
			return;
		}

		strongSelf.currentArtwork = image;
		strongSelf.currentArtworkTrackKey = trackKey;
		[strongSelf updateNowPlayingInfoIncludingArtwork:NO];
		[[KMDiagnostics shared] log:@"artwork %@: applied %.0fx%.0f",
			trackKey, [image size].width, [image size].height];
		[strongSelf postArtworkChangeApplied:YES trackId:trackId];
	};

	if (track.isLocal) {
		if (track.localPersistentID == nil) {
			return;
		}
		self.artworkRequest = [[KMImageLoader shared] loadLocalArtworkForPersistentID:track.localPersistentID
																			  pixelSize:kKMLockScreenArtworkSize
																			 completion:applyArtwork];
		return;
	}

	NSURL *url = [[KMAPIClient sharedClient] coverURLForPath:track.coverLargePath
													   size:kKMLockScreenArtworkSize];
	if (url == nil) {
		return;
	}
	self.artworkRequest = [[KMImageLoader shared] loadImageWithURL:url completion:applyArtwork];
}

- (void)postArtworkChangeApplied:(BOOL)applied trackId:(long long)trackId {
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerArtworkDidChangeNotification
														object:self
													  userInfo:@{@"applied": @(applied),
																 @"trackId": @(trackId)}];
}

#pragma mark - KVO / notifications

- (void)observeValueForKeyPath:(NSString *)keyPath
					  ofObject:(id)object
						change:(NSDictionary *)change
					   context:(void *)context {
	(void)change;
	if (context == kKMPreloadStatusContext || context == kKMPreloadKeepUpContext) {
		if (object != self.preloadItem) {
			return;
		}
		if (context == kKMPreloadStatusContext) {
			AVPlayerItemStatus st = [self.preloadItem status];
			if (st == AVPlayerItemStatusReadyToPlay) {
				NSTimeInterval dur = CMTimeGetSeconds([self.preloadItem duration]);
				[[KMDiagnostics shared] log:@"preload: ReadyToPlay %@ dur=%.2f likely=%d",
					self.preloadTrackKey ?: @"-", isnan(dur) ? 0.0 : dur,
					[self.preloadItem isPlaybackLikelyToKeepUp] ? 1 : 0];
			} else if (st == AVPlayerItemStatusFailed) {
				[[KMDiagnostics shared] log:@"preload: Failed %@ (%@)",
					self.preloadTrackKey ?: @"-", [[self.preloadItem error] localizedDescription]];
				if (self.preloadTrackKey != nil && ![self.preloadTrackKey hasPrefix:@"local:"]) {
					long long tid = [self.preloadTrackKey longLongValue];
					if (tid > 0) {
						[[KMAPIClient sharedClient] invalidateAudioCacheForTrackId:tid];
					}
				}
				[self clearPreloadedItem];
			}
		} else {
			[[KMDiagnostics shared] log:@"preload: likelyToKeepUp=%d (%@)",
				[self.preloadItem isPlaybackLikelyToKeepUp] ? 1 : 0, self.preloadTrackKey ?: @"-"];
		}
		return;
	}
	if (object != self.avItem) {
		[[KMDiagnostics shared] log:@"kvo: ignored %@ from a replaced item", keyPath];
		return;
	}
	if ([keyPath isEqualToString:@"status"]) {
		AVPlayerItemStatus status = [self.avItem status];
		if (status == AVPlayerItemStatusReadyToPlay) {
			NSTimeInterval dur = CMTimeGetSeconds([self.avItem duration]);
			if (isnan(dur) || dur <= 0.0) {
				dur = 0.0;
			}
			self.isLoading = NO;
			self.consecutiveFailures = 0;
			if (dur > 0.0) {
				self.cachedDuration = dur;
			}
			self.cachedIsPlaying = (self.avPlayer.rate > 0.0f);
			[[KMDiagnostics shared] log:@"status: ReadyToPlay duration=%.2f playing=%d",
				dur, self.cachedIsPlaying ? 1 : 0];
			[self updateNowPlayingInfoIncludingArtwork:YES];
			[self prefetchUpcomingTracks];
			if (self.isFMMode && (self.currentIndex + 1 >= (NSInteger)[self.queue count])) {
				[self refillPersonalFMIfNeededAndAdvance:NO];
			}
			[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerItemDidBecomeReadyNotification
																object:self];
			[self postStateChange];
		} else if (status == AVPlayerItemStatusFailed) {
			self.isLoading = NO;
			self.cachedIsPlaying = NO;
			[[KMDiagnostics shared] log:@"status: Failed %@", [[self.avItem error] localizedDescription]];
			[self handleTrackFailure];
		}
	} else if ([keyPath isEqualToString:@"playbackLikelyToKeepUp"]) {
		[[KMDiagnostics shared] log:@"likelyToKeepUp=%d", [self.avItem isPlaybackLikelyToKeepUp] ? 1 : 0];
	}
}

- (void)itemDidPlayToEnd:(NSNotification *)notification {
	if ([notification object] != self.avItem) {
		return;
	}
	[[KMDiagnostics shared] log:@"track ended: %@", [[self currentTrack] trackIdString]];
	if (self.sleepTimerMode == KMSleepTimerAfterCurrentTrack) {
		[self cancelSleepTimer];
		[self pause];
		[KMToast showMessage:@"本曲播完已自动暂停"];
		[[KMDiagnostics shared] log:@"sleep: stopped after current track"];
		return;
	}
	if (self.playbackMode == KMPlaybackModeRepeatOne && !self.isFMMode) {
		[self seekToSeconds:0.0];
		[self play];
		return;
	}
	NSInteger next = [self nextIndex];
	if (next != NSNotFound) {
		[self startTrackAtIndex:next preservingRetries:NO debounced:NO];
		if (self.isFMMode && (next + 1 >= (NSInteger)[self.queue count])) {
			[self refillPersonalFMIfNeededAndAdvance:NO];
		}
		return;
	}
	[self playNext];
}

#pragma mark - Remote control

- (void)handleRemoteControlEvent:(UIEvent *)event {
	if (event.type != UIEventTypeRemoteControl) {
		return;
	}
	NSString *name = @"unknown";
	switch (event.subtype) {
		case UIEventSubtypeRemoteControlPlay: name = @"Play"; [self play]; break;
		case UIEventSubtypeRemoteControlPause: name = @"Pause"; [self pause]; break;
		case UIEventSubtypeRemoteControlTogglePlayPause: name = @"TogglePlayPause"; [self togglePlayPause]; break;
		case UIEventSubtypeRemoteControlStop: name = @"Stop"; [self pause]; break;
		case UIEventSubtypeRemoteControlNextTrack: name = @"NextTrack"; [self playNext]; break;
		case UIEventSubtypeRemoteControlPreviousTrack: name = @"PreviousTrack"; [self playPrevious]; break;
		default: break;
	}
	[[KMDiagnostics shared] log:@"remote: subtype=%ld (%@) playing=%d",
		(long)event.subtype, name, [self isPlaying] ? 1 : 0];
	[self updateNowPlayingInfoIncludingArtwork:NO];
	[self postStateChange];
}

#pragma mark - Helpers

- (void)postStateChange {
	[[NSNotificationCenter defaultCenter] postNotificationName:kKMPlayerStateDidChangeNotification
														object:self];
}

@end
