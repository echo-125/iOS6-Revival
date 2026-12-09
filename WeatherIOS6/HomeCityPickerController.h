#import <UIKit/UIKit.h>

// 首页城市选择页。用于「设置 → 首页城市 → 手动指定」。
// 第一行固定是「自动定位」，下面是从离线区划库搜出来的结果。
@interface HomeCityPickerController : UITableViewController <UISearchBarDelegate>

@property (nonatomic, copy) void (^onPicked)(void);

@end
