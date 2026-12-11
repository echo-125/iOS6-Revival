#import <UIKit/UIKit.h>

@interface LMSegmented : UIControl
- (instancetype)initWithTitles:(NSArray *)titles;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onSelect)(NSInteger index);
@end
