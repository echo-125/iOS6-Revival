#import <UIKit/UIKit.h>

// 城市列表 + 搜索。用 UITableViewStyleGrouped 拿到 iOS 6 那种灰底分组观感。
@interface CityListController : UITableViewController <UISearchBarDelegate>

@property (nonatomic, copy) void (^onClose)(void);

@end
