//
// MHPlaylistStore.h —— 首页 / 闹钟两套「多源连播队列」的唯一真源。
//
// 统一音频源 ID：
//   @"briefing"      每日科技早报
//   @"feed:<source>" 某个 B 站订阅源的最新一期（含 feed:manual）
//
// 持久化到 /var/mobile/Library/Application Support/MorningHub/playlists.plist，
// 并把 alarmPlaylist 交给 AlarmScheduler 写进 alarm.plist 供 mh_alarmd 读取。
//
// 增量发现规则：briefing 永远在首位；/feeds/sources 出现新源时自动追加到两套队列末尾，
// 但**绝不覆盖用户既有排序与开关**（用户改过的顺序和禁用项必须原样保留）。
//

#import <Foundation/Foundation.h>

#import "MHModels.h"

extern NSString *const MHPlaylistDidChangeNotification;
extern NSString *const MHBriefingSourceId;          // @"briefing"
extern NSString *const MHPlaylistPath;

// 队列里的一项（对应一个音频源）。
@interface MHQueueItem : NSObject
@property (nonatomic, copy)   NSString *sourceId;     // @"briefing" 或 @"feed:<id>"
@property (nonatomic, copy)   NSString *title;        // 源展示名
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) NSInteger durationSec;  // 最新一期时长（展示用）
@property (nonatomic, copy)   NSString *latestTitle;  // 最新一期标题（展示用）

+ (instancetype)itemWithDictionary:(NSDictionary *)dict;
- (NSDictionary *)dictionaryRepresentation;
- (BOOL)isBriefing;
@end

@interface MHPlaylistStore : NSObject

+ (instancetype)shared;

// 完整顺序（含禁用项），按用户自定义顺序。
@property (nonatomic, readonly) NSArray *homePlaylist;    // MHQueueItem
@property (nonatomic, readonly) NSArray *alarmPlaylist;   // MHQueueItem

// 增量发现：briefing 首位，新 feed 追加。只补缺，不动既有顺序/开关。
// briefingDate/duration 用于刷新首页 briefing 项的展示元信息。
- (void)syncWithSources:(NSArray *)sources
           briefingDate:(NSString *)date
       briefingDuration:(NSInteger)durationSec;

// 编辑操作（保存立即落盘并发通知）。
- (void)setEnabled:(BOOL)enabled forSource:(NSString *)sourceId alarm:(BOOL)alarm;
- (void)moveSourceFrom:(NSInteger)from to:(NSInteger)to alarm:(BOOL)alarm;
- (void)setAlarmOrderFromHome;

// 已启用项，按顺序。
- (NSArray *)enabledItemsAlarm:(BOOL)alarm;
// 已启用项的源 ID 顺序（mh_alarmd 需要）。
- (NSArray *)enabledSourceIdsAlarm:(BOOL)alarm;

// 给 AlarmScheduler 用的 alarmPlaylist 字典数组（写进 alarm.plist）。
- (NSArray *)alarmPlaylistDictionary;

- (void)reload;
- (void)save;

@end
