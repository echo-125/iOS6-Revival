#import <UIKit/UIKit.h>

@class LMTrack;

// 48pt fully-opaque bar above the tab bar: 38x38 pre-baked rounded cover,
// title/artist, amber play/pause and next buttons; a 2pt amber progress hairline
// runs along the top edge (updated at <= 2 Hz). Tapping the blank area opens the
// full player.
@interface LMMiniPlayerBar : UIView
@property (nonatomic, copy) void (^onOpenPlayer)(void);
@property (nonatomic, copy) void (^onPlayPause)(void);
@property (nonatomic, copy) void (^onNext)(void);
- (void)updateWithTrack:(LMTrack *)track isPlaying:(BOOL)isPlaying;
- (void)setProgress:(CGFloat)progress;
- (void)setCurrentTime:(double)currentTime duration:(double)duration;
@end
