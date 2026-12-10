//
// MHAudioCache.h —— 早报 MP3 的本地缓存。
//
// 要点：
//   * 路径 /var/mobile/Library/Caches/MorningHub/audio/{date}.mp3
//   * 断点续传用 LNKClient downloadRequest:toPath:resumeFrom:
//   * 完整性以「本地文件大小 == 服务器 Content-Length」为主判据，
//     sha256 作为二次校验（线上实测元信息里的 sha256/size 与真实文件不符，
//     因此元信息只用于展示，不参与判定）
//   * 只保留最近 2 份日期的音频（MHLocalCacheRetentionCount）：
//     启动时清一次，每次新音频下载完成后再清一次
//

#import <Foundation/Foundation.h>

#import "MHModels.h"

extern NSString *const MHAudioCacheStatusChangedNotification;

typedef void (^MHAudioCacheProgressBlock)(double fraction, long long received, long long expected);
typedef void (^MHAudioCacheCompletionBlock)(NSString *path, NSError *error);

@interface MHAudioCache : NSObject

+ (instancetype)shared;

// 该日期的本地音频路径（不论是否存在）。
- (NSString *)pathForDate:(NSString *)date;
- (BOOL)isCachedForDate:(NSString *)date;
- (long long)cachedSizeForDate:(NSString *)date;
// 是否已通过严格 sha256 校验（同一进程内缓存结果，避免反复算）。
- (BOOL)isVerifiedForDate:(NSString *)date;

// 状态标签文案：「已离线 1.2 MB」/「未缓存」/「下载中 42%」
- (NSString *)statusLabelForDate:(NSString *)date;

- (BOOL)isDownloadingForDate:(NSString *)date;
- (double)progressForDate:(NSString *)date;

// 确保本地有该日期的音频。
// 已有文件会先做严格校验（size + sha256），通过则直接复用；失败则删除重下。
// 下载后再次校验，不匹配则删除并报错（绝不把坏文件交给播放器）。
- (void)ensureAudioForDate:(NSString *)date
                      meta:(MHAudioMeta *)meta
                  progress:(MHAudioCacheProgressBlock)progress
                completion:(MHAudioCacheCompletionBlock)completion;

- (void)cancelDownloadForDate:(NSString *)date;

// 删除早于 days 天的音频（保留最近 N 天）。
- (NSInteger)pruneOlderThanDays:(NSInteger)days;
// 只保留最近 count 份按日期命名的音频（新的在前），返回删除数量。
// 这是当前 App 实际使用的策略：count = MHLocalCacheRetentionCount（2）。
- (NSInteger)pruneKeepingLatestCount:(NSInteger)count;
- (long long)totalCacheBytes;
- (NSInteger)cachedFileCount;

@end
