#import <UIKit/UIKit.h>

extern NSString *const RRAutotestTriggerPath;

@interface RRAutotestRunner : NSObject
@property (nonatomic, assign) NSInteger checks;
@property (nonatomic, assign) NSInteger failures;
@property (nonatomic, strong) UIWindow *window;

+ (instancetype)sharedRunner;
- (void)scheduleFromTriggerIfPresentWithWindow:(UIWindow *)window delay:(NSTimeInterval)delay;
- (void)check:(NSString *)name condition:(BOOL)cond detail:(NSString *)detail;
@end
