//
// MHConfig.h —— 运行期配置（零手敲）。
//
// 配置落 /var/mobile/Library/Application Support/MorningHub/config.plist，
// 由宿主机 scripts/push_config.sh 从 MH_BASE_URL / MH_API_KEY 环境变量写入，
// App 内设置页同样可读写同一份文件。密钥不进 Git、不写进二进制。
//

#import <Foundation/Foundation.h>

extern NSString *const MHConfigDirectory;
extern NSString *const MHConfigPath;
extern NSString *const MHAudioCacheDirectory;
extern NSString *const MHBriefingCacheDirectory;
// 旧版单文件缓存（P0/P1）。保留常量是为了启动时把它迁走并删除，
// 不要再用它写新缓存——现在的早报 JSON 按日期分文件，才能做「只留最近 2 份」。
extern NSString *const MHBriefingCachePath;

// 本地缓存保留策略：只留最近 2 天（最多 2 份日期的音频与 JSON）。
// 设备数据分区只有 2 GB，一份 mp3 就 1.1 MB，7 天会吃掉 8 MB 且毫无用处。
#define MHLocalCacheRetentionDays 2
#define MHLocalCacheRetentionCount 2

extern NSString *const MHDefaultBaseURL;

@interface MHAlarmConfig : NSObject <NSCopying>

// 0 = 周日 … 6 = 周六（与 NSDateComponents.weekday-1 一致）。
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSInteger hour;
@property (nonatomic, assign) NSInteger minute;
@property (nonatomic, copy)   NSArray *weekdays;   // NSNumber(0..6)
@property (nonatomic, assign) BOOL fadeIn;

// 下一条触发时刻（今天的已过就顺延到下一次匹配的星期）。
- (NSDate *)nextFireDateFrom:(NSDate *)now;
- (NSString *)weekdaySummary;

+ (instancetype)defaultConfig;

@end

@interface MHConfig : NSObject

@property (nonatomic, copy)   NSString *baseURL;
@property (nonatomic, copy)   NSString *apiKey;
// 可选管理员 Key：4 个写接口用它做 Bearer；为空时回退 apiKey。
@property (nonatomic, copy)   NSString *adminApiKey;
@property (nonatomic, assign) NSInteger monitorIntervalSec;   // 15 / 30 / 60
@property (nonatomic, strong) MHAlarmConfig *alarmConfig;

+ (instancetype)shared;
+ (instancetype)reload;

- (BOOL)isConfigured;                 // baseURL 与 apiKey 都非空
// 写接口实际使用的 admin key（adminApiKey 非空则用它，否则回退 apiKey）。
- (NSString *)effectiveAdminKey;
- (NSURL *)URLForPath:(NSString *)path query:(NSDictionary *)query;
- (NSString *)absoluteURLStringForPath:(NSString *)path query:(NSDictionary *)query;

- (BOOL)save;                         // 写回 config.plist（仅本机，含密钥）
- (NSDictionary *)dictionaryRepresentation;
- (NSString *)maskedAPIKey;
- (NSString *)maskedAdminKey;

@end
