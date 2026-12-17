#import <UIKit/UIKit.h>

@interface PPRootTabBarController : UITabBarController <UITabBarControllerDelegate, UINavigationControllerDelegate>
- (BOOL)handleDeepLinkURL:(NSURL *)url;
@end
