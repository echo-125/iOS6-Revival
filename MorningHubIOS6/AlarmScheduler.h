//
// AlarmScheduler.h —— 闹钟的三层可靠机制（层 1 / 层 3；层 2 属 P3）。
//
// 层 1：App 在前台时由 BedsideViewController / 定时器直接到点播报。
// 层 3：每次保存闹钟同步注册 UILocalNotification，作为极端情况下的兜底。
// 层 2（P3）：把计划写进 alarm.plist，交给越狱 mh_alarmd 在锁屏状态播放。
//

#import <Foundation/Foundation.h>

#import "MHConfig.h"

extern NSString *const MHAlarmDidFireNotification;

@interface AlarmScheduler : NSObject

+ (instancetype)shared;

// 根据配置注册/清除 UILocalNotification，并写 alarm.plist（给 P3 的 helper 用）。
- (void)scheduleNotificationsForConfig:(MHAlarmConfig *)config;
- (void)cancelAllNotifications;

// 层 1：前台定时检查。App 在前台时会自己到点播报。
- (void)startForegroundWatcher;
- (void)stopForegroundWatcher;

// 闹钟到点前 15 分钟预拉取当日音频（静默）。
- (void)startPreloadWatcher;

// 下一次触发时刻（供界面展示）。
- (NSDate *)nextFireDate;

@end
