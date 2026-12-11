#import <UIKit/UIKit.h>

// Dark table base: opaque background, no separators, bottom inset reserved for
// 49pt tab bar + 48pt mini player, plus empty/loading affordances.
@interface LMBaseTableVC : UITableViewController
@property (nonatomic, strong) UILabel *emptyLabel;
- (void)showEmpty:(NSString *)text;
- (void)hideEmpty;
- (void)setFooterLoading:(BOOL)loading;
@end
