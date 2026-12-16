#import <UIKit/UIKit.h>

#ifdef ENABLE_AUTOTEST

@interface PPAutotestRunner : NSObject

+ (instancetype)sharedRunner;
- (void)runIfTriggeredWithWindow:(UIWindow *)window rootViewController:(UIViewController *)rootViewController;
- (void)check:(NSString *)name condition:(BOOL)condition detail:(NSString *)detail;
- (void)sampleMetrics;

@end

#endif
