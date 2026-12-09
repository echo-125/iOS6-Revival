#import "Settings.h"

NSString *const kSettingsDidChangeNotification = @"WeatherIOS6SettingsDidChange";

NSString *const kModuleCurrent      = @"current";
NSString *const kModuleHourlyStrip  = @"hourly_strip";
NSString *const kModuleHourlyChart  = @"hourly_chart";
NSString *const kModuleSunArc       = @"sun_arc";
NSString *const kModuleDetails      = @"details";
NSString *const kModuleDaily        = @"daily";
NSString *const kModuleDailyChart   = @"daily_chart";

static NSString *const kKeyDataSource = @"wios6.dataSource";
static NSString *const kKeyUnit       = @"wios6.tempUnit";
static NSString *const kKey24Hour     = @"wios6.use24h";
static NSString *const kKeyOrder      = @"wios6.moduleOrder";
static NSString *const kKeyHidden     = @"wios6.hiddenModules";
static NSString *const kKeyLocFirst   = @"wios6.locFirst";
static NSString *const kKeyRefresh    = @"wios6.refreshMin";
static NSString *const kKeyManualHome = @"wios6.manualHome";

// Which providers only cover the United States. Kept next to the enum so the
// service and the settings screen agree on one definition.
BOOL DataSourceIsUSOnly(DataSourcePreference p) {
	return p == DataSourcePreferenceNWS;
}
static NSString *const kKeyHomeName   = @"wios6.homeName";
static NSString *const kKeyHomeLat    = @"wios6.homeLat";
static NSString *const kKeyHomeLon    = @"wios6.homeLon";

@implementation Settings

+ (Settings *)shared {
	static Settings *s = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		s = [[Settings alloc] init];
		[s load];
	});
	return s;
}

+ (NSArray *)allModuleIdentifiers {
	return @[kModuleCurrent, kModuleHourlyStrip, kModuleHourlyChart,
	         kModuleSunArc, kModuleDetails, kModuleDaily, kModuleDailyChart];
}

+ (NSString *)displayNameForModule:(NSString *)identifier {
	NSDictionary *names = @{
		kModuleCurrent:     @"当前天气",
		kModuleHourlyStrip: @"逐时预报条",
		kModuleHourlyChart: @"24 小时曲线",
		kModuleSunArc:      @"日出日落",
		kModuleDetails:     @"详细指标",
		kModuleDaily:       @"7 日预报",
		kModuleDailyChart:  @"7 日趋势图",
	};
	return [names objectForKey:identifier] ?: identifier;
}

- (void)load {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];

	_dataSource = (DataSourcePreference)[d integerForKey:kKeyDataSource];
	_temperatureUnit = (TemperatureUnit)[d integerForKey:kKeyUnit];
	_use24HourClock = [d objectForKey:kKey24Hour] ? [d boolForKey:kKey24Hour] : YES;

	// 模块顺序：读出来要校验，避免配置损坏导致模块丢失
	NSArray *saved = [d arrayForKey:kKeyOrder];
	NSArray *all = [[self class] allModuleIdentifiers];
	NSMutableArray *order = [NSMutableArray array];
	if ([saved isKindOfClass:[NSArray class]]) {
		for (NSString *m in saved) {
			if ([all containsObject:m] && ![order containsObject:m]) {
				[order addObject:m];
			}
		}
	}
	// 补上缺失的（新版本新增的模块）
	for (NSString *m in all) {
		if (![order containsObject:m]) [order addObject:m];
	}
	_moduleOrder = order;

	NSArray *hidden = [d arrayForKey:kKeyHidden];
	_hiddenModules = [hidden isKindOfClass:[NSArray class]] ? hidden : @[];

	_showCurrentLocationFirst = [d objectForKey:kKeyLocFirst]
		? [d boolForKey:kKeyLocFirst] : YES;

	_useManualHomeCity = [d boolForKey:kKeyManualHome];
	_manualHomeCityName = [d objectForKey:kKeyHomeName];
	_manualHomeCityLat = [d doubleForKey:kKeyHomeLat];
	_manualHomeCityLon = [d doubleForKey:kKeyHomeLon];

	NSInteger r = [d integerForKey:kKeyRefresh];
	_autoRefreshMinutes = (r > 0) ? r : 30;
}

- (void)save {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setInteger:_dataSource forKey:kKeyDataSource];
	[d setInteger:_temperatureUnit forKey:kKeyUnit];
	[d setBool:_use24HourClock forKey:kKey24Hour];
	[d setObject:_moduleOrder forKey:kKeyOrder];
	[d setObject:_hiddenModules forKey:kKeyHidden];
	[d setBool:_showCurrentLocationFirst forKey:kKeyLocFirst];
	[d setInteger:_autoRefreshMinutes forKey:kKeyRefresh];
	[d setBool:_useManualHomeCity forKey:kKeyManualHome];
	if (_manualHomeCityName) [d setObject:_manualHomeCityName forKey:kKeyHomeName];
	[d setDouble:_manualHomeCityLat forKey:kKeyHomeLat];
	[d setDouble:_manualHomeCityLon forKey:kKeyHomeLon];
	[d synchronize];

	[[NSNotificationCenter defaultCenter]
		postNotificationName:kSettingsDidChangeNotification object:nil];
}

- (void)setDataSource:(DataSourcePreference)v {
	if (_dataSource == v) return;
	_dataSource = v;
	[self save];
}

- (void)setTemperatureUnit:(TemperatureUnit)v {
	if (_temperatureUnit == v) return;
	_temperatureUnit = v;
	[self save];
}

- (void)setUse24HourClock:(BOOL)v {
	if (_use24HourClock == v) return;
	_use24HourClock = v;
	[self save];
}

- (void)setAutoRefreshMinutes:(NSInteger)v {
	if (_autoRefreshMinutes == v) return;
	_autoRefreshMinutes = v;
	[self save];
}

- (void)setShowCurrentLocationFirst:(BOOL)v {
	if (_showCurrentLocationFirst == v) return;
	_showCurrentLocationFirst = v;
	[self save];
}

- (BOOL)isModuleHidden:(NSString *)ident {
	return [_hiddenModules containsObject:ident];
}

- (void)setModule:(NSString *)ident hidden:(BOOL)hidden {
	NSMutableArray *h = [NSMutableArray arrayWithArray:_hiddenModules];
	if (hidden) {
		if (![h containsObject:ident]) [h addObject:ident];
	} else {
		[h removeObject:ident];
	}
	_hiddenModules = h;
	[self save];
}

- (void)moveModuleFrom:(NSInteger)from to:(NSInteger)to {
	NSInteger n = (NSInteger)[_moduleOrder count];
	if (from < 0 || from >= n || to < 0 || to >= n || from == to) return;
	NSMutableArray *m = [NSMutableArray arrayWithArray:_moduleOrder];
	id obj = [m objectAtIndex:from];
	[m removeObjectAtIndex:from];
	[m insertObject:obj atIndex:to];
	_moduleOrder = m;
	[self save];
}

// 温度单位转换与格式化（全 App 统一走这里，避免各处写死 ℃）
- (NSString *)formatTemperature:(double)celsius {
	if (self.temperatureUnit == TemperatureUnitFahrenheit) {
		return [NSString stringWithFormat:@"%.0f°", celsius * 9.0 / 5.0 + 32.0];
	}
	return [NSString stringWithFormat:@"%.0f°", celsius];
}

- (double)convertTemperature:(double)celsius {
	return (self.temperatureUnit == TemperatureUnitFahrenheit)
		? celsius * 9.0 / 5.0 + 32.0 : celsius;
}

- (NSString *)unitSuffix {
	return (self.temperatureUnit == TemperatureUnitFahrenheit) ? @"°F" : @"°C";
}

@end
