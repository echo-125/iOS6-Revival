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
// Whether the "status" observer is still installed. Removing an observer that
// is no longer registered raises an NSException, and raising/catching one costs
// milliseconds — enough on a 4S to blow the 12 ms main-thread switch budget.
@property (nonatomic, assign) BOOL attached;
- (void)handleStatus:(AVPlayerItemStatus)status;
- (void)detachFromItem;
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
	if (observer != nil && [observer respondsToSelector:@selector(detachFromItem)]) {
		[(LMMediaKVO *)observer detachFromItem];
	}
	if (player == nil) {
		return;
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
	// Swap out the old observer and detach KVO synchronously (cheap); the old
	// player is handed to the teardown queue rather than released here.
	id oldObserver = _currentObserver;
	_currentObserver = nil;
	_endedNotified = NO;
	if (oldObserver != nil) {
		[self teardownObserver:oldObserver item:nil player:nil];
	}

	_generation += 1;
	NSUInteger gen = _generation;

	// One long-lived AVPlayer, item swapped in place. Allocating a fresh
	// AVPlayer per track constructed a whole audio render pipeline (~15-25 ms
	// on a 4S, exactly the outliers the <12 ms gate caught); replacing the item
	// on an existing player is a fraction of that and keeps the audio session
	// and output route warm between tracks.
	AVPlayer *player = _currentPlayer;
	if (player == nil) {
		player = [[AVPlayer alloc] init];
		player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
		_currentPlayer = player;
	}
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	[player replaceCurrentItemWithPlayerItem:item];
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
	kvo.attached = YES;
	_currentObserver = kvo;
	[item addObserver:kvo forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:NULL];
	if (item.status == AVPlayerItemStatusReadyToPlay) {
		[kvo handleStatus:item.status];
	}
	// Timed last: the switch cost the user feels is the whole main-thread
	// critical section (detach, item construction, player swap, KVO attach),
	// not just the constructor calls at the top.
	_lastSwitchMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
	LMLog(@"media: load url=%@ gen=%lu switchMs=%.2f autoPlay=%d",
		[url host], (unsigned long)gen, _lastSwitchMs, autoPlay);
}

- (void)play { if (_currentPlayer) [_currentPlayer play]; }
- (void)pause { if (_currentPlayer) [_currentPlayer pause]; }

- (void)stop {
	// Detach the observer immediately (cheap, main thread) and let the teardown
	// queue drain the player's item. The AVPlayer itself is kept for reuse, so
	// there is no render pipeline to rebuild on the next track.
	AVPlayer *p = _currentPlayer;
	id o = _currentObserver;
	_currentObserver = nil;
	_currentItem = nil;
	_generation += 1;
	if (o != nil || p != nil) {
		[self teardownObserver:o item:nil player:nil];
	}
	if (p != nil) {
		[p pause];
		[p replaceCurrentItemWithPlayerItem:nil];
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
	// The preloaded player becomes the active one; the previous active player is
	// retired off-main after its observer is detached.
	AVPlayer *oldPlayer = _currentPlayer;
	id oldObserver = _currentObserver;
	_currentObserver = nil;
	if (oldObserver != nil) {
		[self teardownObserver:oldObserver item:nil player:nil];
	}
	if (oldPlayer != nil) {
		dispatch_async(_teardownQueue, ^{
			@autoreleasepool {
				[oldPlayer pause];
				[oldPlayer replaceCurrentItemWithPlayerItem:nil];
			}
		});
	}
	_currentPlayer = _preloadPlayer;
	_currentItem = _preloadItem;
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

- (void)detachFromItem {
	if (!self.attached) return;
	self.attached = NO;
	AVPlayerItem *item = self.item;
	if (item == nil) return;
	@try {
		[item removeObserver:self forKeyPath:@"status"];
	} @catch (__unused NSException *e) {
		// Already gone (the item was discarded by AVFoundation): nothing to do.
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
		[self detachFromItem];
		LMLog(@"media: stale ready dropped (gen=%lu)", (unsigned long)self.generation);
		return;
	}
	NSTimeInterval ms = (CFAbsoluteTimeGetCurrent() - self.startedAt) * 1000.0;
	BOOL ok = (status == AVPlayerItemStatusReadyToPlay);
	if (ok && self.autoPlay) {
		[self.player play];
	}
	// Detach this observer (owner keeps it alive until here).
	[self detachFromItem];
	NSError *error = ok ? nil : self.item.error;
	LMLog(@"media: ready ok=%d readyMs=%.1f gen=%lu", ok, ms, (unsigned long)self.generation);
	LMMediaReadyBlock cb = self.completion;
	dispatch_async(dispatch_get_main_queue(), ^{
		if (cb) cb(ok, ms, error);
	});
}

@end
