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
// v1.4.0: optional label resolver so live tiers can read 超清/蓝光/原画 instead
// of the VOD "Q<qn>" fallback. When nil the historical 720P/360P/Q<qn> labels
// are used unchanged (VOD behaviour untouched).
@property (nonatomic, copy) NSString *(^qualityTitleBlock)(NSInteger quality);
@end
