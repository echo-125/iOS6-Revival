#import <UIKit/UIKit.h>
@interface PPLoadingOverlayView : UIView
- (void)showWithText:(NSString *)text inView:(UIView *)view;
- (void)setText:(NSString *)text;
- (void)hide;
@end
