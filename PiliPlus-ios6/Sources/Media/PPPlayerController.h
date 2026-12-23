#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class AVPlayer;
@class AVPlayerLayer;

typedef void (^PPPlayerReadyBlock)(NSTimeInterval startupMilliseconds);
typedef void (^PPPlayerTimeBlock)(NSTimeInterval currentTime, NSTimeInterval duration, NSTimeInterval loadedFraction);
typedef void (^PPPlayerErrorBlock)(NSError *error);
typedef void (^PPPlayerSeekBlock)(BOOL finished, NSTimeInterval seekMilliseconds);
typedef void (^PPPlayerCompletionBlock)(void);

@interface PPPlayerController : NSObject

@property (nonatomic, strong, readonly) AVPlayer *player;
@property (nonatomic, strong, readonly) AVPlayerLayer *playerLayer;
@property (nonatomic, assign, readonly) BOOL ready;
@property (nonatomic, assign, readonly) BOOL playing;
@property (nonatomic, assign, readonly) NSTimeInterval currentTime;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, assign, readonly) NSTimeInterval loadedFraction;
@property (nonatomic, assign, readonly) NSTimeInterval lastStartupMilliseconds;
@property (nonatomic, assign, readonly) NSTimeInterval lastSeekMilliseconds;
@property (nonatomic, assign, readonly) float playbackRate;
// v1.2.0: YES while an AVPlayer seek is in flight (watchdog must not re-play).
@property (nonatomic, assign, readonly) BOOL seeking;
// Background audio listen mode (default NO). Only enabled explicitly for VOD;
// live playback and default backgrounding always pause/stop to preserve gates.
@property (nonatomic, assign) BOOL backgroundAudioEnabled;
@property (nonatomic, copy) NSString *mediaTag;
@property (nonatomic, copy) PPPlayerReadyBlock readyHandler;
@property (nonatomic, copy) PPPlayerTimeBlock timeHandler;
@property (nonatomic, copy) PPPlayerErrorBlock errorHandler;
@property (nonatomic, copy) PPPlayerSeekBlock seekHandler;
@property (nonatomic, copy) PPPlayerCompletionBlock completionHandler;

+ (instancetype)sharedController;
- (void)resetPlayerInstance;
- (void)attachToView:(UIView *)view;
- (void)layoutPlayerLayerInView:(UIView *)view;
- (void)detachPlayerLayer;
- (void)prepareWithURL:(NSURL *)url autoplay:(BOOL)autoplay;
- (void)prepareWithURL:(NSURL *)url autoplay:(BOOL)autoplay mediaTag:(NSString *)mediaTag;
- (void)play;
- (void)pause;
- (void)togglePlayPause;
// v1.2.0: playback speed is fixed at 1.0x; this selector is retained for
// source compatibility and always enforces the normal rate.
- (void)setPlaybackRateValue:(float)rate;
- (void)seekToTime:(NSTimeInterval)time completion:(PPPlayerSeekBlock)completion;
- (void)stop;
- (void)updateNowPlayingInfoWithTitle:(NSString *)title
                               artist:(NSString *)artist
                             duration:(NSTimeInterval)duration
                              elapsed:(NSTimeInterval)elapsed
                                 rate:(float)rate;
- (void)clearNowPlayingInfo;
- (void)handleRemoteControlEvent:(UIEvent *)event;
#ifdef ENABLE_AUTOTEST
// Autotest only: deliver an error through the real failure path so the
// reconnect-after-error flow can be exercised on device.
- (void)simulateFailureForTesting;
#endif

@end
