#import <UIKit/UIKit.h>

@interface RRMiniPlayerBar : UIView

@property (nonatomic, copy) void (^onTapBar)(void);
- (void)refreshFromEngine;

@end
