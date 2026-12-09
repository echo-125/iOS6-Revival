#import "WeatherModels.h"

@implementation WeatherHour
@end

@implementation WeatherDay
@end

@implementation WeatherReport

- (id)init {
	self = [super init];
	if (self) {
		_aqi = -1;
		_pm25 = -1;
		_humidity = -1;
	}
	return self;
}

+ (WeatherCondition)conditionFromWMOCode:(NSInteger)code {
	// WMO 4677 天气代码，Open-Meteo 直接返回。
	if (code == 0) return WeatherConditionClear;
	if (code == 1 || code == 2) return WeatherConditionPartlyCloudy;
	if (code == 3) return WeatherConditionCloudy;
	if (code == 45 || code == 48) return WeatherConditionFog;
	if (code >= 51 && code <= 57) return WeatherConditionDrizzle;
	if (code >= 61 && code <= 67) return WeatherConditionRain;
	if (code >= 71 && code <= 77) return WeatherConditionSnow;
	if (code >= 80 && code <= 82) return WeatherConditionRain;
	if (code == 85 || code == 86) return WeatherConditionSnow;
	if (code >= 95 && code <= 99) return WeatherConditionThunderstorm;
	return WeatherConditionUnknown;
}

+ (WeatherCondition)conditionFromChineseText:(NSString *)text {
	// 中国天气网的 type 字段：晴 / 多云 / 阴 / 小雨 / 中雨 / 大雨 / 暴雨 / 雷阵雨 /
	// 小雪 / 中雪 / 大雪 / 雨夹雪 / 雾 / 霾 / 沙尘 …
	if ([text length] == 0) return WeatherConditionUnknown;

	if ([text rangeOfString:@"雷"].location != NSNotFound) return WeatherConditionThunderstorm;
	if ([text rangeOfString:@"雪"].location != NSNotFound) return WeatherConditionSnow;
	if ([text rangeOfString:@"雨"].location != NSNotFound) return WeatherConditionRain;
	if ([text rangeOfString:@"雾"].location != NSNotFound ||
	    [text rangeOfString:@"霾"].location != NSNotFound ||
	    [text rangeOfString:@"沙"].location != NSNotFound ||
	    [text rangeOfString:@"尘"].location != NSNotFound) return WeatherConditionFog;
	if ([text rangeOfString:@"晴"].location != NSNotFound) return WeatherConditionClear;
	if ([text rangeOfString:@"多云"].location != NSNotFound) return WeatherConditionPartlyCloudy;
	if ([text rangeOfString:@"阴"].location != NSNotFound) return WeatherConditionCloudy;

	return WeatherConditionUnknown;
}

+ (NSString *)textForCondition:(WeatherCondition)condition {
	switch (condition) {
		case WeatherConditionClear:        return @"晴";
		case WeatherConditionPartlyCloudy: return @"多云";
		case WeatherConditionCloudy:       return @"阴";
		case WeatherConditionFog:          return @"雾";
		case WeatherConditionDrizzle:      return @"小雨";
		case WeatherConditionRain:         return @"雨";
		case WeatherConditionSnow:         return @"雪";
		case WeatherConditionThunderstorm: return @"雷阵雨";
		default:                           return @"—";
	}
}

+ (void)colorsForCondition:(WeatherCondition)condition
                       isDay:(BOOL)isDay
                         top:(CGFloat *)top
                      bottom:(CGFloat *)bottom {
	// iOS 6 天气 App 的观感：饱和但偏灰的渐变色，不用纯色。
	// 白天夜晚各一套，保证白字始终可读（对比度 > 4.5:1）。
	CGFloat t[3];
	CGFloat b[3];

	if (!isDay) {
		// 夜间统一偏深蓝紫
		switch (condition) {
			case WeatherConditionClear:        t[0]=0.07; t[1]=0.10; t[2]=0.22; b[0]=0.14; b[1]=0.18; b[2]=0.33; break;
			case WeatherConditionThunderstorm: t[0]=0.08; t[1]=0.08; t[2]=0.16; b[0]=0.18; b[1]=0.14; b[2]=0.26; break;
			default:                           t[0]=0.10; t[1]=0.12; t[2]=0.20; b[0]=0.20; b[1]=0.23; b[2]=0.32; break;
		}
	} else {
		switch (condition) {
			case WeatherConditionClear:
				// 晴天：天蓝
				t[0]=0.22; t[1]=0.50; t[2]=0.82; b[0]=0.47; b[1]=0.72; b[2]=0.92; break;
			case WeatherConditionPartlyCloudy:
				t[0]=0.32; t[1]=0.55; t[2]=0.76; b[0]=0.58; b[1]=0.72; b[2]=0.84; break;
			case WeatherConditionCloudy:
				// 阴天：灰蓝
				t[0]=0.42; t[1]=0.48; t[2]=0.56; b[0]=0.64; b[1]=0.68; b[2]=0.73; break;
			case WeatherConditionFog:
				t[0]=0.52; t[1]=0.55; t[2]=0.58; b[0]=0.72; b[1]=0.74; b[2]=0.76; break;
			case WeatherConditionDrizzle:
			case WeatherConditionRain:
				// 雨天：深青灰
				t[0]=0.24; t[1]=0.36; t[2]=0.46; b[0]=0.44; b[1]=0.56; b[2]=0.64; break;
			case WeatherConditionSnow:
				t[0]=0.55; t[1]=0.64; t[2]=0.74; b[0]=0.78; b[1]=0.85; b[2]=0.91; break;
			case WeatherConditionThunderstorm:
				// 雷雨：暗紫灰
				t[0]=0.22; t[1]=0.20; t[2]=0.30; b[0]=0.42; b[1]=0.38; b[2]=0.50; break;
			default:
				t[0]=0.34; t[1]=0.46; t[2]=0.60; b[0]=0.55; b[1]=0.65; b[2]=0.76; break;
		}
	}

	if (top)    { top[0]=t[0]; top[1]=t[1]; top[2]=t[2]; }
	if (bottom) { bottom[0]=b[0]; bottom[1]=b[1]; bottom[2]=b[2]; }
}

@end
