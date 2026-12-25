#import <UIKit/UIKit.h>

@interface RRMiniPlayerBar : UIView

@property (nonatomic, readonly) BOOL isShowingPauseIcon;
@property (nonatomic, readonly) BOOL isShowingPlayingLED;
@property (nonatomic, readonly) BOOL isShowingLoadingSpinner;
@property (nonatomic, readonly, copy) NSString *loadingStageText;

@property (nonatomic, copy) void (^onTapBar)(void);

- (void)refreshFromEngine;

@end