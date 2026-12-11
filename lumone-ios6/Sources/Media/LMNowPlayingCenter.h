#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class LMTrack;

// Writes MPNowPlayingInfoCenter on a serial queue and wires iOS 6 remote-control
// events / audio-session activation / headphone & interruption handling.
@interface LMNowPlayingCenter : NSObject

+ (instancetype)shared;

@property (nonatomic, copy) void (^onPlayPause)(void);
@property (nonatomic, copy) void (^onNext)(void);
@property (nonatomic, copy) void (^onPrev)(void);

- (void)activateAudioSession;
- (void)updateWithTrack:(LMTrack *)track
			currentTime:(NSTimeInterval)currentTime
				   rate:(float)rate
			   coverURL:(NSURL *)coverURL;
- (void)clear;
- (void)startRemoteControl;
- (BOOL)handleRemoteControlEvent:(UIEvent *)event;

@end
