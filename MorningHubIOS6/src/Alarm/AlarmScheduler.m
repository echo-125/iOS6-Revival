#import "AlarmScheduler.h"

#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHPlaylistStore.h"

#include <sys/stat.h>
#include <sys/wait.h>
#include <signal.h>
#include <unistd.h>
#include <errno.h>

NSString *const MHAlarmDidFireNotification = @"MHAlarmDidFire";

static NSString *const kAlarmPlanPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.plist";
// P3：launchd 的 WatchPaths 监听这个文件，App 写完它 mh_sync 就会被拉起。
static NSString *const kSyncTriggerPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.sync";
// P3：记录最近一次「已经被谁播过」，用于 mh_alarmd 与前台/床头的防双响。
static NSString *const kFiredPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm_fired.plist";
static NSString *const kAlarmdPidPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.pid";

@interface AlarmScheduler ()
@property (nonatomic, strong) NSTimer *watcherTimer;
@property (nonatomic, strong) NSTimer *preloadTimer;
@property (nonatomic, copy) NSString *lastFiredStamp;
@property (nonatomic, copy) NSString *preloadedDateKey;
@end

@implementation AlarmScheduler

static AlarmScheduler *gShared = nil;

+ (instancetype)shared
{
	@synchronized([AlarmScheduler class]) {
		if (gShared == nil)
			gShared = [[AlarmScheduler alloc] init];
		return gShared;
	}
}

#pragma mark - 层 3：UILocalNotification

- (void)cancelAllNotifications
{
	[[UIApplication sharedApplication] cancelAllLocalNotifications];
}

- (void)scheduleNotificationsForConfig:(MHAlarmConfig *)config
{
	[self cancelAllNotifications];

	if (!config.enabled) {
		MHLog(@"alarm 已关闭，清除所有本地通知");
		[self writeAlarmPlanForConfig:config];
		return;
	}

	NSDate *nextFire = [config nextFireDateFrom:[NSDate date]];
	if (nextFire == nil) {
		MHLog(@"alarm 没有任何匹配的重复日，跳过通知注册并同步配置");
		[self writeAlarmPlanForConfig:config];
		return;
	}

	// 每次都只注册「下一次」那一条。iOS 6 上重复通知的 repeatInterval
	// 只能表达单一周期，覆盖不了「工作日/自定义星期」，所以按最近一次注册，
	// App 每次启动/保存时滚动更新。
	UILocalNotification *note = [[UILocalNotification alloc] init];
	note.fireDate = nextFire;
	note.timeZone = [NSTimeZone localTimeZone];
	note.alertBody = @"早报时间到了，点开收听今天的早报。";
	note.alertAction = @"收听";
	note.soundName = @"alarm_chime.caf";
	note.applicationIconBadgeNumber = 0;
	note.repeatInterval = 0;

	[[UIApplication sharedApplication] scheduleLocalNotification:note];
	MHLog(@"alarm 已注册本地通知: %@", nextFire);

	[self writeAlarmPlanForConfig:config];
}

// P3 的 mh_alarmd 会读这个文件；现在先按契约写出来，保证后续不用改 App。
- (void)writeAlarmPlanForConfig:(MHAlarmConfig *)config
{
	NSMutableDictionary *plan = [NSMutableDictionary dictionary];
	plan[@"enabled"] = @(config.enabled);
	plan[@"hour"] = @(config.hour);
	plan[@"minute"] = @(config.minute);
	plan[@"weekdays"] = config.weekdays ?: @[];
	plan[@"fadeIn"] = @(config.fadeIn);
	plan[@"updatedAt"] = @([[NSDate date] timeIntervalSince1970]);
	// 闹钟连播队列（mh_alarmd --prefetch/--fire 按此顺序取源）。
	plan[@"alarmPlaylist"] = [[MHPlaylistStore shared] alarmPlaylistDictionary];

	NSDate *next = [config nextFireDateFrom:[NSDate date]];
	if (next != nil)
		plan[@"nextFireAt"] = @([next timeIntervalSince1970]);

	NSString *dir = [kAlarmPlanPath stringByDeletingLastPathComponent];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
		withIntermediateDirectories:YES attributes:nil error:NULL];
	BOOL ok = [plan writeToFile:kAlarmPlanPath atomically:YES];
	MHLog(@"alarm.plist 已写入: %d (%@)", (int)ok, kAlarmPlanPath);

	// P3：通知 launchd 重新生成定时任务。
	// 写完 alarm.plist 必须再写一次 alarm.sync，WatchPaths 才会触发 mh_sync。
	// 顺序不能反：先 plist 后 trigger，否则 mh_sync 可能读到旧配置。
	if (ok)
		[self triggerLaunchdSync];
}

#pragma mark - P3：launchd 同步触发

// 写 alarm.sync 让 launchd 的 WatchPaths 触发 mh_sync。
//
// **必须用 atomically:NO（原地覆写）**。
// launchd 的 WatchPaths 是基于 kqueue 的 EVFILT_VNODE，它监听的是**那个 inode**。
// atomically:YES 走的是「写临时文件 + rename」，rename 之后路径指向了**新的 inode**，
// 而被监听的老 inode 已经消失 —— launchd 收不到事件，mh_sync 就不会被拉起。
// 真机实测：原子写入时触发率约 1/3，原地覆写稳定 100%。
//
// 内容每次写当前时间戳，保证一定有 WRITE 事件（大小也可能变）。
- (void)triggerLaunchdSync
{
	NSString *stamp = [NSString stringWithFormat:@"%.0f\n",
		[[NSDate date] timeIntervalSince1970]];

	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath:[kSyncTriggerPath stringByDeletingLastPathComponent]
		withIntermediateDirectories:YES attributes:nil error:NULL];

	NSError *error = nil;
	BOOL ok = [stamp writeToFile:kSyncTriggerPath atomically:NO
		encoding:NSUTF8StringEncoding error:&error];

	// 让 mobile 与 root 都能写这个触发文件（App 与 launchd 两侧都会碰它）。
	chmod([kSyncTriggerPath fileSystemRepresentation], 0666);

	if (ok) {
		MHLog(@"alarm.sync 已写入（原地覆写，触发 mh_sync）: %@", kSyncTriggerPath);
	} else {
		MHLog(@"alarm.sync 写入失败: %@", [error localizedDescription]);
	}
}

#pragma mark - P3：防双响标记

// 前台/床头模式真的开始播报时调用，写当前分钟戳。
// mh_alarmd --fire 会先读这个文件，同一分钟内就不再重复响。
- (void)markFiredNow
{
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm"];
	NSString *stamp = [df stringFromDate:[NSDate date]];

	NSDictionary *d = @{@"firedAt": stamp};
	[[NSFileManager defaultManager] createDirectoryAtPath:
		[kFiredPath stringByDeletingLastPathComponent]
		withIntermediateDirectories:YES attributes:nil error:NULL];
	[d writeToFile:kFiredPath atomically:YES];
	MHLog(@"防双响标记已写入: %@", stamp);
}

#pragma mark - P3：检测后台播报进程

// 读 alarmd.pid 并判断进程是否存活。
// 同时校验文件年龄（超过 2 小时视为异常残留），降低 PID 复用误判风险。
- (pid_t)runningAlarmdPid
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSDictionary *attrs = [fm attributesOfItemAtPath:kAlarmdPidPath error:NULL];
	NSDate *mtime = attrs[NSFileModificationDate];
	if (mtime != nil && fabs([mtime timeIntervalSinceNow]) > 7200.0) {
		[fm removeItemAtPath:kAlarmdPidPath error:NULL];
		return 0;
	}

	NSString *s = [NSString stringWithContentsOfFile:kAlarmdPidPath
		encoding:NSUTF8StringEncoding error:NULL];
	if ([s length] == 0)
		return 0;

	pid_t pid = (pid_t)[[s stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]] intValue];
	if (pid <= 0)
		return 0;
	// 若曾作为子进程拉起，先非阻塞回收避免僵尸进程让 kill(pid,0) 误判存活。
	waitpid(pid, NULL, WNOHANG);
	if (kill(pid, 0) == 0)
		return pid;
	if (errno == ESRCH)
		[fm removeItemAtPath:kAlarmdPidPath error:NULL];
	return 0;
}

// 向前台播报进程发 SIGTERM 让它干净退出。
- (BOOL)stopBackgroundAlarmd
{
	pid_t pid = [self runningAlarmdPid];
	if (pid <= 0) {
		[[NSFileManager defaultManager] removeItemAtPath:kAlarmdPidPath error:NULL];
		return NO;
	}
	MHLog(@"向后台播报进程 pid=%d 发送 SIGTERM", (int)pid);
	kill(pid, SIGTERM);

	// 最多等 2 秒确认退出，再清 pid 文件。
	for (int i = 0; i < 20; i++) {
		usleep(100 * 1000);
		waitpid(pid, NULL, WNOHANG);
		if (kill(pid, 0) != 0)
			break;
	}
	[[NSFileManager defaultManager] removeItemAtPath:kAlarmdPidPath error:NULL];
	return YES;
}

#pragma mark - 层 1：前台定时检查

- (void)startForegroundWatcher
{
	[self stopForegroundWatcher];
	if (![MHConfig shared].alarmConfig.enabled)
		return;

	// 20 秒一次。iOS 6 的 NSTimer 在 App 挂起时不走，所以这只覆盖前台场景，
	// 锁屏/后台由层 2（P3）和层 3（本地通知）兜底。
	_watcherTimer = [NSTimer scheduledTimerWithTimeInterval:20.0 target:self
		selector:@selector(watcherTick:) userInfo:nil repeats:YES];
	MHLog(@"alarm 前台监视器已启动");
}

- (void)stopForegroundWatcher
{
	if (_watcherTimer != nil) {
		[_watcherTimer invalidate];
		_watcherTimer = nil;
	}
}

- (void)watcherTick:(NSTimer *)timer
{
	MHAlarmConfig *config = [MHConfig shared].alarmConfig;
	if (!config.enabled) {
		[self stopForegroundWatcher];
		return;
	}

	NSDate *now = [NSDate date];
	NSDateComponents *c = [[NSCalendar currentCalendar] components:
		(NSHourCalendarUnit | NSMinuteCalendarUnit | NSWeekdayCalendarUnit) fromDate:now];

	NSInteger weekdayIndex = c.weekday - 1;
	if (![config.weekdays containsObject:@(weekdayIndex)])
		return;

	// 只在「整分那一分钟内」触发，避免同一分钟重复播报。
	if (c.hour != config.hour || c.minute != config.minute)
		return;

	// 同一分钟内只触发一次：用分钟戳比对，既防双响又不阻塞下一分钟的新闹钟。
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm"];
	NSString *stamp = [df stringFromDate:now];
	if (_lastFiredStamp != nil && [_lastFiredStamp isEqualToString:stamp])
		return;

	_lastFiredStamp = stamp;
	MHLog(@"alarm 到点触发（前台）");

	// P3：先写防双响标记，再发通知。
	// 顺序很重要——床头模式的 playAlarmAudio 会在通知回调里立刻开始播放，
	// 而 launchd 的 mh_alarmd 可能在同一秒被拉起。标记必须先落盘，
	// 否则两边都读到「还没响过」，就会双响。
	[self markFiredNow];

	[[NSNotificationCenter defaultCenter] postNotificationName:MHAlarmDidFireNotification
		object:self];
}

#pragma mark - 预拉取

- (void)startPreloadWatcher
{
	if (_preloadTimer != nil)
		return;

	// 5 分钟粒度检查一次「距闹钟是否 ≤15 分钟」，是则静默预下载。
	_preloadTimer = [NSTimer scheduledTimerWithTimeInterval:300.0 target:self
		selector:@selector(preloadTick:) userInfo:nil repeats:YES];
	[self preloadTick:_preloadTimer];
}

- (void)preloadTick:(NSTimer *)timer
{
	MHAlarmConfig *config = [MHConfig shared].alarmConfig;
	if (!config.enabled)
		return;

	NSDate *now = [NSDate date];
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd"];
	NSString *todayKey = [df stringFromDate:now];
	if ([_preloadedDateKey isEqualToString:todayKey])
		return;

	NSDate *next = [config nextFireDateFrom:now];
	if (next == nil)
		return;

	NSTimeInterval untilFire = [next timeIntervalSinceDate:now];
	if (untilFire > 15 * 60.0 || untilFire < 0)
		return;

	MHBriefing *briefing = [MHDataStore shared].briefing;
	if (briefing.audio == nil || [briefing.date length] == 0)
		return;

	if ([[MHAudioCache shared] isCachedForDate:briefing.date]) {
		_preloadedDateKey = todayKey;
		return;
	}

	MHLog(@"闹钟前 15 分钟，静默预下载 %@ 音频", briefing.date);
	_preloadedDateKey = todayKey;

	[[MHAudioCache shared] ensureAudioForDate:briefing.date meta:briefing.audio
		progress:nil
		completion:^(NSString *path, NSError *error) {
			if (error != nil)
				MHLog(@"闹钟预下载失败: %@", [MHAPI messageForError:error]);
			else
				MHLog(@"闹钟预下载完成: %@", path);
		}];
}

- (NSDate *)nextFireDate
{
	return [[MHConfig shared].alarmConfig nextFireDateFrom:[NSDate date]];
}

@end
