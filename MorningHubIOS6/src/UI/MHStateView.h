//
// MHStateView.h —— 统一的空态 / 加载态 / 错误态 / 未配置引导视图（纯 Frame，零离屏渲染）。
//

#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, MHStateViewMode) {
	MHStateViewModeLoading = 0,
	MHStateViewModeEmpty,
	MHStateViewModeError,
	MHStateViewModeUnconfigured
};

@interface MHStateView : UIView

@property (nonatomic, assign, readonly) MHStateViewMode mode;

- (void)configureMode:(MHStateViewMode)mode
                title:(NSString *)title
              message:(NSString *)message
         primaryTitle:(NSString *)primaryTitle
        primaryTarget:(id)primaryTarget
        primaryAction:(SEL)primaryAction
       secondaryTitle:(NSString *)secondaryTitle
      secondaryTarget:(id)secondaryTarget
      secondaryAction:(SEL)secondaryAction;

@end
