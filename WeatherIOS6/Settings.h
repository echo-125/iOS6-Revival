#import <Foundation/Foundation.h>

// 应用设置。存在 NSUserDefaults 里（iOS 6 支持，键名带前缀避免冲突）。
// 变化时发通知，让已创建的页面即时生效。

typedef NS_ENUM(NSInteger, DataSourcePreference) {
	DataSourcePreferenceAuto = 0,      // 自动：主源失败才用备源
	DataSourcePreferenceOpenMeteo,     // 强制 Open-Meteo
	DataSourcePreferenceChinaMirror,   // 强制中国天气网镜像
};

typedef NS_ENUM(NSInteger, TemperatureUnit) {
	TemperatureUnitCelsius = 0,
	TemperatureUnitFahrenheit,
};

extern NSString *const kSettingsDidChangeNotification;

@interface Settings : NSObject

+ (Settings *)shared;

// —— 数据源 ——
@property (nonatomic, assign) DataSourcePreference dataSource;

// —— 单位 ——
@property (nonatomic, assign) TemperatureUnit temperatureUnit;
@property (nonatomic, assign) BOOL use24HourClock;

// —— 显示 ——
// 模块顺序：元素是模块标识符字符串。见下方 kModule* 常量。
@property (nonatomic, strong) NSArray *moduleOrder;
// 隐藏的模块标识符
@property (nonatomic, strong) NSArray *hiddenModules;
// 是否显示当前定位城市在首页
@property (nonatomic, assign) BOOL showCurrentLocationFirst;

// 首页城市模式：自动定位 / 手动指定
@property (nonatomic, assign) BOOL useManualHomeCity;
// 手动指定的首页城市（用名字+坐标持久化，useManualHomeCity 为 YES 时生效）
@property (nonatomic, strong) NSString *manualHomeCityName;
@property (nonatomic, assign) double manualHomeCityLat;
@property (nonatomic, assign) double manualHomeCityLon;

// —— 刷新 ——
// 自动刷新间隔（分钟），0 = 关闭
@property (nonatomic, assign) NSInteger autoRefreshMinutes;

// 模块标识符
+ (NSArray *)allModuleIdentifiers;
+ (NSString *)displayNameForModule:(NSString *)identifier;

// 模块顺序与可见性操作
- (BOOL)isModuleHidden:(NSString *)ident;
- (void)setModule:(NSString *)ident hidden:(BOOL)hidden;
- (void)moveModuleFrom:(NSInteger)from to:(NSInteger)to;

// 温度格式化：全 App 统一走这两个方法，避免各处写死 ℃
- (NSString *)formatTemperature:(double)celsius;
- (double)convertTemperature:(double)celsius;
- (NSString *)unitSuffix;

- (void)save;

@end

// 模块标识符（顺序即默认顺序）
extern NSString *const kModuleCurrent;      // 当前天气大块
extern NSString *const kModuleHourlyStrip;  // 逐时横向条
extern NSString *const kModuleHourlyChart;  // 24 小时曲线
extern NSString *const kModuleSunArc;       // 日出日落弧线
extern NSString *const kModuleDetails;      // 详情网格
extern NSString *const kModuleDaily;        // 7 日列表
extern NSString *const kModuleDailyChart;   // 7 日趋势图
