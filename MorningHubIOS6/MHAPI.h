//
// MHAPI.h —— morning-hub-server v1 客户端。
//
// 全部请求走 LegacyNetworkKit（自带 OpenSSL 3.5.8 / libcurl 8.23），
// 严禁回退 NSURLConnection：设备自带的 OpenSSL 0.9.8zg 只到 TLS 1.0，
// 对现代 CDN 一律 tlsv1 alert protocol version。
//
// 每个请求都带 User-Agent: MorningHub-iOS6/1.0 与 X-API-Key，且只允许 https。
//

#import <Foundation/Foundation.h>

#import "LegacyNetworkKit.h"
#import "MHConfig.h"

extern NSString *const MHUserAgent;
extern NSString *const MHAPIErrorDomain;

typedef NS_ENUM(NSInteger, MHAPIErrorCode) {
	MHAPIErrorCodeNotConfigured = 100,
	MHAPIErrorCodeInsecureURL,
	MHAPIErrorCodeBadJSON,
	MHAPIErrorCodeUnauthorized,
	MHAPIErrorCodeNotFound,
	MHAPIErrorCodeServerBusy,
	MHAPIErrorCodeConflict
};

// json 为 nil 表示该响应没有可解析的 JSON（例如 304）。
typedef void (^MHJSONBlock)(NSDictionary *json, NSError *error);
typedef void (^MHBriefingBlock)(NSDictionary *json, NSString *etag, BOOL notModified, NSError *error);
typedef void (^LNKResponseDataBlock)(LNKResponse *resp, NSData *data, NSError *error);

@interface MHAPI : NSObject

+ (instancetype)shared;

// 默认取 [MHConfig shared]。
@property (nonatomic, strong) MHConfig *config;

// --- 连通性 ---
- (LNKTask *)fetchHealth:(MHJSONBlock)completion;

// --- 早报 ---
// 传入上次的 ETag 可协商命中 304；命中时 json 为 nil、notModified 为 YES。
- (LNKTask *)fetchLatestBriefingWithETag:(NSString *)etag completion:(MHBriefingBlock)completion;
- (LNKTask *)fetchBriefingForDate:(NSString *)date
                       withETag:(NSString *)etag
                     completion:(MHBriefingBlock)completion;
- (LNKTask *)fetchArchiveWithinDays:(NSInteger)days completion:(MHJSONBlock)completion;

// --- 音频（断点续传）---
// offset > 0 时 LNKClient 发 Range: bytes=offset-，206 追加写 / 200 从头覆盖。
// 服务器对越界 Range 回 416，因此调用方必须先用本地文件大小夹住 offset。
- (LNKTask *)downloadAudioForDate:(NSString *)date
                           toPath:(NSString *)path
                       resumeFrom:(long long)offset
                         progress:(LNKProgressBlock)progress
                       completion:(void (^)(NSString *savedPath, NSError *error))completion;

// 同上，但 URL 追加 ?v=<sha256 前 8 位> 破边缘缓存。
// 实测同一 URL 会被缓存住旧内容，导致下载文件与元信息的 sha256/size 不符。
- (LNKTask *)downloadAudioForDate:(NSString *)date
                           toPath:(NSString *)path
                       resumeFrom:(long long)offset
                          version:(NSString *)version
                         progress:(LNKProgressBlock)progress
                       completion:(void (^)(NSString *savedPath, NSError *error))completion;

// 本地文件 sha256（小写十六进制）。用于校验下载完整性。
+ (NSString *)sha256OfFileAtPath:(NSString *)path;
+ (long long)fileSizeAtPath:(NSString *)path;

// --- 重生成 ---
- (LNKTask *)triggerRebuildForDate:(NSString *)date completion:(MHJSONBlock)completion;
- (LNKTask *)fetchRebuildStatus:(MHJSONBlock)completion;

// --- 监控 ---
- (LNKTask *)fetchMonitorStatus:(MHJSONBlock)completion;

// --- 服务状态（5 个内容服务组件 + issues）---
- (LNKTask *)fetchServiceStatus:(MHJSONBlock)completion;

// --- Feeds（Phase 1/2 多源）---
- (LNKTask *)fetchFeedSources:(MHJSONBlock)completion;
// entries + 分页；etag 命中 304 时 json=nil、notModified=YES。
- (LNKTask *)fetchFeedEpisodesForSource:(NSString *)sourceId
                                  limit:(NSInteger)limit
                                 offset:(NSInteger)offset
                                   etag:(NSString *)etag
                             completion:(MHBriefingBlock)completion;
// 详情。默认**不传 include_segments=1**（契约要求）。
- (LNKTask *)fetchFeedEpisodeWithId:(NSString *)episodeId
                    includeSegments:(BOOL)includeSegments
                         completion:(MHJSONBlock)completion;
- (LNKTask *)downloadFeedAudio:(NSString *)episodeId
                        toPath:(NSString *)path
                    resumeFrom:(long long)offset
                       version:(NSString *)version
                      progress:(LNKProgressBlock)progress
                    completion:(void (^)(NSString *savedPath, NSError *error))completion;

// 4 个写接口之三：sync / ingest（Bearer 鉴权，202/400/409）。
- (LNKTask *)triggerFeedsSync:(MHJSONBlock)completion;
- (LNKTask *)fetchFeedsSyncStatus:(MHJSONBlock)completion;
- (LNKTask *)ingestFeedWithURL:(NSString *)url completion:(MHJSONBlock)completion;

// --- 云端设置（GET/PATCH /api/v1/settings）---
- (LNKTask *)fetchSettings:(MHJSONBlock)completion;
- (LNKTask *)patchSettings:(NSDictionary *)patch completion:(MHJSONBlock)completion;
- (LNKTask *)searchCities:(NSString *)query completion:(MHJSONBlock)completion;

// 供界面显示的统一错误文案（含 401 的「API Key 无效」提示）。
+ (NSString *)messageForError:(NSError *)error;

@end
