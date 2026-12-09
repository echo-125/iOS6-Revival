#import <Foundation/Foundation.h>

// 统一天气数据模型。两套后端（Open-Meteo / 中国天气网镜像）都归一化到这里，
// UI 层只认这个模型，不关心数据来自哪个源。

typedef NS_ENUM(NSInteger, WeatherCondition) {
	WeatherConditionClear = 0,        // 晴
	WeatherConditionPartlyCloudy,     // 多云
	WeatherConditionCloudy,           // 阴
	WeatherConditionFog,              // 雾
	WeatherConditionDrizzle,          // 毛毛雨
	WeatherConditionRain,             // 雨
	WeatherConditionSnow,             // 雪
	WeatherConditionThunderstorm,     // 雷阵雨
	WeatherConditionUnknown
};

@interface WeatherHour : NSObject
@property (nonatomic, strong) NSString *timeLabel;   // "14时"
@property (nonatomic, assign) double temperature;    // ℃
@property (nonatomic, assign) double apparentTemp;   // 体感 ℃
@property (nonatomic, assign) WeatherCondition condition;
@property (nonatomic, assign) NSInteger precipChance; // 0-100
@property (nonatomic, assign) double precipAmount;    // mm
@property (nonatomic, assign) BOOL isDay;
@end

@interface WeatherDay : NSObject
@property (nonatomic, strong) NSString *dayLabel;    // "今天" / "周三"
@property (nonatomic, strong) NSString *dateLabel;   // "12/09"
@property (nonatomic, assign) double tempMax;
@property (nonatomic, assign) double tempMin;
@property (nonatomic, assign) WeatherCondition condition;
@property (nonatomic, strong) NSString *conditionText; // 中文描述
@property (nonatomic, assign) NSInteger precipChance;
@property (nonatomic, assign) double precipAmount;     // mm
@property (nonatomic, assign) double uvIndexMax;
@property (nonatomic, assign) double windSpeedMax;
@property (nonatomic, assign) double windGustsMax;
@property (nonatomic, strong) NSString *sunrise;       // "07:23"
@property (nonatomic, strong) NSString *sunset;
@end

@interface WeatherReport : NSObject

@property (nonatomic, strong) NSString *cityName;
@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;

@property (nonatomic, assign) double temperature;
@property (nonatomic, assign) double apparentTemperature;
@property (nonatomic, assign) NSInteger humidity;      // %
@property (nonatomic, assign) double windSpeed;        // km/h
@property (nonatomic, assign) double windGusts;        // km/h 阵风
@property (nonatomic, strong) NSString *windDirection; // "东南风"
@property (nonatomic, assign) double pressure;         // hPa
@property (nonatomic, assign) double visibility;       // km
@property (nonatomic, assign) double dewPoint;         // 露点 ℃
@property (nonatomic, assign) double uvIndex;          // 当前紫外线
@property (nonatomic, assign) double precipitation;    // 当前降水 mm
@property (nonatomic, assign) WeatherCondition condition;
@property (nonatomic, strong) NSString *conditionText;
@property (nonatomic, assign) BOOL isDay;

// 今日日出日落与日照时长
@property (nonatomic, strong) NSString *sunrise;       // "07:23"
@property (nonatomic, strong) NSString *sunset;        // "16:49"
@property (nonatomic, assign) NSInteger daylightMinutes; // 日照分钟数

// 空气质量（可能为 nil，源不提供时）
@property (nonatomic, strong) NSString *airQualityText; // "优"
@property (nonatomic, assign) NSInteger aqi;            // -1 表示无数据
@property (nonatomic, assign) double pm25;

@property (nonatomic, strong) NSString *updateTime;

@property (nonatomic, strong) NSArray *hourly;  // NSArray<WeatherHour *>
@property (nonatomic, strong) NSArray *daily;   // NSArray<WeatherDay *>

@property (nonatomic, strong) NSString *sourceName; // 用于 UI 角落显示数据来源

// 由 WMO weather code 映射（Open-Meteo 用）。
+ (WeatherCondition)conditionFromWMOCode:(NSInteger)code;
// 由中文天气现象映射（中国天气网 mirrors 用）。
+ (WeatherCondition)conditionFromChineseText:(NSString *)text;
// 条件 -> 中文名
+ (NSString *)textForCondition:(WeatherCondition)condition;
// 条件 -> 背景配色（返回 RGB 分量，由 UI 组装 UIColor）
+ (void)colorsForCondition:(WeatherCondition)condition
                       isDay:(BOOL)isDay
                         top:(CGFloat *)top
                      bottom:(CGFloat *)bottom;

@end
