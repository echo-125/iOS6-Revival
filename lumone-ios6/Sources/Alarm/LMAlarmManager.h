#import <Foundation/Foundation.h>

// RTC alarm: UILocalNotification scheduling + four-level fallback chain.
@interface LMAlarmManager : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL enabled;
@property (nonatomic, readonly) NSInteger alarmMinutes;
@property (nonatomic, readonly) BOOL repeatDaily;
@property (nonatomic, copy) NSString *lastSource; // 每日推荐/本地缓存/异步扫描/铃声降级
@property (nonatomic, readonly) NSInteger triggerCount;

- (void)scheduleWithMinutes:(NSInteger)minutes repeatDaily:(BOOL)repeat;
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