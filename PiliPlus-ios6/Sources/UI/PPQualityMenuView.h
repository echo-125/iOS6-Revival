#import <UIKit/UIKit.h>

// P1-2: pure iOS 6 native quality menu (no UIAlertController).
// v1.2.1: the tap callback is copied to a strong local BEFORE the menu removes
// itself from its superview. Previously `dismiss` could deallocate the menu
// (it was only retained by the window/overlay) before `self.onSelect(qn)` ran,
// which made tapping 720P/360P do nothing.
@interface PPQualityMenuView : UIView
- (instancetype)initWithQualities:(NSArray *)qualities current:(NSInteger)current;
- (void)show;
- (void)showInView:(UIView *)hostView;
@property (nonatomic, copy) void (^onSelect)(NSInteger quality);
@property (nonatomic, copy) void (^onDismiss)(void);
@end
