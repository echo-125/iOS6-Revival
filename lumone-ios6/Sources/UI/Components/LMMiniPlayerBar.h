#import <UIKit/UIKit.h>

@class LMTrack;

// 48pt fully-opaque bar above the tab bar: 40x40 cover, title/artist, play and
// next buttons; tapping the blank area opens the full player.
@interface LMMiniPlayerBar : UIView
@property (nonatomic, copy) void (^onOpenPlayer)(void);
@property (nonatomic, copy) void (^onPlayPause)(void);
@property (nonatomic, copy) void (^onNext)(void);
- (void)updateWithTrack:(LMTrack *)track isPlaying:(BOOL)isPlaying;
@end
