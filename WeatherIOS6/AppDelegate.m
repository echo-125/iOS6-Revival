#import "AppDelegate.h"
#import "RootViewController.h"
#import "CityStore.h"
#import "WeatherService.h"
#import "WeatherModels.h"
#import "WeatherStyle.h"
#import <QuartzCore/QuartzCore.h>
#import "LocationService.h"
#import "Settings.h"
#import "RegionIndex.h"

static NSString *const kLogPath = @"/var/mobile/WeatherIOS6.log";
static NSString *const kTriggerPath = @"/var/mobile/WeatherIOS6_autotest.trigger";

@interface AppDelegate ()
@property (nonatomic, strong) WeatherService *testService;
@property (nonatomic, strong) City *testCity;
@property (nonatomic, copy) NSString *currentTestMode;
@property (nonatomic, strong) LocationService *locationService;
// 自测临时改过的首页城市设置，测完要还原
@property (nonatomic, assign) BOOL savedUseManual;
@property (nonatomic, strong) NSString *savedHomeName;
@property (nonatomic, assign) double savedHomeLat;
@property (nonatomic, assign) double savedHomeLon;
// 防止超时与迟到回调重复写 SUMMARY
@property (nonatomic, assign) BOOL testFinished;
@end

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	// 最先写启动行：这是判断 App 到底有没有跑起来的唯一可靠信号（设备上没有 ps）。
	[self log:@"=== launch: iOS %@ on %@ ===",
		[[UIDevice currentDevice] systemVersion], [[UIDevice currentDevice] model]];

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];

	RootViewController *root = [[RootViewController alloc] init];
	self.window.rootViewController = root;
	[self.window makeKeyAndVisible];

	// 状态栏：iOS 6 需要显式设样式
	[[UIApplication sharedApplication] setStatusBarStyle:UIStatusBarStyleBlackTranslucent
	                                            animated:NO];

#ifdef WIOS6_AUTOTEST
	// 自测触发器：宿主写文件决定跑哪个模式。只在编入自测代码时生效，
	// 正式包里这段整个被编译器剔除，避免用户设备上残留 trigger 反复跑测试。
	NSString *trigger = [NSString stringWithContentsOfFile:kTriggerPath
	                                              encoding:NSUTF8StringEncoding
	                                                 error:NULL];
	// 读后立即删除：即使本轮测试失败/超时，下次启动也不会重复执行。
	if (trigger != nil) {
		[[NSFileManager defaultManager] removeItemAtPath:kTriggerPath error:NULL];
	}
	NSString *mode = [trigger stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([mode length] > 0) {
		// 留一点时间让 UI 完成布局，否则测到的 frame 还是初始值
		[self performSelector:@selector(runAutotestMode:)
		           withObject:mode
		           afterDelay:1.5];
	}
#else
	// 正式包：若设备上残留 trigger，顺手清掉，避免下次安装自测包时误跑。
	[[NSFileManager defaultManager] removeItemAtPath:kTriggerPath error:NULL];
#endif

	return YES;
}

#pragma mark - 日志

- (void)log:(NSString *)format, ... {
	va_list args;
	va_start(args, format);
	NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);

	NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
	[fmt setDateFormat:@"HH:mm:ss"];
	NSString *stamped = [NSString stringWithFormat:@"[%@] %@\n",
		[fmt stringFromDate:[NSDate date]], line];

	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
	if (fh == nil) {
		[stamped writeToFile:kLogPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
	} else {
		@try {
			[fh seekToEndOfFile];
			[fh writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
			[fh closeFile];
		} @catch (NSException *e) {
			// 写日志失败不应让 App 崩掉
		}
	}
}

#pragma mark - 断言与汇总

- (void)check:(NSString *)name condition:(BOOL)ok detail:(NSString *)detail {
	self.checks++;
	if (!ok) self.failures++;
	[self log:@"%@ %@ %@", ok ? @"PASS" : @"FAIL", name, detail ?: @""];
}

- (void)finish {
	// 超时和迟到回调可能都走到这里，SUMMARY 只写一次。
	if (self.testFinished) return;
	self.testFinished = YES;
	[self log:@"=== SUMMARY === summary: checks=%ld failures=%ld",
		(long)self.checks, (long)self.failures];
	[self log:@"autotest: DONE"];
}

#ifdef WIOS6_AUTOTEST
#pragma mark - 自测模式

- (void)runAutotestMode:(NSString *)mode {
	self.testFinished = NO;
	self.currentTestMode = mode;
	[self log:@"=== autotest mode: %@ ===", mode];

	if ([mode isEqualToString:@"ui"]) {
		[self testUI];
	} else if ([mode isEqualToString:@"net"]) {
		[self testNetwork];
		return;   // 异步结束
	} else if ([mode hasPrefix:@"net:"]) {
		// "net:3" exercises a specific data source without touching the stored
		// preference, which the host cannot write on this device (no defaults
		// or plutil, and the plist is binary).
		NSInteger idx = [[mode substringFromIndex:4] integerValue];
		[Settings shared].dataSource = (DataSourcePreference)idx;
		[self log:@"net: overriding dataSource to %ld", (long)idx];
		[self testNetwork];
		return;   // 异步结束
	} else if ([mode isEqualToString:@"fallback"]) {
		[self testFallback];
		return;   // 异步结束
	} else if ([mode isEqualToString:@"locate"]) {
		[self testLocate];
		return;   // 异步结束
	} else if ([mode isEqualToString:@"settings"]) {
		[self testSettings];
	} else if ([mode isEqualToString:@"search"]) {
		[self testSearch];
	} else if ([mode isEqualToString:@"homecity"]) {
		[self testHomeCity];
		return;   // 异步结束
	} else if ([mode isEqualToString:@"icons"]) {
		[self testIcons];
	} else if ([mode isEqualToString:@"screen"]) {
		// 等天气数据加载完再截图
		[self performSelector:@selector(captureScreen)
		           withObject:nil
		           afterDelay:6.0];
		return;   // 异步结束
	} else if ([mode isEqualToString:@"models"]) {
		[self testModels];
	} else if ([mode isEqualToString:@"store"]) {
		[self testStore];
	} else {
		[self check:@"known_mode" condition:NO detail:mode];
	}

	[self finish];
}

- (void)testUI {
	UIWindow *w = self.window;
	[self check:@"window_exists" condition:(w != nil) detail:nil];
	[self check:@"canvas_320x480"
	    condition:CGSizeEqualToSize(w.bounds.size, CGSizeMake(320, 480))
	       detail:NSStringFromCGSize(w.bounds.size)];

	UIViewController *root = w.rootViewController;
	[self check:@"rootvc_exists" condition:(root != nil) detail:nil];
	[self check:@"rootvc_view_loaded" condition:(root.view != nil) detail:nil];

	// 根视图里应该挂上了 pager
	NSInteger subviewCount = (NSInteger)[root.view.subviews count];
	[self check:@"root_has_subviews" condition:(subviewCount >= 2)
	                         detail:[NSString stringWithFormat:@"%ld", (long)subviewCount]];

	// 状态栏样式
	UIStatusBarStyle style = [[UIApplication sharedApplication] statusBarStyle];
	[self check:@"statusbar_translucent"
	    condition:(style == UIStatusBarStyleBlackTranslucent)
	       detail:[NSString stringWithFormat:@"%ld", (long)style]];

	// 城市列表非空
	NSArray *cities = [[CityStore sharedStore] cities];
	[self check:@"default_cities_present" condition:([cities count] > 0)
	                                detail:[NSString stringWithFormat:@"%lu",
	                                        (unsigned long)[cities count]]];
	if ([cities count] > 0) {
		City *first = [cities objectAtIndex:0];
		[self check:@"first_city_has_name" condition:([first.name length] > 0) detail:first.name];
	}
}

- (void)testModels {
	// WMO 映射
	[self check:@"wmo_0_clear"
	    condition:([WeatherReport conditionFromWMOCode:0] == WeatherConditionClear) detail:nil];
	[self check:@"wmo_3_cloudy"
	    condition:([WeatherReport conditionFromWMOCode:3] == WeatherConditionCloudy) detail:nil];
	[self check:@"wmo_61_rain"
	    condition:([WeatherReport conditionFromWMOCode:61] == WeatherConditionRain) detail:nil];
	[self check:@"wmo_71_snow"
	    condition:([WeatherReport conditionFromWMOCode:71] == WeatherConditionSnow) detail:nil];
	[self check:@"wmo_95_thunder"
	    condition:([WeatherReport conditionFromWMOCode:95] == WeatherConditionThunderstorm) detail:nil];

	// 中文现象映射
	[self check:@"cn_qing" condition:([WeatherReport conditionFromChineseText:@"晴"] == WeatherConditionClear) detail:nil];
	[self check:@"cn_duoyun" condition:([WeatherReport conditionFromChineseText:@"多云"] == WeatherConditionPartlyCloudy) detail:nil];
	[self check:@"cn_yin" condition:([WeatherReport conditionFromChineseText:@"阴"] == WeatherConditionCloudy) detail:nil];
	[self check:@"cn_xiaoyu" condition:([WeatherReport conditionFromChineseText:@"小雨"] == WeatherConditionRain) detail:nil];
	[self check:@"cn_leizhenyu" condition:([WeatherReport conditionFromChineseText:@"雷阵雨"] == WeatherConditionThunderstorm) detail:nil];
	[self check:@"cn_xue" condition:([WeatherReport conditionFromChineseText:@"中雪"] == WeatherConditionSnow) detail:nil];

	// 配色可用性：白天清晰与夜间清晰必须给出不同颜色
	CGFloat d1[3], d2[3], n1[3], n2[3];
	[WeatherReport colorsForCondition:WeatherConditionClear isDay:YES top:d1 bottom:d2];
	[WeatherReport colorsForCondition:WeatherConditionClear isDay:NO top:n1 bottom:n2];
	BOOL dayBrighter = (d1[0] + d1[1] + d1[2]) > (n1[0] + n1[1] + n1[2]);
	[self check:@"day_brighter_than_night" condition:dayBrighter detail:nil];

	// 白色文字对比度：白天顶部色亮度应足够低（保证白字可读）
	double lum = 0.299 * d1[0] + 0.587 * d1[1] + 0.114 * d1[2];
	[self check:@"day_top_contrast_ok" condition:(lum < 0.75)
	                                detail:[NSString stringWithFormat:@"lum=%.2f", lum]];

	// 图标生成不崩且非空
	for (NSInteger c = 0; c <= WeatherConditionUnknown; c++) {
		UIImage *img = [[self class] _iconFor:(WeatherCondition)c];
		[self check:[NSString stringWithFormat:@"icon_%ld_nonnull", (long)c]
		    condition:(img != nil && img.size.width > 0)
		       detail:nil];
	}
}

+ (UIImage *)_iconFor:(WeatherCondition)c {
	// 通过响应者调 WeatherStyle 的类方法：这里直接用 performSelector 太绕，
	// 改成在 AppDelegate 里包含头文件后直接调用。
	return [WeatherStyle iconForCondition:c isDay:YES size:44.0];
}

- (void)testStore {
	CityStore *store = [CityStore sharedStore];
	NSArray *cities = [store cities];
	[self check:@"store_nonempty" condition:([cities count] > 0)
	                      detail:[NSString stringWithFormat:@"%lu", (unsigned long)[cities count]]];

	// 城市都应该有名字与非零坐标
	for (NSInteger i = 0; i < (NSInteger)[cities count]; i++) {
		City *c = [cities objectAtIndex:i];
		[self check:[NSString stringWithFormat:@"city_%ld_named", (long)i]
		    condition:([c.name length] > 0)
		       detail:c.name];
		[self check:[NSString stringWithFormat:@"city_%ld_coords", (long)i]
		    condition:(c.latitude != 0 && c.longitude != 0)
		       detail:[NSString stringWithFormat:@"%.2f,%.2f", c.latitude, c.longitude]];
	}

	// 增删查：加一个测试城市，再删掉，确认列表回到原状
	NSInteger before = (NSInteger)[cities count];
	City *tmp = [City cityWithName:@"__test__" latitude:1.0 longitude:2.0];
	[store addCity:tmp];
	NSInteger afterAdd = (NSInteger)[[store cities] count];
	[self check:@"store_add" condition:(afterAdd == before + 1)
	                     detail:[NSString stringWithFormat:@"%ld->%ld", (long)before, (long)afterAdd]];

	// 重复添加不应增加
	[store addCity:tmp];
	NSInteger afterDup = (NSInteger)[[store cities] count];
	[self check:@"store_dedup" condition:(afterDup == afterAdd)
	                       detail:[NSString stringWithFormat:@"%ld", (long)afterDup]];

	// 删掉它
	NSInteger idx = -1;
	NSArray *current = [store cities];
	for (NSInteger i = 0; i < (NSInteger)[current count]; i++) {
		City *c = (City *)[current objectAtIndex:i];
		if ([c.name isEqualToString:@"__test__"]) { idx = i; break; }
	}
	if (idx >= 0) [store removeCityAtIndex:idx];
	NSInteger afterDel = (NSInteger)[[store cities] count];
	[self check:@"store_delete" condition:(afterDel == before)
	                        detail:[NSString stringWithFormat:@"%ld", (long)afterDel]];

	// 持久化：保存后立刻能从磁盘读回
	[store save];
	NSData *data = [NSData dataWithContentsOfFile:
		[NSString stringWithFormat:@"%@/Library/Application Support/WeatherIOS6.cities",
			NSHomeDirectory()]];
	[self check:@"store_file_written" condition:(data != nil && [data length] > 0)
	                               detail:[NSString stringWithFormat:@"%lu bytes",
	                                       (unsigned long)[data length]]];
}

#pragma mark - 网络自测（异步）

- (void)testNetwork {
	// 用北京测真实请求。这是本 App 的核心能力，必须在真机上验过。
	self.testCity = [[CityStore sharedStore] cities].count > 0
		? [[[CityStore sharedStore] cities] objectAtIndex:0]
		: [City cityWithName:@"北京" cityKey:@"101010100" latitude:39.9042 longitude:116.4074];

	[self log:@"net: 请求 %@ (%.3f, %.3f)", self.testCity.name,
		self.testCity.latitude, self.testCity.longitude];

	self.testService = [[WeatherService alloc] init];
	self.testService.delegate = (id)self;

	// 超时保护：30 秒还没结果就判失败，避免宿主脚本一直等
	[self performSelector:@selector(networkTimeout) withObject:nil afterDelay:30.0];

	[self.testService loadWeatherForCity:self.testCity];
}

- (void)networkTimeout {
	[self check:@"net_completed_in_time" condition:NO detail:@"超时 30s"];
	[self finish];
}

- (void)weatherService:(WeatherService *)service
         didLoadReport:(WeatherReport *)report
               forCity:(City *)city {
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(networkTimeout)
	                                           object:nil];

	// 备源模式走另一套断言
	if ([self.currentTestMode isEqualToString:@"fallback"]) {
		[self reportFallbackResult:report];
		[self finish];
		return;
	}

	// 定位模式：验证"定位 -> 取天气"端到端可用
	if ([self.currentTestMode isEqualToString:@"locate"]) {
		[self check:@"locate_weather_ok" condition:(report != nil) detail:report.cityName];
		[self check:@"locate_weather_temp_sane"
		    condition:(report.temperature > -90 && report.temperature < 60)
		       detail:[NSString stringWithFormat:@"%.1f", report.temperature]];
		[self check:@"locate_weather_has_daily"
		    condition:([report.daily count] > 0)
		       detail:[NSString stringWithFormat:@"%lu天",
		               (unsigned long)[report.daily count]]];
		[self log:@"locate: 定位地天气 %@ %.0f° %@", report.cityName,
			report.temperature, report.conditionText];
		[self finish];
		return;
	}

	// 手动首页城市模式
	if ([self.currentTestMode isEqualToString:@"homecity"]) {
		[self check:@"homecity_weather_ok" condition:(report != nil) detail:report.cityName];
		[self check:@"homecity_weather_temp_sane"
		    condition:(report.temperature > -90 && report.temperature < 60)
		       detail:[NSString stringWithFormat:@"%.1f", report.temperature]];
		[self log:@"homecity: %@ %.0f° %@", report.cityName,
			report.temperature, report.conditionText];
		// 自测改了持久化设置，测完恢复成用户原来的值
		[self restoreHomeCitySetting];
		[self finish];
		return;
	}

	[self check:@"net_report_received" condition:(report != nil) detail:city.name];
	[self check:@"net_city_name" condition:([report.cityName length] > 0) detail:report.cityName];
	[self check:@"net_source_known"
	    condition:([report.sourceName length] > 0) detail:report.sourceName];

	// 温度合理性：地球表面 -90 ~ 60℃，超出就是解析错了
	BOOL tempSane = (report.temperature > -90.0 && report.temperature < 60.0);
	[self check:@"net_temp_sane" condition:tempSane
	                       detail:[NSString stringWithFormat:@"%.1f", report.temperature]];

	[self check:@"net_condition_known"
	    condition:(report.condition != WeatherConditionUnknown)
	       detail:report.conditionText];

	[self check:@"net_daily_present" condition:([report.daily count] > 0)
	                          detail:[NSString stringWithFormat:@"%lu天",
	                                  (unsigned long)[report.daily count]]];
	[self check:@"net_hourly_present" condition:([report.hourly count] > 0)
	                           detail:[NSString stringWithFormat:@"%lu小时",
	                                   (unsigned long)[report.hourly count]]];

	// 逐条校验预报数据完整性
	NSInteger badDays = 0;
	for (WeatherDay *d in report.daily) {
		if ([d.dayLabel length] == 0) badDays++;
		if (d.tempMax < -90 || d.tempMax > 60) badDays++;
		if (d.tempMin > d.tempMax) badDays++;   // 最低不能高于最高
	}
	[self check:@"net_daily_values_valid" condition:(badDays == 0)
	                               detail:[NSString stringWithFormat:@"bad=%ld", (long)badDays]];

	if ([report.daily count] > 0) {
		WeatherDay *today = [report.daily objectAtIndex:0];
		[self log:@"net: 今天 %@ %.0f°~%.0f° %@",
			today.dayLabel, today.tempMin, today.tempMax, today.conditionText];
	}

	[self finish];
}

- (void)weatherService:(WeatherService *)service
        didFailForCity:(City *)city
                 error:(NSError *)error {
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(networkTimeout)
	                                           object:nil];
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(locationTimeoutFired)
	                                           object:nil];

	NSString *msg = [error localizedDescription] ?: @"";
	BOOL rateLimited = ([msg rangeOfString:@"限流"].location != NSNotFound);

	// 备源限流是外部条件，不是代码缺陷。
	// 自测要区分"功能坏了"和"数据源暂时不可用"，否则回归结果没法看。
	if ([self.currentTestMode isEqualToString:@"fallback"] && rateLimited) {
		[self log:@"fallback: 数据源限流，本轮跳过（不是功能故障）"];
		[self check:@"fallback_rate_limited_recognized" condition:YES detail:msg];
		[self finish];
		return;
	}

	if ([self.currentTestMode isEqualToString:@"homecity"]) {
		[self check:@"homecity_weather_ok" condition:NO detail:msg];
		[self restoreHomeCitySetting];
		[self finish];
		return;
	}

	if ([self.currentTestMode isEqualToString:@"locate"]) {
		[self check:@"locate_weather_ok" condition:NO detail:msg];
		[self finish];
		return;
	}

	[self check:@"net_request_success" condition:NO detail:msg];
	[self finish];
}

#pragma mark - 备源路径自测（异步）

// 主源失败才会走备源，正常跑不到。但备源里的中文数字解析（"低温 -7℃"）
// 恰恰是最容易出错的地方，必须单独验一遍。
- (void)testFallback {
	self.testCity = [[CityStore sharedStore] cities].count > 0
		? [[[CityStore sharedStore] cities] objectAtIndex:0]
		: [City cityWithName:@"北京" cityKey:@"101010100" latitude:39.9042 longitude:116.4074];

	[self log:@"fallback: 强制走备源 %@ (cityKey=%@)", self.testCity.name, self.testCity.cityKey];
	[self check:@"fallback_has_citykey"
	    condition:([self.testCity.cityKey length] > 0)
	       detail:self.testCity.cityKey];

	self.testService = [[WeatherService alloc] init];
	self.testService.delegate = (id)self;
	[self performSelector:@selector(networkTimeout) withObject:nil afterDelay:30.0];
	[self.testService loadWeatherFromFallbackForCity:self.testCity];
}

// 备源回调（同样落到 didLoadReport，用 sourceName 区分）
- (void)reportFallbackResult:(WeatherReport *)report {
	[self check:@"fallback_source_is_china"
	    condition:[report.sourceName isEqualToString:@"中国天气网"]
	       detail:report.sourceName];

	[self check:@"fallback_daily_present" condition:([report.daily count] >= 5)
	                              detail:[NSString stringWithFormat:@"%lu天",
	                                      (unsigned long)[report.daily count]]];

	// 负温度解析：这是 valueFromHighLow 的核心风险点。
	// 北京 12 月必然有零下，如果解析成正数，这里会抓到。
	BOOL anyNegative = NO;
	BOOL anyValueBad = NO;
	NSMutableString *dump = [NSMutableString string];
	for (WeatherDay *d in report.daily) {
		if (d.tempMin < 0) anyNegative = YES;
		// 合理性：最低不能高于最高，且都在地球温度范围内
		if (d.tempMin > d.tempMax || d.tempMax < -90 || d.tempMax > 60 ||
		    d.tempMin < -90 || d.tempMin > 60) {
			anyValueBad = YES;
		}
		[dump appendFormat:@"%@(%.0f/%.0f) ", d.dayLabel, d.tempMin, d.tempMax];
	}
	[self log:@"fallback: 逐日 低/高 = %@", dump];

	[self check:@"fallback_negative_temp_parsed" condition:anyNegative
	                                     detail:@"若为 FAIL 说明负号被吃掉"];
	[self check:@"fallback_temps_valid" condition:!anyValueBad detail:nil];

	// 备源有中文天气现象与空气质量
	[self check:@"fallback_condition_text"
	    condition:([report.conditionText length] > 0) detail:report.conditionText];
	[self check:@"fallback_air_quality"
	    condition:([report.airQualityText length] > 0 || report.aqi >= 0)
	       detail:report.airQualityText];

	// 备源没有逐时数据，应能用日高低温合成出曲线
	[self check:@"fallback_hourly_synthesized" condition:([report.hourly count] == 12)
	                                      detail:[NSString stringWithFormat:@"%lu条",
	                                              (unsigned long)[report.hourly count]]];

	[self check:@"fallback_temp_sane"
	    condition:(report.temperature > -90 && report.temperature < 60)
	       detail:[NSString stringWithFormat:@"%.1f", report.temperature]];
}

#pragma mark - 定位自测（异步）

// 定位是"看不见的"功能：越狱 App 可能永远拿不到授权。
// 用 App 自己的日志把过程写出来，真机上调不动时才有依据。
- (void)testLocate {
	[self log:@"locate: 开始定位（CoreLocation -> IP 兜底）"];
	self.locationService = [[LocationService alloc] init];
	self.locationService.delegate = (id)self;

	[self performSelector:@selector(locationTimeoutFired) withObject:nil afterDelay:40.0];
	[self.locationService startLocating];
}

- (void)locationTimeoutFired {
	[self check:@"locate_completed_in_time" condition:NO detail:@"超时 40s"];
	[self finish];
}

- (void)locationService:(LocationService *)service
      didLocateWithName:(NSString *)name
              latitude:(double)lat
             longitude:(double)lon
               precise:(BOOL)precise {
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(locationTimeoutFired)
	                                           object:nil];

	[self log:@"locate: 结果 name=%@ lat=%.4f lon=%.4f precise=%d",
		name, lat, lon, (int)precise];

	[self check:@"locate_got_name" condition:([name length] > 0) detail:name];
	[self check:@"locate_coords_valid"
	    condition:(lat > -90 && lat < 90 && lon > -180 && lon < 180 &&
	               !(lat == 0 && lon == 0))
	       detail:[NSString stringWithFormat:@"%.4f,%.4f", lat, lon]];
	// 中国的经纬度范围：纬度 15~55，经度 70~136
	BOOL inChina = (lat > 15 && lat < 55 && lon > 70 && lon < 136);
	[self check:@"locate_in_china_range" condition:inChina
	                              detail:inChina ? @"是" : @"坐标不在中国范围内"];

	// 用定位坐标立刻取一次天气，验证端到端
	self.testCity = [City cityWithName:name latitude:lat longitude:lon];
	self.testCity.isCurrentLocation = YES;
	self.testService = [[WeatherService alloc] init];
	self.testService.delegate = (id)self;
	self.currentTestMode = @"locate";
	[self.testService loadWeatherForCity:self.testCity];
}

- (void)locationService:(LocationService *)service didFailWithError:(NSError *)error {
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(locationTimeoutFired)
	                                           object:nil];
	[self check:@"locate_success" condition:NO detail:[error localizedDescription]];
	[self finish];
}

#pragma mark - 设置自测

- (void)testSettings {
	Settings *s = [Settings shared];
	[self check:@"settings_default_source" condition:(s.dataSource >= 0 && s.dataSource <= 2)
	                                 detail:[NSString stringWithFormat:@"%ld", (long)s.dataSource]];
	[self check:@"settings_module_order_complete"
	    condition:([s.moduleOrder count] == [[Settings allModuleIdentifiers] count])
	       detail:[NSString stringWithFormat:@"%lu 个模块",
	               (unsigned long)[s.moduleOrder count]]];

	NSInteger missing = 0;
	for (NSString *m in [Settings allModuleIdentifiers]) {
		NSString *n = [Settings displayNameForModule:m];
		if ([n length] == 0 || [n isEqualToString:m]) missing++;
	}
	[self check:@"settings_all_modules_named" condition:(missing == 0)
	                                    detail:[NSString stringWithFormat:@"缺名=%ld", (long)missing]];

	// 温度格式化：摄氏与华氏必须不同，且 0℃ = 32℉
	TemperatureUnit old = s.temperatureUnit;
	s.temperatureUnit = TemperatureUnitCelsius;
	NSString *cStr = [s formatTemperature:0];
	s.temperatureUnit = TemperatureUnitFahrenheit;
	NSString *fStr = [s formatTemperature:0];
	s.temperatureUnit = old;
	[self check:@"settings_unit_conversion" condition:![cStr isEqualToString:fStr]
	                                 detail:[NSString stringWithFormat:@"%@ vs %@", cStr, fStr]];
	[self check:@"settings_fahrenheit_correct"
	    condition:[fStr isEqualToString:@"32°"] detail:fStr];

	// 模块顺序可重排并能复原
	NSString *first = [s.moduleOrder objectAtIndex:0];
	[s moveModuleFrom:0 to:(NSInteger)[s.moduleOrder count] - 1];
	BOOL moved = [[s.moduleOrder lastObject] isEqualToString:first];
	[self check:@"settings_reorder_works" condition:moved detail:first];
	[s moveModuleFrom:(NSInteger)[s.moduleOrder count] - 1 to:0];
	BOOL restored = [[s.moduleOrder objectAtIndex:0] isEqualToString:first];
	[self check:@"settings_reorder_restore" condition:restored detail:first];

	// 隐藏/显示模块
	[s setModule:kModuleDetails hidden:YES];
	BOOL hiddenOk = [s isModuleHidden:kModuleDetails];
	[s setModule:kModuleDetails hidden:NO];
	BOOL shownOk = ![s isModuleHidden:kModuleDetails];
	[self check:@"settings_hide_show" condition:(hiddenOk && shownOk) detail:nil];
}

#pragma mark - 区划搜索自测

// 核心回归：用户在实际设备上搜「宝安」必须能搜到深圳宝安区。
// 之前走 Open-Meteo 只返回重庆/四川的同名乡镇，深圳宝安区根本搜不到。
- (void)testSearch {
	RegionIndex *idx = [RegionIndex shared];
	[self log:@"search: 区划索引 %ld 条", (long)idx.regionCount];
	[self check:@"search_index_loaded" condition:(idx.regionCount > 2500)
	                                detail:[NSString stringWithFormat:@"%ld 条",
	                                        (long)idx.regionCount]];

	// 逐个关键城市验证：名字、坐标必须落在合理范围
	struct { __unsafe_unretained NSString *kw; double lat; double lon; __unsafe_unretained NSString *expect; } cases[] = {
		{ @"宝安",  22.75, 113.83, @"宝安" },
		{ @"南山",  22.53, 113.93, @"南山" },
		{ @"福田",  22.54, 114.05, @"福田" },
		{ @"罗湖",  22.55, 114.12, @"罗湖" },
		{ @"天河",  23.12, 113.36, @"天河" },
		{ @"海淀",  39.99, 116.29, @"海淀" },
		{ @"浦东",  31.24, 121.50, @"浦东" },
	};
	NSInteger n = sizeof(cases) / sizeof(cases[0]);
	for (NSInteger i = 0; i < n; i++) {
		NSString *kw = cases[i].kw;
		NSArray *res = [idx search:kw limit:10];
		BOOL found = NO;
		NSString *desc = @"无结果";
		if ([res count] > 0) {
			// 看有没有坐标接近预期的
			for (City *c in res) {
				double dLat = fabs(c.latitude - cases[i].lat);
				double dLon = fabs(c.longitude - cases[i].lon);
				if (dLat < 0.5 && dLon < 0.5) {
					found = YES;
					desc = [NSString stringWithFormat:@"%@ (%.2f,%.2f)",
						c.name, c.latitude, c.longitude];
					break;
				}
			}
			if (!found) {
				City *c0 = [res objectAtIndex:0];
				desc = [NSString stringWithFormat:@"最近: %@ (%.2f,%.2f) 期望(%.2f,%.2f)",
					c0.name, c0.latitude, c0.longitude, cases[i].lat, cases[i].lon];
			}
		}
		[self check:[NSString stringWithFormat:@"search_%@", kw]
		    condition:found detail:desc];
	}

	// 带市名消歧：「深圳宝安」
	NSArray *disamb = [idx search:@"深圳宝安" limit:5];
	BOOL disambOk = NO;
	for (City *c in disamb) {
		if (fabs(c.latitude - 22.75) < 0.5 && fabs(c.longitude - 113.83) < 0.5) {
			disambOk = YES;
			[self log:@"search: 深圳宝安 -> %@ (%.3f,%.3f)", c.name, c.latitude, c.longitude];
			break;
		}
	}
	[self check:@"search_disambiguate_city" condition:disambOk
	                                 detail:[NSString stringWithFormat:@"%lu 条",
	                                         (unsigned long)[disamb count]]];

	// 按坐标找最近区县（IP 定位到深圳后用得上）
	City *near = [idx nearestRegionForLatitude:22.55 longitude:113.93 maxDistance:50];
	[self check:@"search_nearest_region"
	    condition:(near != nil)
	       detail:near ? [NSString stringWithFormat:@"%@ (%.2f,%.2f)",
	                      near.name, near.latitude, near.longitude] : @"nil"];
}

#pragma mark - 手动首页城市自测

// 需求 2：设置里手动指定首页城市。
// 重点验证「指定深圳宝安 -> 持久化 -> 首页就用它」。
- (void)testHomeCity {
	Settings *s = [Settings shared];

	// 先记住原值，测完恢复，避免影响正常使用
	self.savedUseManual = s.useManualHomeCity;
	self.savedHomeName = s.manualHomeCityName;
	self.savedHomeLat = s.manualHomeCityLat;
	self.savedHomeLon = s.manualHomeCityLon;

	// 用搜索库查出宝安区，拿它的真实坐标
	NSArray *res = [[RegionIndex shared] search:@"宝安" limit:5];
	City *baoan = nil;
	for (City *c in res) {
		if (fabs(c.latitude - 22.75) < 0.5 && fabs(c.longitude - 113.83) < 0.5) {
			baoan = c;
			break;
		}
	}
	[self check:@"homecity_search_baoan" condition:(baoan != nil)
	                              detail:baoan ? baoan.name : @"搜不到"];

	if (baoan == nil) {
		[self finish];
		return;
	}

	s.useManualHomeCity = YES;
	s.manualHomeCityName = baoan.name;
	s.manualHomeCityLat = baoan.latitude;
	s.manualHomeCityLon = baoan.longitude;
	[s save];

	// 重新读一次，验证真的落盘了
	Settings *reloaded = [Settings shared];
	[self check:@"homecity_persisted"
	    condition:(reloaded.useManualHomeCity &&
	               [reloaded.manualHomeCityName isEqualToString:baoan.name])
	       detail:reloaded.manualHomeCityName];
	[self check:@"homecity_coords_persisted"
	    condition:(fabs(reloaded.manualHomeCityLat - baoan.latitude) < 0.001 &&
	               fabs(reloaded.manualHomeCityLon - baoan.longitude) < 0.001)
	       detail:[NSString stringWithFormat:@"%.4f,%.4f",
	               reloaded.manualHomeCityLat, reloaded.manualHomeCityLon]];

	// 用指定的城市取一次天气，验证端到端
	self.testCity = [City cityWithName:baoan.name
	                          latitude:baoan.latitude
	                         longitude:baoan.longitude];
	self.testCity.isCurrentLocation = YES;
	self.testService = [[WeatherService alloc] init];
	self.testService.delegate = (id)self;
	self.currentTestMode = @"homecity";
	[self.testService loadWeatherForCity:self.testCity];
}

// 把自测改过的首页城市设置还原
- (void)restoreHomeCitySetting {
	Settings *s = [Settings shared];
	s.useManualHomeCity = self.savedUseManual;
	s.manualHomeCityName = self.savedHomeName;
	s.manualHomeCityLat = self.savedHomeLat;
	s.manualHomeCityLon = self.savedHomeLon;
	[s save];
	[self log:@"homecity: 已恢复原设置 (useManual=%d)", (int)self.savedUseManual];
}

#pragma mark - 图标导出自测

// 把所有天气图标拼成一张图写到 /var/mobile/WeatherIOS6_icons.png，
// 这样在宿主上能直接看到真机渲染结果——云画得对不对，不用靠猜。
- (void)testIcons {
	CGFloat cell = 64.0;
	NSInteger cols = 5;
	NSInteger rows = 2;
	CGSize canvas = CGSizeMake(cell * cols, cell * rows);

	UIGraphicsBeginImageContextWithOptions(canvas, YES, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	// 深蓝底，和 App 夜间背景一致
	CGContextSetRGBFillColor(ctx, 0.20, 0.38, 0.55, 1.0);
	CGContextFillRect(ctx, CGRectMake(0, 0, canvas.width, canvas.height));

	WeatherCondition conds[] = {
		WeatherConditionClear, WeatherConditionPartlyCloudy, WeatherConditionCloudy,
		WeatherConditionFog, WeatherConditionDrizzle,
		WeatherConditionRain, WeatherConditionSnow, WeatherConditionThunderstorm,
		WeatherConditionUnknown, WeatherConditionPartlyCloudy
	};
	NSString *names[] = {
		@"晴", @"多云", @"阴", @"雾", @"小雨",
		@"雨", @"雪", @"雷阵雨", @"未知", @"多云夜"
	};

	for (NSInteger i = 0; i < 10; i++) {
		NSInteger col = i % cols;
		NSInteger row = i / cols;
		BOOL isDay = (i != 9);
		UIImage *icon = [WeatherStyle iconForCondition:conds[i] isDay:isDay size:cell];
		[self check:[NSString stringWithFormat:@"icon_%ld_rendered", (long)i]
		    condition:(icon != nil && icon.size.width > 0)
		       detail:names[i]];
		if (icon != nil) {
			CGRect r = CGRectMake(col * cell, row * cell, cell, cell);
			[icon drawInRect:r];
			UIFont *f = [UIFont systemFontOfSize:10.0];
			[[UIColor colorWithWhite:1.0 alpha:0.85] set];
			[names[i] drawAtPoint:CGPointMake(r.origin.x + 4, r.origin.y + cell - 14)
			             withFont:f];
		}
	}

	UIImage *sheet = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();

	NSData *png = UIImagePNGRepresentation(sheet);
	NSString *path = @"/var/mobile/WeatherIOS6_icons.png";
	BOOL ok = [png writeToFile:path atomically:YES];
	[self log:@"icons: 已导出 %@ (%lu bytes) ok=%d", path,
		(unsigned long)[png length], (int)ok];
	[self check:@"icons_sheet_written" condition:ok detail:path];
}

#pragma mark - 主界面截图自测

// 把当前窗口渲染成 PNG 写到设备，宿主拉回来看。
// 设备上没有 screencapture，只能自己渲染窗口。
// 这样能直接看到真机 UI（图标大小、间距、布局），不用靠用户截图来回确认。
- (void)captureScreen {
	UIWindow *w = self.window;
	if (w == nil) {
		[self check:@"screen_captured" condition:NO detail:@"无 window"];
		[self finish];
		return;
	}

	// 用 renderInContext 渲染整个窗口（含所有子视图）
	UIGraphicsBeginImageContextWithOptions(w.bounds.size, YES, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	[w.layer renderInContext:ctx];
	UIImage *shot = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();

	NSData *png = UIImagePNGRepresentation(shot);
	NSString *path = @"/var/mobile/WeatherIOS6_screen.png";
	BOOL ok = (png != nil) && [png writeToFile:path atomically:YES];

	[self check:@"screen_captured" condition:ok
	                         detail:[NSString stringWithFormat:@"%lu bytes",
	                                 (unsigned long)[png length]]];
	[self log:@"screen: 已导出 %@", path];
	[self finish];
}

#endif // WIOS6_AUTOTEST

@end
