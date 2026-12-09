#import <UIKit/UIKit.h>
#import "Settings.h"

// 设置页。用 Grouped 表格（iOS 6 分区风格）。
@interface SettingsViewController : UITableViewController

@property (nonatomic, copy) void (^onClose)(void);

@end
