#import <UIKit/UIKit.h>
#import "WeatherModels.h"

// 日出日落弧线。iOS 6 原生天气没这个，但它是"今天还剩多少白天"最直观的表达。
// 画布：一个半圆弧，太阳位置按当前时刻在弧上定位。
@interface SunArcView : UIView

@property (nonatomic, strong) NSString *sunrise;   // "07:23"
@property (nonatomic, strong) NSString *sunset;    // "16:49"
@property (nonatomic, assign) NSInteger daylightMinutes;

- (void)updateWithReport:(WeatherReport *)report;

@end
