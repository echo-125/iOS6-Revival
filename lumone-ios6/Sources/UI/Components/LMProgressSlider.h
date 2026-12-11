#import <UIKit/UIKit.h>

// 3pt track + 12pt knob, drawn with CoreGraphics (no cornerRadius). While
// dragging, `dragging` is YES so callers pause external time refresh; seek is
// only emitted on touch-up.
@interface LMProgressSlider : UIView
@property (nonatomic, assign) double duration;
@property (nonatomic, assign) double currentTime;
@property (nonatomic, readonly) BOOL dragging;
@property (nonatomic, copy) void (^onSeek)(double seconds);
- (void)setCurrentTime:(double)currentTime animated:(BOOL)animated;
@end
