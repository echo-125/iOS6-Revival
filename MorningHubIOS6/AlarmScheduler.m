#import "AlarmScheduler.h"

#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"

NSString *const MHAlarmDidFireNotification = @"MHAlarmDidFire";

static NSString *const kAlarmPlanPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.plist";

@interface AlarmScheduler ()
@property (nonatomic, strong) NSTimer *watcherTimer;
@property (nonatomic, strong) NSTimer *preloadTimer;
@property (nonatomic, strong) NSDate *lastFiredDate;
@property (nonatomic, assign) BOOL preloadedForToday;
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
		MHLog(@"alarm 没有任何匹配的重复日，跳过通知注册");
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
	note.soundName = @"alarm.caf";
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

	NSDate *next = [config nextFireDateFrom:[NSDate date]];
	if (next != nil)
		plan[@"nextFireAt"] = @([next timeIntervalSince1970]);

	NSString *dir = [kAlarmPlanPath stringByDeletingLastPathComponent];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
		withIntermediateDirectories:YES attributes:nil error:NULL];
	BOOL ok = [plan writeToFile:kAlarmPlanPath atomically:YES];
	MHLog(@"alarm.plist 已写入: %d (%@)", (int)ok, kAlarmPlanPath);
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

	// 同一分钟内只触发一次：靠时间差判断，不依赖 SDK 里那几个 isDate: 便利方法的签名。
	if (_lastFiredDate != nil &&
		fabs([_lastFiredDate timeIntervalSinceDate:now]) < 120.0)
		return;

	_lastFiredDate = now;
	MHLog(@"alarm 到点触发（前台）");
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
	if (!config.enabled || _preloadedForToday)
		return;

	NSDate *next = [config nextFireDateFrom:[NSDate date]];
	if (next == nil)
		return;

	NSTimeInterval untilFire = [next timeIntervalSinceDate:[NSDate date]];
	if (untilFire > 15 * 60.0 || untilFire < 0)
		return;

	MHBriefing *briefing = [MHDataStore shared].briefing;
	if (briefing.audio == nil || [briefing.date length] == 0)
		return;

	if ([[MHAudioCache shared] isCachedForDate:briefing.date]) {
		_preloadedForToday = YES;
		return;
	}

	MHLog(@"闹钟前 15 分钟，静默预下载 %@ 音频", briefing.date);
	_preloadedForToday = YES;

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
