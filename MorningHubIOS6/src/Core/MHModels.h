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
// v1.0.1：服务端契约承诺 audio.url 恒存在（相对路径 /api/v1/briefing/audio/{date}.mp3）。
// 客户端优先用它拼基础地址下载，服务端改路径时无需再改客户端。
@property (nonatomic, copy) NSString *url;
// 音频强 ETag（音频不走 gzip，不会被弱化为 W/"..."）。存在时用于续传 If-Range。
@property (nonatomic, copy) NSString *etag;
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

#pragma mark - 订阅源 / 单集（Feeds，Phase 1/2）

// 一个 B 站订阅源（/api/v1/feeds/sources）。
@interface MHFeedSource : NSObject
@property (nonatomic, copy)   NSString *sourceId;      // 后端 id，如 bili_juya
@property (nonatomic, copy)   NSString *name;          // 展示名
@property (nonatomic, copy)   NSString *type;          // bilibili_uid / manual
@property (nonatomic, copy)   NSString *uid;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSInteger count;         // 已抓取的单集数
@property (nonatomic, copy)   NSString *latestPublishedAt;

+ (instancetype)sourceWithDictionary:(NSDictionary *)dict;
// 统一音频源 ID：feed:<source_id>
- (NSString *)sourceKey;
@end

// 一期订阅单集（/api/v1/feeds/episodes、/api/v1/feeds/episodes/{id}）。
@interface MHFeedEpisode : NSObject
@property (nonatomic, copy)   NSString *episodeId;
@property (nonatomic, copy)   NSString *sourceId;
@property (nonatomic, copy)   NSString *sourceName;
@property (nonatomic, copy)   NSString *sourceType;
@property (nonatomic, copy)   NSString *title;
@property (nonatomic, copy)   NSString *url;
@property (nonatomic, copy)   NSString *publishedAt;
@property (nonatomic, copy)   NSString *fetchedAt;
@property (nonatomic, assign) double durationSec;

@property (nonatomic, assign) BOOL audioAvailable;
@property (nonatomic, assign) long long audioSizeBytes;
@property (nonatomic, copy)   NSString *audioFilename;
@property (nonatomic, copy)   NSString *audioEtag;
// 服务端契约 audio.url（相对路径 /api/v1/feeds/audio/{id}.mp3）。优先用它下载。
@property (nonatomic, copy)   NSString *audioURL;

// 服务端契约：status = ready | unavailable；source = bilibili_official | none。
// unavailable 表示无官方软字幕、仅交付音频，属正常降级，不是故障。
@property (nonatomic, copy)   NSString *transcriptStatus;
@property (nonatomic, copy)   NSString *summary;
@property (nonatomic, strong) NSArray *keyPoints;          // NSString 数组
@property (nonatomic, copy)   NSString *cleanText;         // 详情接口才有的完整文稿
@property (nonatomic, assign) BOOL hasSegments;

+ (instancetype)episodeWithDictionary:(NSDictionary *)dict;

- (BOOL)hasTranscript;                 // transcriptStatus == ready 且非空 keyPoints/summary
- (NSString *)publishedDay;            // "12-10"
- (NSString *)durationLine;            // "3:09"
- (NSString *)transcriptBadge;         // "字幕文稿" / "纯音频"
// 统一音频源 ID：feed:<source_id>（所有单集同源，队列按源聚合取最新一期）
- (NSString *)sourceKey;
@end

// 内容服务（service/status 的 5 个组件：daily_job / llm / bilibili / briefing / tts）。
@interface MHContentService : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, copy) NSString *status;   // ok / warn / fail / unknown
@property (nonatomic, copy) NSString *detail;   // 次要说明
+ (instancetype)serviceWithKey:(NSString *)key dictionary:(NSDictionary *)dict;
// 从 /api/v1/service/status 的 components 字典一次性构造 5 项（缺失补 unknown）。
+ (NSArray *)contentServicesFromComponents:(NSDictionary *)components;
- (BOOL)isHealthy;
@end

// 云端设置（/api/v1/settings）。
@interface MHServerSettings : NSObject
@property (nonatomic, copy)   NSString *weatherCity;
@property (nonatomic, assign) double weatherLatitude;
@property (nonatomic, assign) double weatherLongitude;
@property (nonatomic, copy)   NSString *ttsRate;         // -20% / -10% / +0% / +10%
@property (nonatomic, strong) NSArray *disabledSources;  // NSString source id
+ (instancetype)settingsWithDictionary:(NSDictionary *)dict;
// 供 PATCH /api/v1/settings 用的最小变更字典。
- (NSDictionary *)patchDictionary;
@end

// 城市搜索结果（/api/v1/settings/cities?q=）。
@interface MHCity : NSObject
@property (nonatomic, copy)   NSString *name;
@property (nonatomic, copy)   NSString *admin1;
@property (nonatomic, copy)   NSString *country;
@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;
+ (instancetype)cityWithDictionary:(NSDictionary *)dict;
- (NSString *)displayLine;   // "深圳 · 广东 · 中国"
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
// 内容服务（来自 /api/v1/service/status，由 MHDataStore 融合，不在 monitor JSON 里）。
@property (nonatomic, strong) NSArray *contentServices;  // MHContentService
// service/status 的 issues 融合进顶部告警区（bili_cookie_expired / daily_job_stale / llm_fallback_used）。
@property (nonatomic, strong) NSArray *serviceIssues;    // NSDictionary（code/message/level）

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
