#import <UIKit/UIKit.h>

// P1-2: pure iOS 6 native quality menu (no UIAlertController).
@interface PPQualityMenuView : UIView
- (instancetype)initWithQualities:(NSArray *)qualities current:(NSInteger)current;
- (void)show;
- (void)showInView:(UIView *)hostView;
@property (nonatomic, copy) void (^onSelect)(NSInteger quality);
@end
