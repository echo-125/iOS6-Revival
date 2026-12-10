//
// MHModels.h —— 后端 JSON 的强类型对象。
//
// 为什么要包一层：直接在 VC 里从 NSDictionary 里取值，键名拼错只会得到 nil，
// 界面上表现为「一片空白」，而日志里请求是成功的——P0 就是这么翻车的。
// 模型层缺字段会变成 nil 属性，配合 isComplete 可以明确判定。
//

#import <Foundation/Foundation.h>

#pragma mark - 早报

@interface MHBriefingItem : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *category;
@property (nonatomic, copy) NSString *url;

// 后端 v1 新增的两个字段（旧数据没有，必须能优雅降级）：
//   detail          编辑写好的中文解读，比 summary 长得多，详情页主正文
//   sourceContent   清洗后的原文摘录，详情页的「原信源摘录」卡片
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, copy) NSString *sourceContent;

+ (instancetype)itemWithDictionary:(NSDictionary *)dict;

// 详情页正文：detail 优先，旧数据回退 summary（永不为 nil）。
- (NSString *)bodyText;
// 是否值得显示「原信源摘录」卡片。
- (BOOL)hasSourceContent;
// 来源域名（去掉 www.），没有 URL 时返回空串。
- (NSString *)sourceHost;

@end

@interface MHAudioMeta : NSObject
@property (nonatomic, copy) NSString *date;
@property (nonatomic, copy) NSString *filename;
@property (nonatomic, copy) NSString *sha256;
@property (nonatomic, assign) long long sizeBytes;
@property (nonatomic, assign) double durationSec;
+ (instancetype)metaWithDictionary:(NSDictionary *)dict;
@end

@interface MHBriefing : NSObject

@property (nonatomic, copy) NSString *date;
@property (nonatomic, copy) NSString *generatedAt;
@property (nonatomic, copy) NSString *summary;
@property (nonatomic, copy) NSString *broadcastScript;
@property (nonatomic, strong) MHAudioMeta *audio;
@property (nonatomic, strong) NSArray *items;            // MHBriefingItem

// 天气：保留原始字典，展示层按需取，避免为每个字段造属性。
@property (nonatomic, strong) NSDictionary *weather;
@property (nonatomic, copy) NSString *weatherCity;
@property (nonatomic, copy) NSString *weatherSummary;
@property (nonatomic, copy) NSString *weatherText;
@property (nonatomic, copy) NSString *weatherAdvice;
@property (nonatomic, assign) double temperatureC;
@property (nonatomic, assign) double temperatureMaxC;
@property (nonatomic, assign) double temperatureMinC;
@property (nonatomic, assign) NSInteger precipitationProbability;

+ (instancetype)briefingWithDictionary:(NSDictionary *)dict;

// 至少要有日期和 items，界面才值得渲染。
- (BOOL)isUsable;
- (NSString *)temperatureLine;      // "22.5°C  多云  15~23°C"
- (NSString *)precipitationLine;    // "降水概率 67% · 记得带伞"

@end

#pragma mark - 归档

@interface MHArchiveEntry : NSObject
@property (nonatomic, copy) NSString *date;
@property (nonatomic, copy) NSString *weatherText;
@property (nonatomic, copy) NSString *weatherSummary;
@property (nonatomic, copy) NSString *firstTitle;
@property (nonatomic, assign) NSInteger itemCount;
@property (nonatomic, assign) double durationSec;
@property (nonatomic, assign) BOOL hasAudio;
+ (instancetype)entryWithDictionary:(NSDictionary *)dict;
@end

#pragma mark - 监控

@interface MHServiceStatus : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *active;
@property (nonatomic, copy) NSString *subState;
@property (nonatomic, copy) NSString *status;      // active / inactive / failed / not-found / unavailable
@property (nonatomic, assign) long long memoryBytes;
+ (instancetype)serviceWithDictionary:(NSDictionary *)dict;
- (BOOL)isHealthy;
- (NSString *)statusText;
@end

@interface MHContainerStatus : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *image;
@property (nonatomic, copy) NSString *state;
@property (nonatomic, copy) NSString *status;
@property (nonatomic, assign) double cpuPercent;
@property (nonatomic, assign) double memoryMB;
+ (instancetype)containerWithDictionary:(NSDictionary *)dict;
- (BOOL)isHealthy;
- (NSString *)healthLabel;
@end

@interface MHMonitorSnapshot : NSObject

@property (nonatomic, copy) NSString *collectedAt;
@property (nonatomic, copy) NSString *level;       // ok / warn / critical
@property (nonatomic, strong) NSArray *alerts;     // NSDictionary（code/level/message/subject）

@property (nonatomic, assign) double cpuPercent;
@property (nonatomic, assign) NSInteger cpuCount;
@property (nonatomic, assign) double load1;
@property (nonatomic, assign) double load5;
@property (nonatomic, assign) double load15;

@property (nonatomic, assign) long long memTotal;
@property (nonatomic, assign) long long memUsed;
@property (nonatomic, assign) double memPercent;
@property (nonatomic, assign) double swapPercent;
@property (nonatomic, assign) long long swapUsed;
@property (nonatomic, assign) long long swapTotal;

@property (nonatomic, assign) double diskPercent;
@property (nonatomic, assign) long long diskTotal;
@property (nonatomic, assign) long long diskUsed;
@property (nonatomic, assign) long long diskFree;

@property (nonatomic, assign) double uptimeSec;
@property (nonatomic, strong) NSArray *services;    // MHServiceStatus
@property (nonatomic, strong) NSArray *containers;  // MHContainerStatus
@property (nonatomic, assign) BOOL dockerAvailable;

+ (instancetype)snapshotWithDictionary:(NSDictionary *)dict;

- (BOOL)isUsable;
- (NSInteger)healthyServiceCount;
- (NSInteger)healthyContainerCount;
- (NSString *)alertSummary;      // "内存使用率 88.2% 超过告警阈值 85%"
- (NSString *)compactStatusLine; // 床头模式底部那条： "CPU 12% | RAM 35% | 服务 5/5"

@end

// 字节数转人类可读（设备上不看科学计数法）。
NSString *MHFormatBytes(long long bytes);
// 监控磁贴右上角用的紧凑单位：787M / 1.7G / 10.3/39.3G，整体不超过 10 字符。
// 专门为了消灭 "787.0 MB/1...." 这种省略号截断。
NSString *MHFormatBytesCompact(long long bytes);
NSString *MHFormatBytesPairCompact(long long used, long long total);
NSString *MHFormatDuration(double seconds);
