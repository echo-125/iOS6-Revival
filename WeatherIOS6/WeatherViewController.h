#import <UIKit/UIKit.h>
#import "WeatherModels.h"
#import "CityStore.h"

@class WeatherService;

// 主天气页。布局按 320×480 设计，纯 frame + autoresizingMask。
// 结构（自上而下）：
//   [城市名 / 当前温度 / 天气描述 / 上下限]   ← 头部大块
//   [逐时预报横向滚动条]
//   [7 日预报列表]
//   [详情卡片：湿度/风速/气压/日出日落/空气质量]
//
// 每个实例自带一个 WeatherService：不共享，避免多城市并发时回调错页。
@interface WeatherViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) City *city;

// 页面底部被容器遮挡的高度（圆点+列表按钮）。tableView 会预留这段
// contentInset，保证滚到底部时最后一行不被压住。
@property (nonatomic, assign) CGFloat bottomOverlayHeight;

// 是否已有可用数据（容器用来避免重复请求）
- (BOOL)hasReport;

// 当前已加载数据对应的城市名（不是 self.city，而是实际渲染出来的那份数据）。
// 容器必须用这个判断"是否需要重新请求"——用 self.city 会永远相等，
// 因为 rebuildPages 会先同步 vc.city，导致定位城市插入后旧数据不被刷新。
- (NSString *)loadedCityName;

// 由容器在切换城市时调用
- (void)loadForCity:(City *)city;

@end
