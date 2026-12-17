#import <UIKit/UIKit.h>
@interface PPPlayerStatusHUD : UIView
@property (nonatomic, copy) void (^onRetry)(void);
- (void)showText:(NSString *)text;
- (void)showErrorText:(NSString *)text;
- (void)hide;
@end
