#import "LMMediaEngine.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

static const NSTimeInterval kLMPreloadValidity = 540.0;

@class LMMediaKVO;

@interface LMMediaKVO : NSObject
@property (nonatomic, weak) LMMediaEngine *engine;
@property (nonatomic, assign) NSUInteger generation;
@property (nonatomic, strong) AVPlayerItem *item;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, assign) NSTimeInterval startedAt;
@property (nonatomic, assign) BOOL autoPlay;
@property (nonatomic, copy) LMMediaReadyBlock completion;
@property (nonatomic, assign) BOOL reported;
- (void)handleStatus:(AVPlayerItemStatus)status;
@end

@interface LMMediaEngine () {
	AVPlayer *_currentPlayer;
	AVPlayerItem *_currentItem;
	id _currentObserver;
	NSUInteger _generation;

	AVPlayer *_preloadPlayer;
	AVPlayerItem *_preloadItem;
	id _preloadObserver;
	NSURL *_preloadURL;
	NSTimeInterval _preloadAt;

	dispatch_queue_t _teardownQueue;
	NSTimeInterval _lastSwitchMs;
	BOOL _endedNotified;
}
@end

@implementation LMMediaEngine

+ (instancetype)shared {
	static LMMediaEngine *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMMediaEngine alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_teardownQueue = dispatch_queue_create("lm.teardown", NULL);
		[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(itemDidPlayToEnd:)
			name:AVPlayerItemDidPlayToEndTimeNotification object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (AVPlayer *)player { return _currentPlayer; }
- (NSUInteger)generation { return _generation; }
- (BOOL)isPlaying { return (_currentPlayer != nil && _currentPlayer.rate > 0.0); }
- (NSTimeInterval)currentTime {
	return (_currentPlayer != nil) ? CMTimeGetSeconds(_currentPlayer.currentTime) : 0.0;
}
- (NSTimeInterval)duration {
	if (_currentItem == nil) return 0.0;
	NSTimeInterval d = CMTimeGetSeconds(_currentItem.duration);
	return (isnan(d) || d < 0) ? 0.0 : d;
}
- (NSTimeInterval)lastMainThreadSwitchMs { return _lastSwitchMs; }

- (void)itemDidPlayToEnd:(NSNotification *)note {
	if (note.object == _currentItem && !_endedNotified) {
		_endedNotified = YES;
		if (self.onEnded) self.onEnded();
	}
}


#pragma mark - teardown

- (void)teardownObserver:(id)observer item:(AVPlayerItem *)item player:(AVPlayer *)player {
	// Detach the KVO synchronously on the calling thread, then hand the
	// (potentially multi-hundred-ms) player teardown to the background queue.
	// Doing removeObserver: off-main is what let a status change land between
	// the check and the removal and trip an over-release crash.
	if (observer != nil && item != nil) {
		@try { [item removeObserver:observer forKeyPath:@"status"]; } @catch (__unused id e) {}
	}
	dispatch_async(_teardownQueue, ^{
		@autoreleasepool {
			[player pause];
			[player replaceCurrentItemWithPlayerItem:nil];
		}
	});
}

#pragma mark - load

- (void)loadURL:(NSURL *)url autoPlay:(BOOL)autoPlay completion:(LMMediaReadyBlock)completion {
	NSTimeInterval t0 = CFAbsoluteTimeGetCurrent();
	if (url == nil) {
		_lastSwitchMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		if (completion) completion(NO, 0.0, nil);
		return;
	}
	// Swap out the old player/observer, tear the old one down off-main.
	AVPlayer *oldPlayer = _currentPlayer;
	AVPlayerItem *oldItem = _currentItem;
	id oldObserver = _currentObserver;
	_currentPlayer = nil;
	_currentItem = nil;
	_currentObserver = nil;
	_endedNotified = NO;
	if (oldPlayer != nil) {
		[self teardownObserver:oldObserver item:oldItem player:oldPlayer];
	}

	_generation += 1;
	NSUInteger gen = _generation;

	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
	player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
	_currentPlayer = player;
	_currentItem = item;

	if (autoPlay) {
		[player play];
	}

	// Observe status via a small KVO helper object.
	LMMediaKVO *kvo = [[LMMediaKVO alloc] init];
	kvo.engine = self;
	kvo.generation = gen;
	kvo.item = item;
	kvo.player = player;
	kvo.startedAt = t0;
	kvo.autoPlay = autoPlay;
	kvo.completion = completion;
	_currentObserver = kvo;
	[item addObserver:kvo forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
	if (item.status == AVPlayerItemStatusReadyToPlay) {
		[kvo handleStatus:item.status];
	}
	// Timed last: the switch cost the user feels is the whole main-thread
	// critical section (teardown, item/player construction, KVO attach), not
	// just the constructor calls at the top.
	_lastSwitchMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
	LMLog(@"media: load url=%@ gen=%lu switchMs=%.2f autoPlay=%d",
		[url host], (unsigned long)gen, _lastSwitchMs, autoPlay);
}

- (void)play { if (_currentPlayer) [_currentPlayer play]; }
- (void)pause { if (_currentPlayer) [_currentPlayer pause]; }

- (void)stop {
	AVPlayer *p = _currentPlayer;
	AVPlayerItem *i = _currentItem;
	id o = _currentObserver;
	_currentPlayer = nil;
	_currentItem = nil;
	_currentObserver = nil;
	_generation += 1;
	if (p != nil) {
		[self teardownObserver:o item:i player:p];
	}
	[self clearPreload];
}

- (void)seekTo:(NSTimeInterval)seconds completion:(void (^)(void))completion {
	if (_currentPlayer == nil) {
		if (completion) completion();
		return;
	}
	CMTime t = CMTimeMakeWithSeconds(seconds, 600);
	[_currentPlayer seekToTime:t completionHandler:^(BOOL finished) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) completion();
		});
	}];
}

#pragma mark - preload

- (void)preloadURL:(NSURL *)url {
	if (url == nil) return;
	AVPlayer *old = _preloadPlayer;
	if (old != nil) {
		[old pause];
		[old replaceCurrentItemWithPlayerItem:nil];
	}
	_preloadItem = [AVPlayerItem playerItemWithURL:url];
	_preloadPlayer = [AVPlayer playerWithPlayerItem:_preloadItem];
	_preloadURL = url;
	_preloadAt = CFAbsoluteTimeGetCurrent();
	LMLog(@"media: preload url=%@", [url host]);
}

- (BOOL)hasValidPreloadForURL:(NSURL *)url {
	if (_preloadPlayer == nil || _preloadURL == nil || url == nil) return NO;
	if (![[_preloadURL absoluteString] isEqualToString:[url absoluteString]]) return NO;
	if (CFAbsoluteTimeGetCurrent() - _preloadAt > kLMPreloadValidity) return NO;
	return YES;
}

- (BOOL)promotePreloadedIfMatchesURL:(NSURL *)url {
	if (![self hasValidPreloadForURL:url]) {
		return NO;
	}
	AVPlayer *oldPlayer = _currentPlayer;
	AVPlayerItem *oldItem = _currentItem;
	id oldObserver = _currentObserver;
	if (oldPlayer != nil) {
		[self teardownObserver:oldObserver item:oldItem player:oldPlayer];
	}
	_currentPlayer = _preloadPlayer;
	_currentItem = _preloadItem;
	_currentObserver = nil;
	_preloadPlayer = nil;
	_preloadItem = nil;
	_preloadURL = nil;
	_generation += 1;
	_endedNotified = NO;
	[_currentPlayer play];
	LMLog(@"media: promoted preloaded player (no re-stream)");
	return YES;
}

- (void)clearPreload {
	AVPlayer *p = _preloadPlayer;
	if (p != nil) {
		[p pause];
		[p replaceCurrentItemWithPlayerItem:nil];
	}
	_preloadPlayer = nil;
	_preloadItem = nil;
	_preloadURL = nil;
}

@end

#pragma mark - KVO helper

@implementation LMMediaKVO

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
						change:(NSDictionary *)change context:(void *)context {
	if ([keyPath isEqualToString:@"status"]) {
		[self handleStatus:((AVPlayerItem *)object).status];
	}
}

- (void)handleStatus:(AVPlayerItemStatus)status {
	if (self.reported) return;
	if (status == AVPlayerItemStatusUnknown) return;
	self.reported = YES;
	// A status change can be delivered after the engine already swapped to a
	// newer item; reporting it would tell the coordinator that a superseded
	// track is ready and start the "ghost playback" the tests observed.
	LMMediaEngine *engine = self.engine;
	if (engine == nil || self.generation != engine.generation) {
		@try { [self.item removeObserver:self forKeyPath:@"status"]; } @catch (__unused id e) {}
		LMLog(@"media: stale ready dropped (gen=%lu)", (unsigned long)self.generation);
		return;
	}
	NSTimeInterval ms = (CFAbsoluteTimeGetCurrent() - self.startedAt) * 1000.0;
	BOOL ok = (status == AVPlayerItemStatusReadyToPlay);
	if (ok && self.autoPlay) {
		[self.player play];
	}
	// Detach this observer (owner keeps it alive until here).
	@try { [self.item removeObserver:self forKeyPath:@"status"]; } @catch (__unused id e) {}
	NSError *error = ok ? nil : self.item.error;
	LMLog(@"media: ready ok=%d readyMs=%.1f gen=%lu", ok, ms, (unsigned long)self.generation);
	LMMediaReadyBlock cb = self.completion;
	dispatch_async(dispatch_get_main_queue(), ^{
		if (cb) cb(ok, ms, error);
	});
}

@end
