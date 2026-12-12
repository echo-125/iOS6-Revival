#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, LMAlarmSourceType) {
	LMAlarmSourceDaily        = 0,
	LMAlarmSourcePersonalFM   = 1,
	LMAlarmSourceIntelligence = 2,
	LMAlarmSourcePlaylist     = 3,
	LMAlarmSourceLocal        = 4,
};

extern NSString *const kLMAlarmDidStartPlaybackNotification;

// RTC alarm: UILocalNotification scheduling + configurable source + fallback chain.
@interface LMAlarmManager : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) NSInteger alarmMinutes;
@property (nonatomic, readonly) BOOL repeatDaily;
@property (nonatomic, readonly) LMAlarmSourceType sourceType;
@property (nonatomic, readonly, copy) NSString *playlistId;
@property (nonatomic, readonly, copy) NSString *sourceName;
@property (nonatomic, readonly) BOOL isPreviewRinging;
@property (nonatomic, copy) NSString *lastSource; // 每日推荐/私人 FM/心动模式/歌单/本地缓存/异步扫描/铃声降级
@property (nonatomic, readonly) NSInteger triggerCount;

- (void)scheduleWithMinutes:(NSInteger)minutes repeatDaily:(BOOL)repeat;
- (void)setRepeatDaily:(BOOL)repeat;
- (void)setAlarmSourceType:(LMAlarmSourceType)type
				playlistId:(NSString *)playlistId
				sourceName:(NSString *)sourceName;
- (NSString *)sourceDisplayName;
- (void)cancel;
- (void)handleAlarmTrigger; // called from lmone://alarm / local notification
- (void)previewFallbackRing;
- (void)stopFallbackRing;
// Clears the 30s debounce (used by automated suites / manual retrigger).
- (void)resetTriggerDebounce;

#ifdef LM_ENABLE_AUTOTEST
@property (nonatomic, assign) BOOL debugForceDailyFailure;
@property (nonatomic, assign) BOOL debugForceLocalFailure;
#endif

@end
