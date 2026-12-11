//
// mh_sync.m —— 把 alarm.plist 翻译成 LaunchDaemon 定时配置。
//
// 为什么要有这个可执行文件：
//   iOS 6 上没有任何「用户态定时器」能在锁屏/进程被杀后继续工作。
//   唯一可靠的方案是 launchd 的 StartCalendarInterval —— 它由系统内核态调度，
//   到点直接拉起我们的 mh_alarmd，与 App 是否在跑完全无关。
//
// 为什么是纯 Foundation、不用 shell 脚本：
//   设备上**没有** plutil / awk / python / sed。想解析 plist 只有两条路：
//   自己写 XML 解析，或者用 NSPropertyListSerialization。后者是系统自带的，
//   而且能正确处理整数、数组、布尔等类型，不会像正则那样被格式变化搞崩。
//
// 触发方式（两种都支持）：
//   1. launchd 的 WatchPaths 监听 alarm.sync 文件 → 无参数运行
//   2. 手动 `mh_sync --sync`
//
// 设计原则：**0 后台常驻、0 setuid**。本程序跑完立刻退出，
// 只写 plist 并调 launchctl，不驻留、不监听端口。
//

#import <Foundation/Foundation.h>

// posix_spawn 在 iOS SDK 里声明在 <spawn.h>，不包含就只有隐式声明（-Werror 会报错）。
// waitpid / WIFEXITED 需要 <sys/wait.h>。
#include <spawn.h>
#include <sys/wait.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>

// ---------------------------------------------------------------------------
// 路径常量（全部与 App 侧、mh_alarmd 保持一致，改一处必须改三处）
// ---------------------------------------------------------------------------
static NSString *const kAppSupportDir =
	@"/var/mobile/Library/Application Support/MorningHub";
static NSString *const kAlarmPlistPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.plist";
static NSString *const kSyncTriggerPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.sync";
static NSString *const kSyncLogPath = @"/var/mobile/MorningHubSync.log";

static NSString *const kLaunchDaemonsDir = @"/Library/LaunchDaemons";
static NSString *const kPrefetchPlistPath =
	@"/Library/LaunchDaemons/com.he2000.morninghub.prefetch.plist";
static NSString *const kAlarmPlistDaemonPath =
	@"/Library/LaunchDaemons/com.he2000.morninghub.alarm.plist";

static NSString *const kAlarmdBinaryPath =
	@"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd";

static NSString *const kPrefetchLabel = @"com.he2000.morninghub.prefetch";
static NSString *const kAlarmLabel = @"com.he2000.morninghub.alarm";

#pragma mark - 日志

static void MHSyncLog(NSString *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
	va_end(ap);

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
	NSString *line = [NSString stringWithFormat:@"%@ [mh_sync] %@\n",
		[df stringFromDate:[NSDate date]], msg];

	// 日志文件可能被 App(mobile) 或 launchd(root) 创建，两侧都要能写。
	const char *logPath = [kSyncLogPath fileSystemRepresentation];
	if (access(logPath, W_OK) != 0) {
		int fd = open(logPath, O_WRONLY | O_CREAT | O_APPEND, 0666);
		if (fd >= 0)
			close(fd);
		chmod(logPath, 0666);
	}

	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kSyncLogPath];
	if (fh != nil) {
		@try {
			[fh seekToEndOfFile];
			[fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
			[fh closeFile];
		} @catch (NSException *e) {
			// 写日志失败不影响主流程
		}
	}
}

#pragma mark - 子进程

// 用 posix_spawn 而不是 system()/NSTask：
//   * NSTask 在 iOS 上不可用（私有）；
//   * system() 会经过 /bin/sh，多一层 fork 且拿不到退出码。
// posix_spawn 直接 execve，能拿到真实退出状态，也不依赖 shell 存在。
static int MHRunCommand(NSString *launchPath, NSArray *args)
{
	const char *path = [launchPath fileSystemRepresentation];

	NSMutableArray *argvStrings = [NSMutableArray array];
	[argvStrings addObject:launchPath];
	for (NSString *a in args)
		[argvStrings addObject:a];

	int argc = (int)[argvStrings count];
	char **argv = calloc((size_t)argc + 1, sizeof(char *));
	for (int i = 0; i < argc; i++)
		argv[i] = strdup([argvStrings[i] fileSystemRepresentation]);
	argv[argc] = NULL;

	pid_t pid = 0;
	int rc = posix_spawn(&pid, path, NULL, NULL, argv, NULL);

	for (int i = 0; i < argc; i++)
		free(argv[i]);
	free(argv);

	if (rc != 0)
		return -1;

	int status = 0;
	if (waitpid(pid, &status, 0) < 0)
		return -1;
	if (WIFEXITED(status))
		return WEXITSTATUS(status);
	return -1;
}

static void MHLaunchctlUnload(NSString *plistPath)
{
	// 忽略未加载错误：第一次装的时候本来就没加载过，unload 会返回非 0。
	MHRunCommand(@"/bin/launchctl", @[@"unload", plistPath]);
}

static BOOL MHLaunchctlLoad(NSString *plistPath)
{
	int rc = MHRunCommand(@"/bin/launchctl", @[@"load", @"-w", plistPath]);
	return (rc == 0);
}

#pragma mark - plist 写盘 + 权限

static BOOL MHWritePlist(NSDictionary *dict, NSString *path)
{
	NSData *data = [NSPropertyListSerialization dataFromPropertyList:dict
		format:NSPropertyListXMLFormat_v1_0 errorDescription:NULL];
	if (data == nil)
		return NO;

	// 先写临时文件再 rename：launchd 的 WatchPaths 可能会在写入中途触发，
	// 半截 plist 会让它解析失败。
	NSString *tmp = [path stringByAppendingString:@".tmp"];
	if (![data writeToFile:tmp atomically:YES])
		return NO;

	NSFileManager *fm = [NSFileManager defaultManager];
	[fm removeItemAtPath:path error:NULL];
	if (![fm moveItemAtPath:tmp toPath:path error:NULL]) {
		[fm removeItemAtPath:tmp error:NULL];
		return NO;
	}

	// root:wheel 0644 —— launchd 对权限很挑，属主不对会拒绝加载。
	[fm setAttributes:@{NSFilePosixPermissions: @0644,
		NSFileOwnerAccountName: @"root",
		NSFileGroupOwnerAccountName: @"wheel"} ofItemAtPath:path error:NULL];

	return YES;
}

#pragma mark - 时间计算

// 把「星期 + 时:分」翻译成 launchd 的 StartCalendarInterval 字典。
//
// 跨午夜陷阱：T-15 分钟如果落到前一天（例如 00:05 的前 15 分钟是 23:50），
// 那么 prefetch 的星期必须**跟着一起退一天**，否则周一的闹钟会在周日不预下载。
// 本函数只负责「生成某一组 {hour,minute,weekday}」，退天的逻辑在调用方处理。
static NSDictionary *MHCalendarInterval(NSInteger hour, NSInteger minute, NSInteger weekday)
{
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	d[@"Hour"] = @(hour);
	d[@"Minute"] = @(minute);
	// weekday: 0=周日 … 6=周六（与 App 侧 MHAlarmConfig 一致）
	// launchd 的 Weekday: 0 和 7 都表示周日，这里直接用 0..6。
	if (weekday >= 0)
		d[@"Weekday"] = @(weekday);
	return d;
}

#pragma mark - 主流程

static void MHRemoveAlarmDaemons(void)
{
	NSFileManager *fm = [NSFileManager defaultManager];

	MHLaunchctlUnload(kAlarmPlistDaemonPath);
	MHLaunchctlUnload(kPrefetchPlistPath);

	[fm removeItemAtPath:kAlarmPlistDaemonPath error:NULL];
	[fm removeItemAtPath:kPrefetchPlistPath error:NULL];

	MHSyncLog(@"闹钟已关闭 → 已卸载并删除 alarm/prefetch 两个 LaunchDaemon");
}

static int MHSyncOnce(void)
{
	MHSyncLog(@"开始同步（触发文件 %@）", kSyncTriggerPath);

	NSFileManager *fm = [NSFileManager defaultManager];

	// 1) 读 alarm.plist
	NSDictionary *alarm = [NSDictionary dictionaryWithContentsOfFile:kAlarmPlistPath];
	if (![alarm isKindOfClass:[NSDictionary class]]) {
		MHSyncLog(@"alarm.plist 不存在或格式不对 → 按「未开启」处理");
		MHRemoveAlarmDaemons();
		return 0;
	}

	BOOL enabled = [alarm[@"enabled"] isKindOfClass:[NSNumber class]] ?
		[alarm[@"enabled"] boolValue] : NO;

	if (!enabled) {
		MHSyncLog(@"alarm.plist enabled=0");
		MHRemoveAlarmDaemons();
		return 0;
	}

	NSInteger hour = [alarm[@"hour"] isKindOfClass:[NSNumber class]] ?
		[alarm[@"hour"] integerValue] : 7;
	NSInteger minute = [alarm[@"minute"] isKindOfClass:[NSNumber class]] ?
		[alarm[@"minute"] integerValue] : 0;
	if (hour < 0 || hour > 23) hour = 7;
	if (minute < 0 || minute > 59) minute = 0;
	BOOL fadeIn = [alarm[@"fadeIn"] isKindOfClass:[NSNumber class]] ?
		[alarm[@"fadeIn"] boolValue] : YES;

	NSArray *weekdays = [alarm[@"weekdays"] isKindOfClass:[NSArray class]] ?
		alarm[@"weekdays"] : @[];
	if ([weekdays count] == 0) {
		MHSyncLog(@"alarm.plist weekdays 为空 → 视为未开启");
		MHRemoveAlarmDaemons();
		return 0;
	}

	// 2) 算 prefetch 时刻（T-15 分钟），处理跨午夜
	NSInteger fireMinuteOfDay = hour * 60 + minute;
	NSInteger preMinuteOfDay = fireMinuteOfDay - 15;
	NSInteger preDayShift = 0;          // 0 = 同一天，-1 = 前一天
	if (preMinuteOfDay < 0) {
		preMinuteOfDay += 24 * 60;
		preDayShift = -1;
	}
	NSInteger preHour = preMinuteOfDay / 60;
	NSInteger preMinute = preMinuteOfDay % 60;

	MHSyncLog(@"配置：%02ld:%02ld weekdays=%@ fadeIn=%d → prefetch %02ld:%02ld(shift %ld)",
		(long)hour, (long)minute,
		[weekdays componentsJoinedByString:@","], (int)fadeIn,
		(long)preHour, (long)preMinute, (long)preDayShift);

	// 3) 组装 StartCalendarInterval 数组（去重 + 类型校验）
	NSMutableArray *fireIntervals = [NSMutableArray array];
	NSMutableArray *prefetchIntervals = [NSMutableArray array];
	NSMutableSet *seenWeekdays = [NSMutableSet set];

	for (id wdObj in weekdays) {
		if (![wdObj isKindOfClass:[NSNumber class]] && ![wdObj isKindOfClass:[NSString class]])
			continue;
		NSInteger wd = [wdObj integerValue];
		if (wd < 0 || wd > 6 || [seenWeekdays containsObject:@(wd)])
			continue;
		[seenWeekdays addObject:@(wd)];

		[fireIntervals addObject:MHCalendarInterval(hour, minute, wd)];

		// 跨午夜时星期退一天；0(周日) 退到 6(周六)
		NSInteger preWd = wd;
		if (preDayShift < 0) {
			preWd = wd - 1;
			if (preWd < 0)
				preWd = 6;
		}
		[prefetchIntervals addObject:
			MHCalendarInterval(preHour, preMinute, preWd)];
	}

	if ([fireIntervals count] == 0) {
		MHSyncLog(@"没有任何有效星期 → 视为未开启");
		MHRemoveAlarmDaemons();
		return 0;
	}

	// 4) 生成两个 plist
	//    注意 UserName = mobile：mh_alarmd 要读 /var/mobile 下的音频缓存并播声音，
	//    以 root 跑反而会被 TCC 之类的机制拦住音频通路。
	NSDictionary *prefetchPlist = @{
		@"Label": kPrefetchLabel,
		@"ProgramArguments": @[kAlarmdBinaryPath, @"--prefetch"],
		@"UserName": @"mobile",
		@"StartCalendarInterval": prefetchIntervals,
		@"RunAtLoad": @NO,
		@"StandardOutPath": @"/var/mobile/MorningHubAlarmd.log",
		@"StandardErrorPath": @"/var/mobile/MorningHubAlarmd.log"
	};

	NSDictionary *alarmDaemonPlist = @{
		@"Label": kAlarmLabel,
		@"ProgramArguments": @[kAlarmdBinaryPath, @"--fire"],
		@"UserName": @"mobile",
		@"StartCalendarInterval": fireIntervals,
		@"RunAtLoad": @NO,
		@"StandardOutPath": @"/var/mobile/MorningHubAlarmd.log",
		@"StandardErrorPath": @"/var/mobile/MorningHubAlarmd.log"
	};

	[fm createDirectoryAtPath:kLaunchDaemonsDir
		withIntermediateDirectories:YES attributes:nil error:NULL];

	BOOL ok1 = MHWritePlist(prefetchPlist, kPrefetchPlistPath);
	BOOL ok2 = MHWritePlist(alarmDaemonPlist, kAlarmPlistDaemonPath);
	MHSyncLog(@"plist 写入 prefetch=%d alarm=%d", (int)ok1, (int)ok2);

	if (!ok1 || !ok2) {
		MHSyncLog(@"写 plist 失败，放弃加载");
		return 1;
	}

	// 5) 重新加载（先 unload 忽略错误，再 load -w）
	MHLaunchctlUnload(kPrefetchPlistPath);
	MHLaunchctlUnload(kAlarmPlistDaemonPath);

	BOOL l1 = MHLaunchctlLoad(kPrefetchPlistPath);
	BOOL l2 = MHLaunchctlLoad(kAlarmPlistDaemonPath);
	MHSyncLog(@"launchctl load prefetch=%d alarm=%d", (int)l1, (int)l2);

	return (l1 && l2) ? 0 : 1;
}

int main(int argc, const char *argv[])
{
	@autoreleasepool {
		// 支持 `--sync` 手动触发；无参数时（WatchPaths 拉起）同样执行一次。
		// 保留参数解析是为了将来扩展（比如 --dump），当前两者行为一致。
		BOOL manual = NO;
		for (int i = 1; i < argc; i++) {
			if (strcmp(argv[i], "--sync") == 0)
				manual = YES;
			else if (strcmp(argv[i], "--version") == 0) {
				printf("mh_sync 1.0 (MorningHubIOS6)\n");
				return 0;
			}
		}

		MHSyncLog(@"=== 启动 (%@) ===", manual ? @"手动 --sync" : @"WatchPaths 触发");

		int rc = MHSyncOnce();

		MHSyncLog(@"=== 结束 rc=%d ===", rc);
		return rc;
	}
}
