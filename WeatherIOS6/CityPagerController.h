#import <UIKit/UIKit.h>

@class RootViewController;

// 多城市容器：横向翻页 + 底部圆点 + 城市列表按钮。
// 每个城市一个 WeatherViewController，按需创建，切走时保留。
// 首页可选显示「当前定位」（需求 1），由 LocationService 双路径获取。
@interface CityPagerController : UIViewController <UIScrollViewDelegate>

@property (nonatomic, weak) RootViewController *root;

- (void)reloadCityAtIndex:(NSInteger)index animated:(BOOL)animated;
- (void)reloadAllCities;

// 重新触发定位（设置里关掉定位城市时也会调用）
- (void)refreshCurrentLocation;

@end
