//
// mh_alarmd.m —— 锁屏/后台闹钟播报守护进程（一次性，播完即退）。
//
// 由 launchd 的 StartCalendarInterval 拉起，三个子命令：
//   --prefetch  闹钟前 15 分钟：预下载当日 MP3 + sha256 校验 + 清理旧缓存
//   --fire      闹钟整点：锁屏扬声器播报（含防双响、渐强、离线兜底）
//   --stop      停止正在播报的实例
//
// 为什么是「一次性进程」而不是常驻守护：
//   iOS 6 上常驻进程会被 jetsam 杀掉，而且白耗电。launchd 到点拉起、
//   播完自行退出，是最省资源也最可靠的做法。
//
// 为什么不用 UIKit：
//   本程序没有 UI，链接 UIKit 只会让二进制白白胖 1MB 并引入无关符号。
//   只需要 Foundation + AVFoundation + CoreMedia（AVAudioPlayer 依赖 CMTime）。
//
// 音频通路：
//   AVAudioSessionCategoryPlayback 让声音无视静音拨片，锁屏黑屏下也能出声。
//   这是 iOS 6 上唯一能让 CLI 在锁屏状态发声的类别。
//

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <signal.h>
#import <sys/stat.h>
#import <unistd.h>
#import <fcntl.h>

#import "LegacyNetworkKit.h"

// ---------------------------------------------------------------------------
// 路径常量（与 mh_sync / App 侧保持一致）
// ---------------------------------------------------------------------------
static NSString *const kAppSupportDir =
	@"/var/mobile/Library/Application Support/MorningHub";
static NSString *const kConfigPath =
	@"/var/mobile/Library/Application Support/MorningHub/config.plist";
static NSString *const kAlarmPlistPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.plist";
static NSString *const kFiredPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm_fired.plist";
static NSString *const kPidPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.pid";
static NSString *const kSyncTriggerPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.sync";
static NSString *const kAudioCacheDir =
	@"/var/mobile/Library/Caches/MorningHub/audio";
static NSString *const kAlarmdLogPath = @"/var/mobile/MorningHubAlarmd.log";
// 备用日志路径：主路径被 root 占住且 chmod 无效时退到这里。
// 放在 App Support 目录下（postinst 已 chown mobile），mobile 一定有写权限。
static NSString *const kAlarmdFallbackLogPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.log";

// **关键**：CLI 下 NSBundle mainBundle 指向的是可执行文件所在目录，
// 但更糟的情况是它指向 / 或某个不可预测的位置。CA bundle 路径必须写死。
static NSString *const kCABundlePath =
	@"/var/mobile/LegacyApps/MorningHubIOS6.app/ca-bundle.crt";

static NSString *const kFallbackChimePath =
	@"/var/mobile/LegacyApps/MorningHubIOS6.app/alarm_chime.caf";

static const NSTimeInterval kFireDelaySec = 2.5;
static const NSTimeInterval kQuickFetchTimeoutSec = 8.0;
static const NSTimeInterval kFadeInDurationSec = 20.0;

// ---------------------------------------------------------------------------
// 全局状态（信号处理里要用）
// ---------------------------------------------------------------------------
static AVAudioPlayer *gPlayer = nil;
static volatile sig_atomic_t gShouldStop = 0;

#pragma mark - 日志

static void MHDLog(NSString *fmt, ...)
{
	va_list ap;
	va_start(ap, fmt);
	NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
	va_end(ap);

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
	NSString *line = [NSString stringWithFormat:@"%@ [mh_alarmd] %@\n",
		[df stringFromDate:[NSDate date]], msg];

	// **权限陷阱**（真机踩过）：
	// launchd 的 StandardOutPath 会先把 /var/mobile/MorningHubAlarmd.log 创建出来，
	// 属主 root:wheel 0644。而本程序以 UserName=mobile 运行，打开会 EACCES ——
	// 日志全空，自测读不到「开始播放」，看起来像播放没起来，其实只是写不进日志。
	//
	// 三道保险：
	//   1. 先试主路径；能写就写
	//   2. 写不进就 chmod 0666 再试一次（postinst 里已预建为 0666，正常不会走到这）
	//   3. 还不行就退到 mobile 一定可写的备用路径
	static NSString *gLogPath = nil;
	if (gLogPath == nil)
		gLogPath = kAlarmdLogPath;

	const char *cpath = [gLogPath fileSystemRepresentation];
	if (access(cpath, W_OK) != 0) {
		int fd = open(cpath, O_WRONLY | O_CREAT | O_APPEND, 0666);
		if (fd >= 0)
			close(fd);
		chmod(cpath, 0666);

		if (access(cpath, W_OK) != 0) {
			// 主路径彻底不可写（root 拥有且 chmod 无效）→ 换备用路径
			gLogPath = kAlarmdFallbackLogPath;
			const char *c2 = [gLogPath fileSystemRepresentation];
			int fd2 = open(c2, O_WRONLY | O_CREAT | O_APPEND, 0666);
			if (fd2 >= 0)
				close(fd2);
			chmod(c2, 0666);
		}
	}

	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:gLogPath];
	if (fh != nil) {
		@try {
			[fh seekToEndOfFile];
			[fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
			[fh closeFile];
		} @catch (NSException *e) {
			// 写日志失败绝不能影响播放
		}
	}

	// 同时打到 stdout，launchd 会把它收进 StandardOutPath。
	fputs([line UTF8String], stdout);
	fflush(stdout);
}

#pragma mark - 信号与 pid 文件

static void MHSignalHandler(int sig)
{
	(void)sig;
	gShouldStop = 1;

	// 信号处理函数里只能调 async-signal-safe 的东西。
	// AVAudioPlayer 的方法不是，所以这里只置标志 + 直接 unlink pid 文件，
	// 真正的停止交给主线程的轮询（见 MHWaitWhilePlaying）。
	unlink([kPidPath fileSystemRepresentation]);
	_exit(0);
}

static void MHInstallSignalHandlers(void)
{
	signal(SIGTERM, MHSignalHandler);
	signal(SIGINT, MHSignalHandler);
}

static void MHWritePidFile(void)
{
	NSString *pid = [NSString stringWithFormat:@"%d", (int)getpid()];
	[pid writeToFile:kPidPath atomically:YES
		encoding:NSUTF8StringEncoding error:NULL];
	chmod([kPidPath fileSystemRepresentation], 0644);
	chown([kPidPath fileSystemRepresentation], 501, 501);   // mobile:mobile
}

static void MHRemovePidFile(void)
{
	unlink([kPidPath fileSystemRepresentation]);
}

// 读 pid 文件并返回存活进程的 pid；没有或已死返回 0。
static pid_t MHReadLivePid(void)
{
	NSString *s = [NSString stringWithContentsOfFile:kPidPath
		encoding:NSUTF8StringEncoding error:NULL];
	if ([s length] == 0)
		return 0;

	pid_t pid = (pid_t)[[s stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]] intValue];
	if (pid <= 0)
		return 0;

	// kill(pid, 0) == 0 表示进程存在且我们有权限发信号。
	if (kill(pid, 0) == 0)
		return pid;
	return 0;
}

#pragma mark - 防双响

// alarm_fired.plist 记录最近一次「已经被谁播过」，格式 "YYYY-MM-DD HH:mm"。
// 前台/床头模式触发时会写它；本程序 --fire 时先读，同一分钟内就不再响。
static NSString *MHCurrentMinuteStamp(void)
{
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm"];
	return [df stringFromDate:[NSDate date]];
}

static NSString *MHReadFiredStamp(void)
{
	NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:kFiredPath];
	if (![d isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *s = d[@"firedAt"];
	return [s isKindOfClass:[NSString class]] ? s : nil;
}

static void MHWriteFiredStamp(NSString *stamp)
{
	NSDictionary *d = @{@"firedAt": stamp ?: MHCurrentMinuteStamp()};
	[[NSFileManager defaultManager] createDirectoryAtPath:kAppSupportDir
		withIntermediateDirectories:YES attributes:nil error:NULL];
	[d writeToFile:kFiredPath atomically:YES];
	chmod([kFiredPath fileSystemRepresentation], 0644);
	chown([kFiredPath fileSystemRepresentation], 501, 501);
}

#pragma mark - 配置读取

static NSDictionary *MHLoadPlist(NSString *path)
{
	NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:path];
	return [d isKindOfClass:[NSDictionary class]] ? d : nil;
}

static NSString *MHStringValue(NSDictionary *d, NSString *key, NSString *fallback)
{
	id v = d[key];
	return [v isKindOfClass:[NSString class]] ? v : fallback;
}

#pragma mark - 音频缓存

static NSString *MHAudioPathForDate(NSString *date)
{
	if ([date length] == 0)
		return nil;
	return [kAudioCacheDir stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", date]];
}

static long long MHFileSize(NSString *path)
{
	NSDictionary *attrs = [[NSFileManager defaultManager]
		attributesOfItemAtPath:path error:NULL];
	NSNumber *size = attrs[NSFileSize];
	return [size isKindOfClass:[NSNumber class]] ? [size longLongValue] : -1;
}

// 只保留最近 2 份按日期命名的 mp3（与 App 侧 MHLocalCacheRetentionCount 一致）。
static void MHPruneAudioCache(void)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:kAudioCacheDir error:NULL];
	if (names == nil)
		return;

	NSMutableArray *dates = [NSMutableArray array];
	for (NSString *n in names) {
		if (![n hasSuffix:@".mp3"])
			continue;
		NSString *d = [n stringByDeletingPathExtension];
		if ([d length] == 10)
			[dates addObject:d];
	}
	[dates sortUsingSelector:@selector(compare:)];

	NSInteger removed = 0;
	while ((NSInteger)[dates count] > 2) {
		NSString *oldest = dates[0];
		[fm removeItemAtPath:[kAudioCacheDir stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.mp3", oldest]] error:NULL];
		[dates removeObjectAtIndex:0];
		removed++;
	}
	if (removed > 0)
		MHDLog(@"缓存清理：删除 %ld 份旧音频", (long)removed);
}

#pragma mark - 网络（LegacyNetworkKit）

// CLI 下没有 AppDelegate 帮忙启动事件循环，必须自己 start。
static void MHStartNetwork(void)
{
	[[LNKClient sharedClient] start];
	[LNKClient sharedClient].caBundlePath = kCABundlePath;
	MHDLog(@"CA bundle: %@ (exists=%d)", kCABundlePath,
		(int)[[NSFileManager defaultManager] fileExistsAtPath:kCABundlePath]);
}

// 同步等待 run loop，直到 done 或超时。
static void MHPumpUntil(volatile BOOL *done, NSTimeInterval timeout)
{
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while (!*done && !gShouldStop &&
		[NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

// 拉 /api/v1/briefing/latest，返回解析后的 JSON。
static NSDictionary *MHFetchLatestBriefing(NSTimeInterval timeout)
{
	NSDictionary *config = MHLoadPlist(kConfigPath);
	NSString *baseURL = MHStringValue(config, @"baseURL", @"https://example.invalid");
	NSString *apiKey = MHStringValue(config, @"apiKey", @"");

	if ([baseURL hasSuffix:@"/"])
		baseURL = [baseURL substringToIndex:[baseURL length] - 1];

	NSString *urlString = [NSString stringWithFormat:@"%@/api/v1/briefing/latest", baseURL];
	LNKRequest *req = [LNKRequest requestWithURL:urlString];
	req.timeout = timeout;
	req.connectTimeout = 10;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = @"MorningHub-iOS6/1.0";
	headers[@"Accept"] = @"application/json";
	if ([apiKey length] > 0)
		headers[@"X-API-Key"] = apiKey;
	req.headers = headers;

	__block BOOL done = NO;
	__block NSDictionary *result = nil;

	[[LNKClient sharedClient] sendRequest:req
		completion:^(LNKResponse *resp, NSData *data, NSError *err) {
			if (err == nil && resp.statusCode == 200 && [data length] > 0) {
				id obj = [NSJSONSerialization JSONObjectWithData:data
					options:0 error:NULL];
				if ([obj isKindOfClass:[NSDictionary class]])
					result = (NSDictionary *)obj;
			} else if (err != nil) {
				MHDLog(@"拉取早报失败: %@", [err localizedDescription]);
			} else {
				MHDLog(@"拉取早报失败: HTTP %ld", (long)resp.statusCode);
			}
			done = YES;
		}];

	MHPumpUntil(&done, timeout + 2.0);
	return result;
}

// 下载 MP3 到缓存目录。
static BOOL MHDownloadAudio(NSString *date, NSString *sha256, NSTimeInterval timeout)
{
	NSDictionary *config = MHLoadPlist(kConfigPath);
	NSString *baseURL = MHStringValue(config, @"baseURL", @"https://example.invalid");
	NSString *apiKey = MHStringValue(config, @"apiKey", @"");
	if ([baseURL hasSuffix:@"/"])
		baseURL = [baseURL substringToIndex:[baseURL length] - 1];

	NSString *path = MHAudioPathForDate(date);
	[[NSFileManager defaultManager] createDirectoryAtPath:kAudioCacheDir
		withIntermediateDirectories:YES attributes:nil error:NULL];

	// ?v=<sha256 前 8 位> 破边缘缓存（与 App 侧一致，实测不加会拿到旧文件）
	NSString *urlString = [NSString stringWithFormat:
		@"%@/api/v1/briefing/audio/%@.mp3", baseURL, date];
	if ([sha256 length] >= 8)
		urlString = [urlString stringByAppendingFormat:@"?v=%@",
			[sha256 substringToIndex:8]];

	LNKRequest *req = [LNKRequest requestWithURL:urlString];
	req.timeout = timeout;
	req.connectTimeout = 10;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = @"MorningHub-iOS6/1.0";
	if ([apiKey length] > 0)
		headers[@"X-API-Key"] = apiKey;
	req.headers = headers;

	__block BOOL done = NO;
	__block BOOL ok = NO;

	[[LNKClient sharedClient] downloadRequest:req toPath:path resumeFrom:0
		progress:nil
		completion:^(NSString *savedPath, NSError *err) {
			if (err != nil) {
				MHDLog(@"下载失败: %@", [err localizedDescription]);
			} else {
				ok = YES;
			}
			done = YES;
		}];

	MHPumpUntil(&done, timeout + 2.0);

	if (!ok)
		return NO;

	long long size = MHFileSize(path);
	MHDLog(@"下载完成: %@ size=%lld", [path lastPathComponent], size);
	return (size > 0);
}

// 严格校验：大小 + sha256。
static BOOL MHVerifyAudio(NSString *date, NSString *expectedSHA, long long expectedSize)
{
	NSString *path = MHAudioPathForDate(date);
	long long actual = MHFileSize(path);
	if (actual <= 0) {
		MHDLog(@"校验失败：文件不存在");
		return NO;
	}

	// 服务端元信息的 size 与真实文件可能不符（实测过），所以 size 只做参考，
	// 有 sha256 就以 sha256 为准。
	if ([expectedSHA length] == 64) {
		NSData *data = [NSData dataWithContentsOfFile:path
			options:NSDataReadingMappedIfSafe error:NULL];
		if (data == nil)
			return NO;

		unsigned char digest[CC_SHA256_DIGEST_LENGTH];
		CC_SHA256([data bytes], (CC_LONG)[data length], digest);
		NSMutableString *hex = [NSMutableString string];
		for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++)
			[hex appendFormat:@"%02x", digest[i]];

		if (![hex isEqualToString:[expectedSHA lowercaseString]]) {
			MHDLog(@"校验失败：sha256 不符 本地=%.8s 期望=%.8s",
				[hex UTF8String], [expectedSHA UTF8String]);
			return NO;
		}
	}

	MHDLog(@"校验通过: %@ size=%lld", date, actual);
	return YES;
}

#pragma mark - 播放

static void MHConfigureAudioSession(void)
{
	NSError *err = nil;
	AVAudioSession *session = [AVAudioSession sharedInstance];
	// Playback：无视静音拨片，锁屏黑屏下也能出声。iOS 6 上这是唯一可用的类别。
	if (![session setCategory:AVAudioSessionCategoryPlayback error:&err])
		MHDLog(@"setCategory 失败: %@", [err localizedDescription]);
	if (![session setActive:YES error:&err])
		MHDLog(@"setActive 失败: %@", [err localizedDescription]);
}

static void MHDeactivateAudioSession(void)
{
	[[AVAudioSession sharedInstance] setActive:NO
		withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
}

static BOOL MHPlayFile(NSString *path, BOOL fadeIn)
{
	if ([path length] == 0 || MHFileSize(path) <= 0) {
		MHDLog(@"播放失败：文件不存在 %@", path);
		return NO;
	}

	NSError *err = nil;
	AVAudioPlayer *p = [[AVAudioPlayer alloc] initWithContentsOfURL:
		[NSURL fileURLWithPath:path] error:&err];
	if (p == nil) {
		MHDLog(@"AVAudioPlayer init 失败: %@", [err localizedDescription]);
		return NO;
	}

	p.enableRate = YES;
	p.rate = 1.0;
	[p prepareToPlay];

	// 渐强：从 0.15 线性升到 1.0，20 秒。
	if (fadeIn) {
		p.volume = 0.15f;
	} else {
		p.volume = 1.0f;
	}

	gPlayer = p;

	if (![p play]) {
		MHDLog(@"play 返回 NO");
		return NO;
	}

	MHDLog(@"开始播放: %@ duration=%.1fs fadeIn=%d",
		[path lastPathComponent], p.duration, (int)fadeIn);

	if (fadeIn)
		MHDLog(@"渐强模式：0.15 → 1.0，耗时 %.0f 秒", kFadeInDurationSec);

	return YES;
}

// 播放期间的主循环：负责渐强、响应信号、播完退出。
static void MHWaitWhilePlaying(void)
{
	if (gPlayer == nil)
		return;

	NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
	NSTimeInterval lastLog = 0;

	while (gPlayer != nil && !gShouldStop) {
		NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - start;

		// 渐强推进
		if (elapsed < kFadeInDurationSec && gPlayer.volume < 1.0f) {
			float v = 0.15f + (1.0f - 0.15f) * (float)(elapsed / kFadeInDurationSec);
			if (v > 1.0f) v = 1.0f;
			gPlayer.volume = v;
		}

		// 每 10 秒打一次进度，便于真机验收时从日志确认真的在响
		if (elapsed - lastLog >= 10.0) {
			lastLog = elapsed;
			MHDLog(@"播放中 %.0fs / %.0fs vol=%.2f",
				elapsed, gPlayer.duration, gPlayer.volume);
		}

		if (!gPlayer.playing) {
			MHDLog(@"播放结束");
			break;
		}

		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}
}

static void MHStopPlayback(void)
{
	if (gPlayer != nil) {
		[gPlayer stop];
		gPlayer = nil;
	}
	MHDeactivateAudioSession();
}

#pragma mark - 子命令：--prefetch

static int MHDoPrefetch(void)
{
	MHDLog(@"=== --prefetch 开始 ===");
	MHInstallSignalHandlers();
	MHStartNetwork();

	NSDictionary *json = MHFetchLatestBriefing(30.0);
	if (json == nil) {
		MHDLog(@"拉不到早报，预取放弃");
		return 1;
	}

	NSString *date = MHStringValue(json, @"date", nil);
	NSDictionary *audio = json[@"audio"];
	if (![audio isKindOfClass:[NSDictionary class]] || [date length] == 0) {
		MHDLog(@"今日无音频元信息（date=%@）", date ?: @"nil");
		return 1;
	}

	NSString *sha = MHStringValue(audio, @"sha256", nil);
	NSNumber *sizeNum = audio[@"size_bytes"];
	long long size = [sizeNum isKindOfClass:[NSNumber class]] ?
		[sizeNum longLongValue] : -1;

	MHDLog(@"今日 %@ audio sha=%.8s size=%lld", date,
		[sha length] >= 8 ? [sha UTF8String] : "-", size);

	// 已有且校验通过 → 直接完成
	if (MHVerifyAudio(date, sha, size)) {
		MHDLog(@"本地已缓存且校验通过，无需下载");
		MHPruneAudioCache();
		MHDLog(@"=== --prefetch 结束 rc=0 ===");
		return 0;
	}

	// 预下载放宽到 300s：真机 Wi-Fi 偶发拥塞时 1.2MB 也可能超过 2 分钟。
	if (!MHDownloadAudio(date, sha, 300.0)) {
		MHDLog(@"=== --prefetch 结束 rc=1（下载失败）===");
		return 1;
	}

	if (!MHVerifyAudio(date, sha, size)) {
		// 校验失败就删掉，避免下次拿坏文件去播。
		[[NSFileManager defaultManager] removeItemAtPath:
			MHAudioPathForDate(date) error:NULL];
		MHDLog(@"=== --prefetch 结束 rc=1（校验失败已删除）===");
		return 1;
	}

	MHPruneAudioCache();
	MHDLog(@"=== --prefetch 结束 rc=0 ===");
	return 0;
}

#pragma mark - 子命令：--fire

static int MHDoFire(BOOL noDelay)
{
	MHDLog(@"=== --fire 开始 ===");
	MHInstallSignalHandlers();

	// 1) 防双响
	NSString *now = MHCurrentMinuteStamp();
	NSString *last = MHReadFiredStamp();
	if ([last isEqualToString:now]) {
		MHDLog(@"防双响：本分钟(%@)已被触发过，跳过", now);
		MHDLog(@"=== --fire 结束 rc=0（跳过）===");
		return 0;
	}

	// 2) 结束可能残留的旧实例
	pid_t old = MHReadLivePid();
	if (old > 0 && old != getpid()) {
		MHDLog(@"发现旧实例 pid=%d，发 SIGTERM", (int)old);
		kill(old, SIGTERM);
		usleep(300 * 1000);
	}

	// 3) 写自己的 pid
	MHWritePidFile();
	MHDLog(@"pid 已写入: %d → %@", (int)getpid(), kPidPath);

	// 4) 等 2.5 秒，避开 UILocalNotification 的短提示音
	if (!noDelay) {
		MHDLog(@"等待 %.1f 秒，避开本地通知提示音", kFireDelaySec);
		NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + kFireDelaySec;
		while (!gShouldStop &&
			[NSDate timeIntervalSinceReferenceDate] < deadline) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
			}
		}
	} else {
		MHDLog(@"--no-delay：跳过等待");
	}

	if (gShouldStop) {
		MHRemovePidFile();
		return 0;
	}

	// 5) 找今日音频
	NSDictionary *alarm = MHLoadPlist(kAlarmPlistPath);
	BOOL fadeIn = [alarm[@"fadeIn"] isKindOfClass:[NSNumber class]] ?
		[alarm[@"fadeIn"] boolValue] : YES;

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd"];
	NSString *today = [df stringFromDate:[NSDate date]];

	NSString *audioPath = MHAudioPathForDate(today);
	BOOL hasAudio = (MHFileSize(audioPath) > 0);
	MHDLog(@"今日 %@ 音频缓存: %@ (%lld B)", today,
		hasAudio ? @"有" : @"无", MHFileSize(audioPath));

	MHConfigureAudioSession();

	BOOL playing = NO;

	if (hasAudio) {
		playing = MHPlayFile(audioPath, fadeIn);
	}

	// 6) 没缓存 → 尝试最多 8 秒快速拉取
	if (!playing) {
		MHDLog(@"本地无今日音频，尝试 %.0f 秒内快速拉取", kQuickFetchTimeoutSec);
		MHStartNetwork();

		NSDictionary *json = MHFetchLatestBriefing(kQuickFetchTimeoutSec);
		NSString *date = json ? MHStringValue(json, @"date", nil) : nil;
		NSDictionary *audio = json ? json[@"audio"] : nil;

		if ([date length] > 0 && [audio isKindOfClass:[NSDictionary class]]) {
			NSString *sha = MHStringValue(audio, @"sha256", nil);
			NSString *path = MHAudioPathForDate(date);

			if (MHDownloadAudio(date, sha, kQuickFetchTimeoutSec)) {
				MHDLog(@"快速拉取成功，开始播放");
				playing = MHPlayFile(path, fadeIn);
			}
		}
	}

	// 7) 兜底铃声：绝不漏响
	if (!playing) {
		MHDLog(@"音频不可用 → 回落到内置兜底铃声 %@", kFallbackChimePath);
		if (MHFileSize(kFallbackChimePath) > 0) {
			playing = MHPlayFile(kFallbackChimePath, NO);
			// 兜底铃声只有 2 秒，循环 15 次 ≈ 30 秒，确保能叫醒人
			if (playing) {
				NSInteger loops = 0;
				while (gPlayer != nil && !gShouldStop && loops < 15) {
					if (!gPlayer.playing) {
						[gPlayer setCurrentTime:0];
						[gPlayer play];
						loops++;
					}
					@autoreleasepool {
						[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
							beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
					}
				}
			}
		} else {
			MHDLog(@"兜底铃声也不存在，无法发声");
		}
	}

	if (playing && gPlayer != nil) {
		MHWriteFiredStamp(now);
		MHWaitWhilePlaying();
	}

	// 8) 收尾
	MHStopPlayback();
	MHRemovePidFile();
	MHDLog(@"=== --fire 结束 rc=0 ===");
	return 0;
}

#pragma mark - 子命令：--stop

static int MHDoStop(void)
{
	MHDLog(@"=== --stop 开始 ===");

	pid_t pid = MHReadLivePid();
	if (pid <= 0) {
		MHDLog(@"没有正在运行的实例（pid 文件不存在或进程已退出）");
		MHRemovePidFile();
		MHDLog(@"=== --stop 结束 rc=0 ===");
		return 0;
	}

	MHDLog(@"向 pid=%d 发送 SIGTERM", (int)pid);
	kill(pid, SIGTERM);

	// 最多等 2 秒确认退出
	BOOL exited = NO;
	for (int i = 0; i < 20; i++) {
		usleep(100 * 1000);
		if (kill(pid, 0) != 0) {
			exited = YES;
			break;
		}
	}

	MHDLog(@"进程%s退出", exited ? @"已" : @"未");
	MHRemovePidFile();
	MHDLog(@"=== --stop 结束 rc=0 ===");
	return 0;
}

#pragma mark - main

int main(int argc, const char *argv[])
{
	@autoreleasepool {
		BOOL prefetch = NO, fire = NO, stop = NO, noDelay = NO;

		for (int i = 1; i < argc; i++) {
			if (strcmp(argv[i], "--prefetch") == 0)
				prefetch = YES;
			else if (strcmp(argv[i], "--fire") == 0)
				fire = YES;
			else if (strcmp(argv[i], "--stop") == 0)
				stop = YES;
			else if (strcmp(argv[i], "--no-delay") == 0)
				noDelay = YES;
			else if (strcmp(argv[i], "--version") == 0) {
				printf("mh_alarmd 1.0 (MorningHubIOS6)\n");
				return 0;
			}
		}

		// 预建目录，避免第一次写日志/pid 失败
		[[NSFileManager defaultManager] createDirectoryAtPath:kAppSupportDir
			withIntermediateDirectories:YES attributes:nil error:NULL];
		[[NSFileManager defaultManager] createDirectoryAtPath:kAudioCacheDir
			withIntermediateDirectories:YES attributes:nil error:NULL];

		if (prefetch)
			return MHDoPrefetch();
		if (fire)
			return MHDoFire(noDelay);
		if (stop)
			return MHDoStop();

		printf("usage: mh_alarmd --prefetch | --fire [--no-delay] | --stop\n");
		return 1;
	}
}
