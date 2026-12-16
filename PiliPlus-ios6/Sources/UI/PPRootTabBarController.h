#import <UIKit/UIKit.h>

@interface PPRootTabBarController : UITabBarController <UITabBarControllerDelegate>
- (BOOL)handleDeepLinkURL:(NSURL *)url;
@end
