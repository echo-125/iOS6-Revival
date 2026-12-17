#import <UIKit/UIKit.h>
typedef NS_ENUM(NSInteger, PPStateFooterState) {
    PPStateFooterIdle = 0,
    PPStateFooterLoading,
    PPStateFooterNoMore,
    PPStateFooterFailed
};
@interface PPStateFooterView : UIView
@property (nonatomic, copy) void (^onRetry)(void);
- (void)setState:(PPStateFooterState)state text:(NSString *)text;
@end
