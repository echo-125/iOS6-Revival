#import "PPPlayerController.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>
#include <math.h>

static void *PPPlayerItemStatusContext = &PPPlayerItemStatusContext;
static void *PPPlayerItemLoadedRangesContext = &PPPlayerItemLoadedRangesContext;

@interface PPPlayerController () {
    AVPlayer *_player;
    AVPlayerLayer *_playerLayer;
    AVPlayerItem *_item;
    id _timeObserver;
    BOOL _ready;
    BOOL _playing;
    BOOL _wantsPlayback;
    BOOL _autoplay;
    BOOL _seeking;
    NSUInteger _seekGeneration;
    NSTimer *_playbackWatchdog;
    BOOL _startupRecorded;
    NSTimeInterval _startupStart;
    NSTimeInterval _lastStartupMilliseconds;
    NSTimeInterval _seekStart;
    NSTimeInterval _lastSeekMilliseconds;
    NSTimeInterval _loadedFraction;
    float _playbackRate;
    NSString *_mediaTag;
    void (^_completionHandler)(void);
}
@end

@implementation PPPlayerController

+ (instancetype)sharedController {
    static PPPlayerController *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPPlayerController alloc] init];
    }
    return shared;
}

- (id)init {
    self = [super init];
    if (self) {
        _player = [[AVPlayer alloc] init];
        _playerLayer = [AVPlayerLayer playerLayerWithPlayer:_player];
        _playerLayer.videoGravity = AVLayerVideoGravityResizeAspect;
        _lastStartupMilliseconds = 0.0;
        _lastSeekMilliseconds = 0.0;
        _loadedFraction = 0.0;
        _playbackRate = 1.0f;
        _seeking = NO;
        _seekGeneration = 0;
        _wantsPlayback = NO;
        _playbackWatchdog = nil;
        _mediaTag = nil;
        _completionHandler = nil;
        [self configureAudioSession];
        // v1.2.0 (audit P1-9): entering background pauses playback and clears
        // the playback intent so the 2 Hz watchdog cannot resume audio in background.
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(applicationDidEnterBackground:)
                                                     name:UIApplicationDidEnterBackgroundNotification
                                                   object:nil];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(applicationWillEnterForeground:)
                                                     name:UIApplicationWillEnterForegroundNotification
                                                   object:nil];
        __weak PPPlayerController *weakSelf = self;
        _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMake(1, 2)
                                                           queue:dispatch_get_main_queue()
                                                      usingBlock:^(CMTime time) {
            (void)time;
            [weakSelf reportPeriodicTime];
        }];
    }
    return self;
}

- (void)dealloc {
    if (_playbackWatchdog != nil) {
        [_playbackWatchdog invalidate];
        _playbackWatchdog = nil;
    }
    if (_timeObserver != nil) {
        [_player removeTimeObserver:_timeObserver];
        _timeObserver = nil;
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)configureAudioSession {
    NSError *error = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    [session setCategory:AVAudioSessionCategoryPlayback error:&error];
    if (error == nil) {
        [session setActive:YES error:&error];
    }
}

- (AVPlayer *)player { return _player; }
- (AVPlayerLayer *)playerLayer { return _playerLayer; }
- (BOOL)ready { return _ready; }
- (BOOL)playing { return _playing; }
- (BOOL)seeking { return _seeking; }
- (NSTimeInterval)duration {
    if (_item == nil) return 0.0;
    NSTimeInterval value = CMTimeGetSeconds(_item.duration);
    return (isfinite(value) && value > 0.0) ? value : 0.0;
}
- (NSTimeInterval)currentTime {
    NSTimeInterval value = CMTimeGetSeconds(_player.currentTime);
    return isfinite(value) && value >= 0.0 ? value : 0.0;
}
- (NSTimeInterval)loadedFraction { return _loadedFraction; }
- (NSTimeInterval)lastStartupMilliseconds { return _lastStartupMilliseconds; }
- (NSTimeInterval)lastSeekMilliseconds { return _lastSeekMilliseconds; }

- (void)attachToView:(UIView *)view {
    if (_playerLayer.superlayer != nil) {
        [_playerLayer removeFromSuperlayer];
    }
    _playerLayer.frame = view.bounds;
    [view.layer addSublayer:_playerLayer];
}

- (void)layoutPlayerLayerInView:(UIView *)view {
    _playerLayer.frame = view.bounds;
}

- (void)detachPlayerLayer {
    [_playerLayer removeFromSuperlayer];
}

- (void)prepareWithURL:(NSURL *)url autoplay:(BOOL)autoplay {
    [self prepareWithURL:url autoplay:autoplay mediaTag:nil];
}

- (void)prepareWithURL:(NSURL *)url autoplay:(BOOL)autoplay mediaTag:(NSString *)mediaTag {
    [self removeItemObservers];
    _ready = NO;
    _playing = NO;
    _seeking = NO;
    _seekGeneration += 1;
    _playbackRate = 1.0f;
    _wantsPlayback = autoplay;
    _mediaTag = [mediaTag copy];
    _autoplay = autoplay;
    _startupRecorded = NO;
    _startupStart = CFAbsoluteTimeGetCurrent();
    _lastStartupMilliseconds = 0.0;
    _lastSeekMilliseconds = 0.0;
    _loadedFraction = 0.0;
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
    _item = item;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:PPPlayerItemStatusContext];
    [item addObserver:self forKeyPath:@"loadedTimeRanges" options:NSKeyValueObservingOptionNew context:PPPlayerItemLoadedRangesContext];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playerItemFailedToPlayToEnd:)
                                                 name:AVPlayerItemFailedToPlayToEndTimeNotification
                                               object:item];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(playerItemDidPlayToEnd:)
                                                 name:AVPlayerItemDidPlayToEndTimeNotification
                                               object:item];
    [_player replaceCurrentItemWithPlayerItem:item];
    if (autoplay) {
        [self play];
    }
}

- (void)removeItemObservers {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:AVPlayerItemFailedToPlayToEndTimeNotification
                                                  object:_item];
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:AVPlayerItemDidPlayToEndTimeNotification
                                                  object:_item];
    if (_item != nil) {
        @try {
            [_item removeObserver:self forKeyPath:@"status" context:PPPlayerItemStatusContext];
            [_item removeObserver:self forKeyPath:@"loadedTimeRanges" context:PPPlayerItemLoadedRangesContext];
        } @catch (NSException *exception) {
            (void)exception;
        }
    }
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context == PPPlayerItemStatusContext && object == _item) {
        AVPlayerItemStatus status = _item.status;
        if (status == AVPlayerItemStatusReadyToPlay) {
            if (!_startupRecorded) {
                _startupRecorded = YES;
                _ready = YES;
                _lastStartupMilliseconds = (CFAbsoluteTimeGetCurrent() - _startupStart) * 1000.0;
                PPPlayerReadyBlock handler = self.readyHandler;
                NSTimeInterval startup = _lastStartupMilliseconds;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (handler) handler(startup);
                });
                if (_autoplay) [self play];
            }
        } else if (status == AVPlayerItemStatusFailed) {
            _wantsPlayback = NO;
            _playing = NO;
            _ready = NO;
            _seeking = NO;
            [self stopPlaybackWatchdog];
            NSError *error = _item.error ?: [NSError errorWithDomain:@"com.piliplus.ios6.player"
                                                                code:1
                                                            userInfo:@{NSLocalizedDescriptionKey: @"AVPlayerItem failed"}];
            [self deliverError:error];
        }
    } else if (context == PPPlayerItemLoadedRangesContext && object == _item) {
        [self refreshLoadedFraction];
    } else {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
    }
}

- (void)refreshLoadedFraction {
    NSArray *ranges = _item.loadedTimeRanges;
    if ([ranges count] == 0) {
        _loadedFraction = 0.0;
        return;
    }
    CMTimeRange range = [[ranges lastObject] CMTimeRangeValue];
    NSTimeInterval end = CMTimeGetSeconds(CMTimeRangeGetEnd(range));
    NSTimeInterval total = [self duration];
    if (isfinite(end) && total > 0.0) {
        _loadedFraction = MAX(0.0, MIN(1.0, end / total));
    }
}

- (void)reportPeriodicTime {
    [self refreshLoadedFraction];
    _playing = (_player.rate > 0.01f);
    PPPlayerTimeBlock handler = self.timeHandler;
    NSTimeInterval current = [self currentTime];
    NSTimeInterval total = [self duration];
    NSTimeInterval loaded = _loadedFraction;
    if (handler) handler(current, total, loaded);
}

- (void)deliverError:(NSError *)error {
    PPPlayerErrorBlock handler = self.errorHandler;
    BOOL needsReset = (error != nil && error.code == -11819);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (needsReset) [self resetPlayerInstance];
        if (handler) handler(error);
    });
}

- (void)playerItemFailedToPlayToEnd:(NSNotification *)notification {
    _wantsPlayback = NO;
    _playing = NO;
    _seeking = NO;
    [self stopPlaybackWatchdog];
    NSError *error = [[notification userInfo] objectForKey:AVPlayerItemFailedToPlayToEndTimeErrorKey];
    if (error == nil) {
        error = [NSError errorWithDomain:@"com.piliplus.ios6.player"
                                    code:2
                                userInfo:@{NSLocalizedDescriptionKey: @"playback stopped unexpectedly"}];
    }
    [self deliverError:error];
}

#ifdef ENABLE_AUTOTEST
- (void)simulateFailureForTesting {
    _wantsPlayback = NO;
    _playing = NO;
    _ready = NO;
    _seeking = NO;
    [self stopPlaybackWatchdog];
    NSError *error = [NSError errorWithDomain:@"com.piliplus.ios6.player"
                                         code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"autotest injected failure"}];
    [self deliverError:error];
}
#endif

- (void)playerItemDidPlayToEnd:(NSNotification *)notification {
    (void)notification;
    _wantsPlayback = NO;
    _playing = NO;
    [self stopPlaybackWatchdog];
    PPPlayerCompletionBlock handler = _completionHandler;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (handler) handler();
    });
}

- (void)play {
    if (_item == nil) return;
    _wantsPlayback = YES;
    _playbackRate = 1.0f;
    [_player play];
    _player.rate = 1.0f;
    _playing = YES;
    [self ensurePlaybackWatchdog];
}

- (void)pause {
    _wantsPlayback = NO;
    [self stopPlaybackWatchdog];
    [_player pause];
    _player.rate = 0.0f;
    _playing = NO;
}

- (void)togglePlayPause {
    if (_playing) [self pause]; else [self play];
}

- (void)setPlaybackRateValue:(float)rate {
    (void)rate;
    // v1.2.0: variable-speed playback was removed; the player is always 1.0x.
    _playbackRate = 1.0f;
    if (_wantsPlayback && !_seeking) _player.rate = 1.0f;
}

- (void)applicationDidEnterBackground:(NSNotification *)notification {
    (void)notification;
    if (_backgroundAudioEnabled && _wantsPlayback && _item != nil) {
        // Detach video layer in background so iOS 6 skips video frame compositing/decode
        // while keeping the audio track playing via UIBackgroundModes = audio.
        _playerLayer.player = nil;
        [self stopPlaybackWatchdog];
        return;
    }
    // v1.2.0 (audit P1-9): pause and drop _wantsPlayback on background so the
    // watchdog cannot re-arm playback while the app is not frontmost.
    _wantsPlayback = NO;
    _seeking = NO;
    _seekGeneration += 1;
    [self stopPlaybackWatchdog];
    [_player pause];
    _playing = NO;
}

- (void)applicationWillEnterForeground:(NSNotification *)notification {
    (void)notification;
    if (_playerLayer.player != _player) {
        _playerLayer.player = _player;
    }
    _playing = (_player.rate > 0.01f);
    if (_wantsPlayback && _item != nil) {
        [self ensurePlaybackWatchdog];
    }
}

- (void)updateNowPlayingInfoWithTitle:(NSString *)title
                               artist:(NSString *)artist
                             duration:(NSTimeInterval)duration
                              elapsed:(NSTimeInterval)elapsed
                                 rate:(float)rate {
    if (!NSClassFromString(@"MPNowPlayingInfoCenter")) return;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    if ([title length] > 0) [info setObject:title forKey:MPMediaItemPropertyTitle];
    if ([artist length] > 0) [info setObject:artist forKey:MPMediaItemPropertyArtist];
    if (duration > 0.0 && isfinite(duration)) [info setObject:@(duration) forKey:MPMediaItemPropertyPlaybackDuration];
    if (elapsed >= 0.0 && isfinite(elapsed)) [info setObject:@(elapsed) forKey:MPNowPlayingInfoPropertyElapsedPlaybackTime];
    [info setObject:@(rate > 0.01f ? 1.0f : 0.0f) forKey:MPNowPlayingInfoPropertyPlaybackRate];
    [[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:info];
}

- (void)clearNowPlayingInfo {
    if (!NSClassFromString(@"MPNowPlayingInfoCenter")) return;
    [[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:nil];
}

- (void)handleRemoteControlEvent:(UIEvent *)event {
    if (event == nil || event.type != UIEventTypeRemoteControl) return;
    switch (event.subtype) {
        case UIEventSubtypeRemoteControlPlay:
            [self play];
            break;
        case UIEventSubtypeRemoteControlPause:
            [self pause];
            break;
        case UIEventSubtypeRemoteControlTogglePlayPause:
            [self togglePlayPause];
            break;
        default:
            break;
    }
}

- (void)ensurePlaybackWatchdog {
    if (![NSThread isMainThread]) {
        __weak PPPlayerController *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf ensurePlaybackWatchdog]; });
        return;
    }
    if (_playbackWatchdog == nil) {
        _playbackWatchdog = [NSTimer timerWithTimeInterval:0.5
                                                   target:self
                                                 selector:@selector(playbackWatchdogFired:)
                                                 userInfo:nil
                                                  repeats:YES];
        // v1.4.1 (review P2-08): also fire while a scroll view tracks touches.
        [[NSRunLoop mainRunLoop] addTimer:_playbackWatchdog forMode:NSRunLoopCommonModes];
    }
}

- (void)stopPlaybackWatchdog {
    if (![NSThread isMainThread]) {
        __weak PPPlayerController *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf stopPlaybackWatchdog]; });
        return;
    }
    if (_playbackWatchdog != nil) {
        [_playbackWatchdog invalidate];
        _playbackWatchdog = nil;
    }
}

// A stalled AVPlayer can drop rate to 0 without ever producing another time
// callback. The run-loop watchdog keeps the user's playback intent alive and
// re-arms play/rate while the current item is still ReadyToPlay.
- (void)playbackWatchdogFired:(NSTimer *)timer {
    (void)timer;
    if (!_wantsPlayback || _item == nil) return;
    // v1.2.0 (audit P1-9): never re-arm play while a seek is in flight.
    if (_seeking) return;
    BOOL wasPlaying = _playing;
    NSTimeInterval current = [self currentTime];
    NSTimeInterval total = [self duration];
    if (_item.status == AVPlayerItemStatusReadyToPlay) {
        BOOL atEnd = (total > 0.0 && isfinite(current) && current >= total - 0.2);
        if (!atEnd && _player.rate < 0.01f) {
            _playbackRate = 1.0f;
            [_player play];
            _player.rate = 1.0f;
        }
    }
    _playing = (_player.rate > 0.01f);
    if (wasPlaying != _playing) {
        PPPlayerTimeBlock handler = self.timeHandler;
        if (handler) handler(current, total, _loadedFraction);
    }
}

- (void)seekToTime:(NSTimeInterval)time completion:(PPPlayerSeekBlock)completion {
    if (_item == nil) return;
    NSTimeInterval total = [self duration];
    NSTimeInterval target = MAX(0.0, time);
    if (total > 0.0) target = MIN(target, total - 0.05);
    _seekStart = CFAbsoluteTimeGetCurrent();
    _lastSeekMilliseconds = 0.0;
    // v1.2.0 (audit P1-9): the watchdog skips re-play while _seeking is YES.
    _seeking = YES;
    _seekGeneration += 1;
    NSUInteger seekGeneration = _seekGeneration;
    __weak PPPlayerController *weakSelf = self;
    [_player seekToTime:CMTimeMakeWithSeconds(target, 1000)
        toleranceBefore:CMTimeMake(1, 1000)
         toleranceAfter:CMTimeMake(1, 1000)
      completionHandler:^(BOOL finished) {
          PPPlayerController *strongSelf = weakSelf;
          if (strongSelf == nil) return;
          NSTimeInterval elapsed = (CFAbsoluteTimeGetCurrent() - strongSelf->_seekStart) * 1000.0;
          strongSelf->_lastSeekMilliseconds = elapsed;
          if (seekGeneration == strongSelf->_seekGeneration) strongSelf->_seeking = NO;
          PPPlayerSeekBlock handler = strongSelf.seekHandler;
          dispatch_async(dispatch_get_main_queue(), ^{
              if (handler) handler(finished, elapsed);
              if (completion) completion(finished, elapsed);
          });
      }];
}

- (void)stop {
    _wantsPlayback = NO;
    _seeking = NO;
    _seekGeneration += 1;
    _playbackRate = 1.0f;
    [self stopPlaybackWatchdog];
    [_player pause];
    _playing = NO;
    [self removeItemObservers];
    [_player replaceCurrentItemWithPlayerItem:nil];
    _item = nil;
    _ready = NO;
    _loadedFraction = 0.0;
    _mediaTag = nil;
}

- (void)resetPlayerInstance {
    _wantsPlayback = NO;
    _seeking = NO;
    _seekGeneration += 1;
    _playbackRate = 1.0f;
    [self stopPlaybackWatchdog];
    [self removeItemObservers];
    if (_timeObserver != nil) {
        @try { [_player removeTimeObserver:_timeObserver]; } @catch (NSException *exception) { (void)exception; }
        _timeObserver = nil;
    }
    [_player pause];
    _item = nil;
    _ready = NO;
    _playing = NO;
    _autoplay = NO;
    _loadedFraction = 0.0;
    _mediaTag = nil;
    _startupRecorded = NO;
    AVPlayer *freshPlayer = [[AVPlayer alloc] init];
    _player = freshPlayer;
    _playerLayer.player = freshPlayer;
    __weak PPPlayerController *weakSelf = self;
    _timeObserver = [freshPlayer addPeriodicTimeObserverForInterval:CMTimeMake(1, 2)
                                                               queue:dispatch_get_main_queue()
                                                          usingBlock:^(CMTime time) {
        (void)time;
        [weakSelf reportPeriodicTime];
    }];
}

@end
