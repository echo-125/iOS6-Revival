#import <UIKit/UIKit.h>
#import "WeatherModels.h"

// 模块详情页。从主界面点某个模块进来，放大展示该模块的完整信息。
// 支持：
//   - 逐时条 / 24 小时曲线 -> 大图表 + 逐小时明细列表
//   - 日出日落 -> 大弧线 + 每日日出日落表
//   - 详细指标 -> 分组大卡片
@interface ModuleDetailViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>

- (id)initWithModule:(NSString *)identifier report:(WeatherReport *)report;

@end
