//
// MHFeedCache.h —— 订阅源单集 MP3 的本地缓存（与早报双缓存并行）。
//
// 路径 /var/mobile/Library/Caches/MorningHub/feeds_audio/{episode_id}.mp3，
// 下载走 GET /api/v1/feeds/audio/{episode_id}.mp3，Range 206 续传，
// URL 追加 ?v=<清洗后的 etag>，以 size_bytes 校验完整性。
//
// 受保护 LRU：永远保护 homePlaylist 与 alarmPlaylist 里「已启用源的最新一期」，
// 其余历史单集按 mtime 从旧到新清理，总容量上限 35 MB。
//

#import <Foundation/Foundation.h>

#import "MHModels.h"

extern NSString *const MHFeedCacheStatusChangedNotification;
extern NSString *const MHFeedAudioCacheDirectory;
#define MHFeedCacheMaxBytes (35LL * 1024 * 1024)

typedef void (^MHFeedCacheProgressBlock)(double fraction, long long received, long long expected);
typedef void (^MHFeedCacheCompletionBlock)(NSString *path, NSError *error);

@interface MHFeedCache : NSObject

+ (instancetype)shared;

- (NSString *)pathForEpisode:(NSString *)episodeId;
- (BOOL)isCachedForEpisode:(NSString *)episodeId;
- (long long)cachedSizeForEpisode:(NSString *)episodeId;
- (NSString *)statusLabelForEpisode:(NSString *)episodeId;
- (BOOL)isDownloadingForEpisode:(NSString *)episodeId;
- (double)progressForEpisode:(NSString *)episodeId;

// 确保 episode 音频在本地；已有且大小匹配则复用，否则下载并校验 size_bytes。
- (void)ensureAudioForEpisode:(NSString *)episodeId
                          meta:(MHFeedEpisode *)episode
                      progress:(MHFeedCacheProgressBlock)progress
                    completion:(MHFeedCacheCompletionBlock)completion;

- (void)cancelDownloadForEpisode:(NSString *)episodeId;
- (BOOL)removeAudioForEpisode:(NSString *)episodeId;

// 受保护 LRU：protectedIds 里的单集永不删；其余按 mtime 升序删到总容量 <= maxBytes。
- (NSInteger)pruneProtecting:(NSSet *)protectedIds maxBytes:(long long)maxBytes;

- (long long)totalCacheBytes;
- (NSInteger)cachedFileCount;

@end
