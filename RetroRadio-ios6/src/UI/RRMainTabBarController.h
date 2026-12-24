#import <UIKit/UIKit.h>

@class RRMiniPlayerBar;

@interface RRMainTabBarController : UITabBarController

@property (nonatomic, readonly, strong) RRMiniPlayerBar *miniPlayerBar;
@property (nonatomic, readonly) BOOL isMiniPlayerVisible;

- (void)presentNowPlayingAnimated:(BOOL)animated;
- (void)refreshMiniPlayerVisibility;

@end
