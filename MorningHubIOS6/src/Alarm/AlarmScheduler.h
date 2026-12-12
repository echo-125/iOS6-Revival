//
// AlarmScheduler.h —— 闹钟的三层可靠机制。
//
// 层 1：App 在前台时由 BedsideViewController / 定时器直接到点播报。
// 层 2：launchd 的 StartCalendarInterval 拉起 mh_alarmd --fire，
//        锁屏黑屏下由 AVAudioSessionCategoryPlayback 发声。
// 层 3：每次保存闹钟同步注册 UILocalNotification，靠系统 RTC 唤醒休眠设备
//        并弹锁屏横幅（提示音只有 2 秒，主体让给层 2）。
//
// 三层之间靠 alarm_fired.plist 的分钟戳防双响。
//

#import <Foundation/Foundation.h>

#import "MHConfig.h"

extern NSString *const MHAlarmDidFireNotification;

@interface AlarmScheduler : NSObject

+ (instancetype)shared;

// 根据配置注册/清除 UILocalNotification，写 alarm.plist，
// 并写 alarm.sync 触发 launchd 重新生成定时任务（P3）。
- (void)scheduleNotificationsForConfig:(MHAlarmConfig *)config;
- (void)cancelAllNotifications;

// 层 1：前台定时检查。App 在前台时会自己到点播报。
- (void)startForegroundWatcher;
- (void)stopForegroundWatcher;

// 闹钟到点前 15 分钟预拉取当日音频（静默）。
- (void)startPreloadWatcher;

// 下一次触发时刻（供界面展示）。
- (NSDate *)nextFireDate;

#pragma mark - P3：与 mh_alarmd 协同

// 写 alarm.sync 让 launchd 的 WatchPaths 触发 mh_sync。
// 每次保存/开关闹钟后自动调用，一般不需要手动调。
- (void)triggerLaunchdSync;

// 写 alarm_fired.plist 的当前分钟戳，用于防双响。
// 前台/床头模式真的开始播报时调用。
- (void)markFiredNow;

// 后台 mh_alarmd 是否正在播报（返回存活 pid，0 表示没有）。
- (pid_t)runningAlarmdPid;

// 停止后台播报进程（发 SIGTERM 并等它退出）。返回是否真的停了一个。
- (BOOL)stopBackgroundAlarmd;

@end
