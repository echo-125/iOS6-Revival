#import <UIKit/UIKit.h>

// Lightweight, opaque, non-blocking iOS 6 toast banner mounted on keyWindow.
@interface KMToast : NSObject

+ (instancetype)shared;
+ (void)showMessage:(NSString *)message;

- (void)showMessage:(NSString *)message;
- (void)dismiss;

@property (nonatomic, readonly) UIView *toastView;
@property (nonatomic, readonly, copy) NSString *currentMessage;
@property (nonatomic, readonly, getter=isShowing) BOOL showing;

@end
