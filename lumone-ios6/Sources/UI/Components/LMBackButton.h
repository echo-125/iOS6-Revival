#import <UIKit/UIKit.h>

// Installs a dark-bar amber back/close item (iOS 6 bar tint would otherwise
// colour the whole navigation bar, which is not the design).
@interface LMBackButton : NSObject
+ (void)installBackOn:(UIViewController *)controller;
+ (void)installCloseOn:(UIViewController *)controller;
@end