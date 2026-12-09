#import <UIKit/UIKit.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;

// —— 真机自测（见工作区 AGENT.md §6）——
@property (nonatomic, assign) NSInteger checks;
@property (nonatomic, assign) NSInteger failures;

- (void)log:(NSString *)format, ...;
- (void)check:(NSString *)name condition:(BOOL)ok detail:(NSString *)detail;

@end
