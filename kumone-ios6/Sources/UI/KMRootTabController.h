#import <UIKit/UIKit.h>

@interface KMRootTabController : UITabBarController

@property (nonatomic, readonly) UIView *miniPlayerBar;

- (void)showNowPlaying;

@end
