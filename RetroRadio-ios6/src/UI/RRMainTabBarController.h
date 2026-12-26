#import <UIKit/UIKit.h>

@class RRMiniPlayerBar;
@class RRWaveMapViewController;
@class RRCassetteBlindBoxViewController;

@interface RRMainTabBarController : UITabBarController

@property (nonatomic, readonly, strong) RRMiniPlayerBar *miniPlayerBar;
@property (nonatomic, readonly) BOOL isMiniPlayerVisible;
@property (nonatomic, readonly) BOOL isMiniDockedToBottom;
@property (nonatomic, readonly, strong) RRWaveMapViewController *mapVC;
@property (nonatomic, readonly, strong) RRCassetteBlindBoxViewController *blindBoxVC;

- (void)presentNowPlayingAnimated:(BOOL)animated;
- (void)refreshMiniPlayerVisibility;

@end
