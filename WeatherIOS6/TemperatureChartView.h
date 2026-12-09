#import <UIKit/UIKit.h>
#import "WeatherModels.h"

// 温度曲线图。两种用途：
//   1. 逐时温度折线（横向 24 小时，带时间轴、降水概率柱）
//   2. 7 日高低温双曲线（同时看趋势与区间）
//
// 为什么自绘而不用第三方：iOS 6 上没有这个库可用的版本；
// 而且这张图是静态的，画一次缓存成位图，滚动时不重绘（A5 设备必须这样）。
@interface TemperatureChartView : UIView

// 逐时图：hours 是 WeatherHour 数组
- (void)setHourlyData:(NSArray *)hours;

// 7 日图：days 是 WeatherDay 数组
- (void)setDailyData:(NSArray *)days;

// 是否显示降水概率柱（只有逐时图有）
@property (nonatomic, assign) BOOL showsPrecipitation;

@end
