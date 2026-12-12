//
// MHDataStore.h —— 全 App 唯一的数据源。
//
// 为什么要有这一层（P0 的教训）：
//   P0 直接在 RootViewController 里把请求结果 setRow: 到各个 Tab。
//   但 UITabBarController 只加载当前选中 Tab 的 viewDidLoad，其余 Tab 的 rows 还是 nil，
//   setRow: 被守卫条件挡掉，数据丢掉；等用户切过去时 viewDidLoad 才建行，
//   永远是初始占位。表面现象是「网络成功但页面空白」。
//
// 现在的约定：
//   网络结果只写进 store → store 发通知 → 任何已经/以后创建的视图都主动从 store 拉最新值渲染。
//   视图不在 viewDidLoad 里等数据，而是在 viewWillAppear 和通知回调里各刷一次。
//

#import <Foundation/Foundation.h>

#import "MHModels.h"
#import "MHAudioPlayer.h"

@class MHQueueItem;

extern NSString *const MHBriefingDidUpdateNotification;
extern NSString *const MHMonitorDidUpdateNotification;
extern NSString *const MHArchiveDidUpdateNotification;
extern NSString *const MHConnectionStateDidChangeNotification;
extern NSString *const MHFeedsDidUpdateNotification;
extern NSString *const MHSettingsDidUpdateNotification;

typedef NS_ENUM(NSInteger, MHConnectionState) {
	MHConnectionStateUnknown = 0,
	MHConnectionStateLoading,
	MHConnectionStateOK,
	MHConnectionStateError
};

// 手动刷新的结果。刷新按钮必须据此给出明确反馈，禁止静默。
typedef NS_ENUM(NSInteger, MHRefreshOutcome) {
	MHRefreshOutcomeFailed = 0,      // 网络/解析失败，error 里有原因
	MHRefreshOutcomeUpdated,         // 拿到新内容（HTTP 200）
	MHRefreshOutcomeNotModified,     // 服务端 304，内容没变
	MHRefreshOutcomeBusy             // 已有一个请求在飞，本次被合并
};

// completion 永远在主线程被调用一次（除非调用方传 nil）。
typedef void (^MHRefreshCompletion)(MHRefreshOutcome outcome,
                                    NSError *error,
                                    MHBriefing *briefing);

@interface MHDataStore : NSObject

+ (instancetype)shared;

// --- 早报 ---
@property (nonatomic, readonly) MHBriefing *briefing;
@property (nonatomic, readonly) MHConnectionState briefingState;
@property (nonatomic, readonly) NSString *briefingError;
// 是否还有早报请求在飞（刷新按钮据此显示转圈）。
@property (nonatomic, readonly) BOOL briefingLoading;

// --- 归档 ---
@property (nonatomic, readonly) NSArray *archive;      // MHArchiveEntry
@property (nonatomic, readonly) NSString *archiveError;

// --- 监控 ---
@property (nonatomic, readonly) MHMonitorSnapshot *monitor;
@property (nonatomic, readonly) MHConnectionState monitorState;
@property (nonatomic, readonly) NSString *monitorError;
@property (nonatomic, readonly) NSDate *monitorLastUpdate;

// 强制刷新（下拉刷新 / 手动重试）。
// force = YES 时**完全不带 If-None-Match**，确保一定拿到 200 的新 body，
// 而不是被 304 打发（手动刷新只回「已是最新」时必须是真的确认过服务端）。
- (void)refreshBriefingForce:(BOOL)force;

// 带结果回调的版本，供刷新按钮给出 MHToast 反馈。
- (void)refreshBriefingForce:(BOOL)force completion:(MHRefreshCompletion)completion;

- (void)refreshArchive;
- (void)refreshArchiveWithCompletion:(void (^)(NSError *error))completion;
- (void)refreshMonitor;

// 监控定时轮询：只在监控页可见或床头模式时开。
- (void)startMonitorPollingWithInterval:(NSTimeInterval)interval;
- (void)stopMonitorPolling;
@property (nonatomic, readonly) BOOL isMonitorPolling;

// 手动重生成当日早报。
- (void)rebuildTodayWithCompletion:(void (^)(NSString *message, NSError *error))completion;

// 清掉 ETag 与所有本地早报 JSON 缓存。
- (void)clearBriefingCache;

// 只保留最近 2 份日期的早报 JSON（与音频缓存同策略），返回删掉的文件数。
- (NSInteger)pruneBriefingCache;

#pragma mark - 多源 Feeds（Phase 1/2）

@property (nonatomic, readonly) NSArray *feedSources;     // MHFeedSource
@property (nonatomic, readonly) NSArray *feedEpisodes;    // MHFeedEpisode（按发布时间倒序）
@property (nonatomic, readonly) NSString *feedsError;
@property (nonatomic, readonly) BOOL feedsLoading;

// 强制/协商刷新 sources + episodes（并驱动 MHPlaylistStore 增量发现）。
- (void)refreshFeedsForce:(BOOL)force completion:(void (^)(NSError *error))completion;
- (MHFeedEpisode *)latestEpisodeForSourceId:(NSString *)sourceId;

// 写接口：触发同步 + 轮询状态；投喂单个视频。
- (void)syncFeedsWithCompletion:(void (^)(NSString *message, NSError *error))completion;
- (void)ingestFeed:(NSString *)url completion:(void (^)(NSString *message, NSError *error))completion;

#pragma mark - 内容服务 + 云端设置

@property (nonatomic, readonly) NSArray *contentServices;      // MHContentService
@property (nonatomic, readonly) MHServerSettings *serverSettings;
- (void)refreshServiceStatus;
- (void)refreshSettingsWithCompletion:(void (^)(NSError *error))completion;
// PATCH 往返：先读原值（调用方负责），这里只发 patch 并刷新。
- (void)patchSettings:(NSDictionary *)patch completion:(void (^)(NSError *error))completion;
- (void)searchCities:(NSString *)query completion:(void (^)(NSArray *cities, NSError *error))completion;

// v1.0.1：城市搜索请求序号。每次真正发请求 begin 一次拿到递增 token，
// 回调里用 isCitySearchResultCurrent: 判断是否已被更新的输入取代（过期即丢弃）。
- (NSInteger)beginCitySearch;
- (BOOL)isCitySearchResultCurrent:(NSInteger)seq;

#pragma mark - 连播队列

// 按队列顺序构建已启用源的音频轨道（已缓存的填 localPath）。
- (NSArray *)buildAudioQueueAlarm:(BOOL)alarm;
// 统一解析某个队列源的最新一期时长（秒）。briefing 取早报音频；feed 取最新单集。
// 播报页与队列编辑页共用这一套解析，避免各算各的导致 --:-- 与总时长不一致。
- (NSInteger)durationForQueueItem:(MHQueueItem *)item;
// 计算受保护单集（两套队列已启用源的最新一期）并执行受保护 LRU（上限 35MB）。
- (NSInteger)pruneFeedCacheProtectingEnabled;

@end
