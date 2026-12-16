//
// mh_alarmd.m —— 锁屏/后台闹钟播报守护进程（一次性，播完即退）。
//
// 由 launchd 的 StartCalendarInterval 拉起，三个子命令：
//   --prefetch  闹钟前 15 分钟：按 alarmPlaylist 预下载全部启用源音频 + 写 alarm_resolved_queue.plist + 清理缓存
//   --fire      闹钟整点：锁屏扬声器按 alarmPlaylist 连播（防双响、首条渐强、单条失败跳过、离线兜底）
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
#import <errno.h>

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
static NSString *const kPlaylistsPath =
	@"/var/mobile/Library/Application Support/MorningHub/playlists.plist";
static NSString *const kResolvedQueuePath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist";
static NSString *const kFiredPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarm_fired.plist";
static NSString *const kPidPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.pid";
// v1.1：--prefetch 自己的存活标记。--fire 看到它还活着就先短暂等待，
// 避免设备深睡后 launchd 把 T-15 与 T-0 合并补跑时，--fire 读到过期的预解析队列。
static NSString *const kPrefetchPidPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd_prefetch.pid";
static NSString *const kAudioCacheDir =
	@"/var/mobile/Library/Caches/MorningHub/audio";
static NSString *const kFeedAudioCacheDir =
	@"/var/mobile/Library/Caches/MorningHub/feeds_audio";
static NSString *const kAlarmdLogPath = @"/var/mobile/MorningHubAlarmd.log";
static NSString *const kAlarmdFallbackLogPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.log";

static NSString *const kCABundlePath =
	@"/var/mobile/LegacyApps/MorningHubIOS6.app/ca-bundle.crt";

static NSString *const kFallbackChimePath =
	@"/var/mobile/LegacyApps/MorningHubIOS6.app/alarm_chime.caf";

static const NSTimeInterval kFireDelaySec = 2.5;
static const NSTimeInterval kQuickFetchTimeoutSec = 8.0;
static const NSTimeInterval kFadeInDurationSec = 20.0;
static const long long kFeedCacheMaxBytes = 35LL * 1024 * 1024;

// v1.1：--fire 抗 prefetch 延迟/缺失的时限参数
static const NSTimeInterval kPrefetchWaitMaxSec = 25.0;
static const NSTimeInterval kFeedResolveTimeoutSec = 15.0;
static const NSTimeInterval kPendingTrackWaitMaxSec = 12.0;
static const NSTimeInterval kResolvedQueueMaxAgeSec = 7200.0;

// ---------------------------------------------------------------------------
// 全局状态（信号处理只写 async-signal-safe 的 volatile sig_atomic_t）
// ---------------------------------------------------------------------------
static AVAudioPlayer *gPlayer = nil;
static volatile sig_atomic_t gShouldStop = 0;
static volatile BOOL gPlayerFinished = NO;
static volatile BOOL gAudioInterrupted = NO;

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

	fputs([line UTF8String], stdout);
	fflush(stdout);
}

#pragma mark - 信号与 pid 文件

// 严格 async-signal-safe：不调用任何 Objective-C 方法、不分配内存、不直接 _exit，
// 由主线程轮询（<=0.1s）退出后统一停播、释放 AVAudioSession、删除 alarmd.pid。
static void MHSignalHandler(int sig)
{
	(void)sig;
	gShouldStop = 1;
}

static void MHInstallSignalHandlers(void)
{
	struct sigaction sa;
	memset(&sa, 0, sizeof(sa));
	sa.sa_handler = MHSignalHandler;
	sigemptyset(&sa.sa_mask);
	sa.sa_flags = 0; // 不设 SA_RESTART，确保阻塞系统调用能及时感知中断
	sigaction(SIGTERM, &sa, NULL);
	sigaction(SIGINT, &sa, NULL);
}

static void MHWritePidToPath(NSString *path)
{
	NSString *pid = [NSString stringWithFormat:@"%d", (int)getpid()];
	[pid writeToFile:path atomically:YES
		encoding:NSUTF8StringEncoding error:NULL];
	chmod([path fileSystemRepresentation], 0644);
	chown([path fileSystemRepresentation], 501, 501);   // mobile:mobile
}

static void MHRemovePidAtPath(NSString *path)
{
	unlink([path fileSystemRepresentation]);
}

// 读 pid 文件并返回存活进程的 pid；没有、已死或过期（>2h）返回 0。
static pid_t MHReadLivePidAtPath(NSString *pidPath)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSDictionary *attrs = [fm attributesOfItemAtPath:pidPath error:NULL];
	NSDate *mtime = attrs[NSFileModificationDate];
	if (mtime != nil && fabs([mtime timeIntervalSinceNow]) > 7200.0) {
		[fm removeItemAtPath:pidPath error:NULL];
		return 0;
	}

	NSString *s = [NSString stringWithContentsOfFile:pidPath
		encoding:NSUTF8StringEncoding error:NULL];
	if ([s length] == 0)
		return 0;

	pid_t pid = (pid_t)[[s stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]] intValue];
	if (pid <= 0)
		return 0;

	if (kill(pid, 0) == 0)
		return pid;
	if (errno == ESRCH)
		[fm removeItemAtPath:pidPath error:NULL];
	return 0;
}

static void MHWritePidFile(void)
{
	MHWritePidToPath(kPidPath);
}

static void MHRemovePidFile(void)
{
	MHRemovePidAtPath(kPidPath);
}

static pid_t MHReadLivePid(void)
{
	return MHReadLivePidAtPath(kPidPath);
}

#pragma mark - 防双响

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
	if (![d isKindOfClass:[NSDictionary class]])
		return fallback;
	id v = d[key];
	if ([v isKindOfClass:[NSString class]])
		return v;
	if ([v isKindOfClass:[NSNumber class]])
		return [(NSNumber *)v stringValue];
	return fallback;
}

static long long MHLongLongValue(NSDictionary *d, NSString *key, long long fallback)
{
	if (![d isKindOfClass:[NSDictionary class]])
		return fallback;
	id v = d[key];
	if ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]])
		return [v longLongValue];
	return fallback;
}

#pragma mark - 音频缓存

static NSString *MHAudioPathForDate(NSString *date)
{
	if ([date length] == 0 ||
		[date rangeOfString:@"/"].location != NSNotFound ||
		[date rangeOfString:@".."].location != NSNotFound)
		return nil;
	return [kAudioCacheDir stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", date]];
}

static NSString *MHFeedAudioPathForEpisode(NSString *episodeId)
{
	if ([episodeId length] == 0 ||
		[episodeId rangeOfString:@"/"].location != NSNotFound ||
		[episodeId rangeOfString:@".."].location != NSNotFound)
		return nil;
	return [kFeedAudioCacheDir stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", episodeId]];
}

static long long MHFileSize(NSString *path)
{
	if ([path length] == 0)
		return -1;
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
		if ([n hasSuffix:@".tmp"]) {
			[fm removeItemAtPath:[kAudioCacheDir stringByAppendingPathComponent:n] error:NULL];
			continue;
		}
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

// 受保护 LRU：保护 playlists.plist（home+alarm 已启用）及本次预取命中的单集，上限 35 MB。
static void MHPruneFeedCacheProtecting(NSSet *protectedIds)
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:kFeedAudioCacheDir error:NULL];
	if (names == nil)
		return;

	NSMutableArray *entries = [NSMutableArray array];
	long long total = 0;
	for (NSString *n in names) {
		NSString *full = [kFeedAudioCacheDir stringByAppendingPathComponent:n];
		if ([n hasSuffix:@".tmp"]) {
			[fm removeItemAtPath:full error:NULL];
			continue;
		}
		if (![n hasSuffix:@".mp3"])
			continue;
		NSDictionary *attr = [fm attributesOfItemAtPath:full error:NULL];
		NSDate *mtime = attr[NSFileModificationDate] ?: [NSDate distantPast];
		long long sz = MHFileSize(full);
		total += sz;
		NSString *eid = [n stringByDeletingPathExtension];
		[entries addObject:@{@"name": n, @"path": full, @"mtime": mtime,
			@"size": @(sz), @"id": eid}];
	}

	if (total <= kFeedCacheMaxBytes)
		return;

	[entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		return [a[@"mtime"] compare:b[@"mtime"]];
	}];

	NSInteger removed = 0;
	for (NSDictionary *e in entries) {
		if (total <= kFeedCacheMaxBytes)
			break;
		if ([protectedIds containsObject:e[@"id"]])
			continue;
		if ([fm removeItemAtPath:e[@"path"] error:NULL]) {
			total -= [e[@"size"] longLongValue];
			removed++;
		}
	}
	if (removed > 0)
		MHDLog(@"订阅缓存 LRU：删除 %ld 份历史音频，当前 %.1f MB",
			(long)removed, total / 1048576.0);
}

#pragma mark - 网络（LegacyNetworkKit）

static BOOL gNetworkStarted = NO;

static void MHStartNetwork(void)
{
	if (gNetworkStarted)
		return;
	gNetworkStarted = YES;
	[[LNKClient sharedClient] start];
	[LNKClient sharedClient].caBundlePath = kCABundlePath;
	MHDLog(@"CA bundle: %@ (exists=%d)", kCABundlePath,
		(int)[[NSFileManager defaultManager] fileExistsAtPath:kCABundlePath]);
}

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

static NSDictionary *MHFetchJSON(NSString *pathWithQuery, NSTimeInterval timeout)
{
	NSDictionary *config = MHLoadPlist(kConfigPath);
	// 不内置真实域名：只读 config.plist，缺失则空串 → 下面的 https 校验会返回 nil。
	// 真实值见 AGENT.md §19。
	NSString *baseURL = MHStringValue(config, @"baseURL", @"");
	NSString *apiKey = MHStringValue(config, @"apiKey", @"");

	if ([baseURL hasSuffix:@"/"])
		baseURL = [baseURL substringToIndex:[baseURL length] - 1];
	if (![baseURL hasPrefix:@"https://"]) {
		MHDLog(@"配置错误：baseURL 必须为 https://");
		return nil;
	}

	NSString *urlString = [NSString stringWithFormat:@"%@%@", baseURL, pathWithQuery];
	LNKRequest *req = [LNKRequest requestWithURL:urlString];
	req.timeout = timeout;
	req.connectTimeout = 10;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = @"MorningHub-iOS6/1.0.1";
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
				MHDLog(@"请求 %@ 失败: %@", pathWithQuery, [err localizedDescription]);
			} else {
				MHDLog(@"请求 %@ 失败: HTTP %ld", pathWithQuery, (long)resp.statusCode);
			}
			done = YES;
		}];

	MHPumpUntil(&done, timeout + 2.0);
	return result;
}

static NSDictionary *MHFetchLatestBriefing(NSTimeInterval timeout)
{
	return MHFetchJSON(@"/api/v1/briefing/latest", timeout);
}

static NSDictionary *MHFetchFeedEpisodes(NSTimeInterval timeout)
{
	return MHFetchJSON(@"/api/v1/feeds/episodes?limit=50&offset=0", timeout);
}

// 原子下载到 .tmp，全部完成后再由调用方校验并改名到目标路径。
static BOOL MHDownloadURLPathToFile(NSString *urlPathWithQuery, NSString *finalPath, NSTimeInterval timeout)
{
	if ([finalPath length] == 0)
		return NO;
	NSDictionary *config = MHLoadPlist(kConfigPath);
	// 同上：不内置真实域名，缺失即空串，下面 hasPrefix 校验会拒绝。
	NSString *baseURL = MHStringValue(config, @"baseURL", @"");
	NSString *apiKey = MHStringValue(config, @"apiKey", @"");
	if ([baseURL hasSuffix:@"/"])
		baseURL = [baseURL substringToIndex:[baseURL length] - 1];
	if (![baseURL hasPrefix:@"https://"])
		return NO;

	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath:[finalPath stringByDeletingLastPathComponent]
		withIntermediateDirectories:YES attributes:nil error:NULL];

	NSString *tmpPath = [finalPath stringByAppendingString:@".tmp"];
	[fm removeItemAtPath:tmpPath error:NULL];

	NSString *urlString = [NSString stringWithFormat:@"%@%@", baseURL, urlPathWithQuery];
	LNKRequest *req = [LNKRequest requestWithURL:urlString];
	req.timeout = timeout;
	req.connectTimeout = 10;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = @"MorningHub-iOS6/1.0.1";
	if ([apiKey length] > 0)
		headers[@"X-API-Key"] = apiKey;
	req.headers = headers;

	__block BOOL done = NO;
	__block BOOL ok = NO;

	[[LNKClient sharedClient] downloadRequest:req toPath:tmpPath resumeFrom:0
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

	if (!ok || gShouldStop || MHFileSize(tmpPath) <= 0) {
		[fm removeItemAtPath:tmpPath error:NULL];
		return NO;
	}

	[fm removeItemAtPath:finalPath error:NULL];
	if (![fm moveItemAtPath:tmpPath toPath:finalPath error:NULL]) {
		[fm removeItemAtPath:tmpPath error:NULL];
		return NO;
	}
	chmod([finalPath fileSystemRepresentation], 0644);
	chown([finalPath fileSystemRepresentation], 501, 501);

	long long size = MHFileSize(finalPath);
	MHDLog(@"下载完成: %@ size=%lld", [finalPath lastPathComponent], size);
	return (size > 0);
}

// v1.1：--fire 后台拉 JSON（不阻塞播放，回调在主线程 run loop 里执行）。
static void MHStartAsyncJSONFetch(NSString *pathWithQuery, NSTimeInterval timeout,
	void (^completion)(NSDictionary *json))
{
	NSDictionary *config = MHLoadPlist(kConfigPath);
	NSString *baseURL = MHStringValue(config, @"baseURL", @"");
	NSString *apiKey = MHStringValue(config, @"apiKey", @"");
	if ([baseURL hasSuffix:@"/"])
		baseURL = [baseURL substringToIndex:[baseURL length] - 1];
	if (![baseURL hasPrefix:@"https://"]) {
		if (completion) completion(nil);
		return;
	}

	NSString *urlString = [NSString stringWithFormat:@"%@%@", baseURL, pathWithQuery];
	LNKRequest *req = [LNKRequest requestWithURL:urlString];
	req.timeout = timeout;
	req.connectTimeout = 10;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = @"MorningHub-iOS6/1.0.1";
	headers[@"Accept"] = @"application/json";
	if ([apiKey length] > 0)
		headers[@"X-API-Key"] = apiKey;
	req.headers = headers;

	[[LNKClient sharedClient] sendRequest:req
		completion:^(LNKResponse *resp, NSData *data, NSError *err) {
			NSDictionary *result = nil;
			if (err == nil && resp.statusCode == 200 && [data length] > 0) {
				id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
				if ([obj isKindOfClass:[NSDictionary class]])
					result = (NSDictionary *)obj;
			} else if (err != nil) {
				MHDLog(@"后台请求 %@ 失败: %@", pathWithQuery, [err localizedDescription]);
			} else {
				MHDLog(@"后台请求 %@ 失败: HTTP %ld", pathWithQuery, (long)resp.statusCode);
			}
			if (completion) completion(result);
		}];
}

// v1.1：--fire 自解析订阅源的下载状态表（finalPath -> 1 进行中 / 2 成功 / 3 失败）。
// 全部在主线程访问（LNK 回调也在主队列），不需要加锁。
static NSMutableDictionary *gFireDLState = nil;
static NSMutableDictionary *MHFireDLState(void)
{
	if (gFireDLState == nil)
		gFireDLState = [NSMutableDictionary dictionary];
	return gFireDLState;
}

// v1.1：--fire 后台自解析的每源结果：1 = 已解析（有 path 或已发起下载），2 = 确定失败/无音频。
static NSMutableDictionary *gFireResolveOutcome = nil;
static NSMutableDictionary *MHFireResolveOutcome(void)
{
	if (gFireResolveOutcome == nil)
		gFireResolveOutcome = [NSMutableDictionary dictionary];
	return gFireResolveOutcome;
}

// v1.1：--fire 自解析订阅源时用的非阻塞下载。
// 临时文件名带 pid（...mp3.<pid>.tmp），避免与并发运行的 --prefetch 撞同一个 .tmp。
static void MHStartAsyncDownload(NSString *urlPathWithQuery, NSString *finalPath,
	long long expectedSize, NSString *label, void (^completion)(BOOL ok))
{
	if ([finalPath length] == 0) {
		if (completion) completion(NO);
		return;
	}
	NSDictionary *config = MHLoadPlist(kConfigPath);
	NSString *baseURL = MHStringValue(config, @"baseURL", @"");
	NSString *apiKey = MHStringValue(config, @"apiKey", @"");
	if ([baseURL hasSuffix:@"/"])
		baseURL = [baseURL substringToIndex:[baseURL length] - 1];
	if (![baseURL hasPrefix:@"https://"]) {
		if (completion) completion(NO);
		return;
	}

	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath:[finalPath stringByDeletingLastPathComponent]
		withIntermediateDirectories:YES attributes:nil error:NULL];
	NSString *tmpPath = [finalPath stringByAppendingString:
		[NSString stringWithFormat:@".%d.tmp", (int)getpid()]];
	[fm removeItemAtPath:tmpPath error:NULL];

	NSString *urlString = [NSString stringWithFormat:@"%@%@", baseURL, urlPathWithQuery];
	LNKRequest *req = [LNKRequest requestWithURL:urlString];
	req.timeout = 120.0;
	req.connectTimeout = 10;

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = @"MorningHub-iOS6/1.0.1";
	if ([apiKey length] > 0)
		headers[@"X-API-Key"] = apiKey;
	req.headers = headers;

	[[LNKClient sharedClient] downloadRequest:req toPath:tmpPath resumeFrom:0
		progress:nil
		completion:^(NSString *savedPath, NSError *err) {
			BOOL ok = NO;
			if (err != nil) {
				MHDLog(@"fire 后台下载失败 %@: %@", label, [err localizedDescription]);
			} else {
				long long got = MHFileSize(tmpPath);
				if (got > 0 && (expectedSize <= 0 || got == expectedSize)) {
					[fm removeItemAtPath:finalPath error:NULL];
					if ([fm moveItemAtPath:tmpPath toPath:finalPath error:NULL]) {
						chmod([finalPath fileSystemRepresentation], 0644);
						chown([finalPath fileSystemRepresentation], 501, 501);
						ok = YES;
						MHDLog(@"fire 后台下载完成: %@ size=%lld",
							[finalPath lastPathComponent], got);
					}
				} else {
					MHDLog(@"fire 后台下载校验失败 %@ got=%lld expected=%lld",
						label, got, expectedSize);
				}
			}
			if (!ok)
				[fm removeItemAtPath:tmpPath error:NULL];
			MHFireDLState()[finalPath] = @(ok ? 2 : 3);
			if (completion)
				completion(ok);
		}];
	MHFireDLState()[finalPath] = @1;
}

// v1.0.1：优先用服务端返回的 audio.url，为空才回退固定路径；不再拼 ?v=。
static BOOL MHDownloadAudio(NSString *date, NSString *servedURL, NSTimeInterval timeout)
{
	NSString *path = MHAudioPathForDate(date);
	NSString *urlPath = [servedURL length] > 0 ? servedURL
		: [NSString stringWithFormat:@"/api/v1/briefing/audio/%@.mp3", date];
	return MHDownloadURLPathToFile(urlPath, path, timeout);
}

static BOOL MHVerifyAudio(NSString *date, NSString *expectedSHA, long long expectedSize)
{
	(void)expectedSize;
	NSString *path = MHAudioPathForDate(date);
	long long actual = MHFileSize(path);
	if (actual <= 0)
		return NO;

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

#pragma mark - 播放与音频会话监听

@interface MHAlarmAudioDelegate : NSObject <AVAudioPlayerDelegate>
@end

@implementation MHAlarmAudioDelegate

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag
{
	(void)player;
	(void)flag;
	gPlayerFinished = YES;
}

- (void)audioPlayerDecodeErrorDidOccur:(AVAudioPlayer *)player error:(NSError *)error
{
	(void)player;
	MHDLog(@"播放解码错误: %@", [error localizedDescription]);
	gPlayerFinished = YES;
}

- (void)onAudioInterruption:(NSNotification *)note
{
	NSNumber *typeNum = note.userInfo[AVAudioSessionInterruptionTypeKey];
	if (![typeNum isKindOfClass:[NSNumber class]])
		return;
	if ([typeNum unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan) {
		MHDLog(@"收到系统音频中断，停止闹钟播报");
		gAudioInterrupted = YES;
		gShouldStop = 1;
	}
}

- (void)onRouteChange:(NSNotification *)note
{
	NSNumber *reasonNum = note.userInfo[AVAudioSessionRouteChangeReasonKey];
	if (![reasonNum isKindOfClass:[NSNumber class]])
		return;
	if ([reasonNum unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
		MHDLog(@"音频输出路由断开");
	}
}

@end

static MHAlarmAudioDelegate *gAudioDelegate = nil;

static void MHConfigureAudioSession(void)
{
	NSError *err = nil;
	AVAudioSession *session = [AVAudioSession sharedInstance];
	if (![session setCategory:AVAudioSessionCategoryPlayback error:&err])
		MHDLog(@"setCategory 失败: %@", [err localizedDescription]);
	if (![session setActive:YES error:&err])
		MHDLog(@"setActive 失败: %@", [err localizedDescription]);

	if (gAudioDelegate == nil) {
		gAudioDelegate = [[MHAlarmAudioDelegate alloc] init];
		[[NSNotificationCenter defaultCenter] addObserver:gAudioDelegate
			selector:@selector(onAudioInterruption:)
			name:AVAudioSessionInterruptionNotification object:session];
		[[NSNotificationCenter defaultCenter] addObserver:gAudioDelegate
			selector:@selector(onRouteChange:)
			name:AVAudioSessionRouteChangeNotification object:session];
	}
}

static void MHDeactivateAudioSession(void)
{
	if (gAudioDelegate != nil) {
		[[NSNotificationCenter defaultCenter] removeObserver:gAudioDelegate];
		gAudioDelegate = nil;
	}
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

	p.delegate = gAudioDelegate;
	p.enableRate = YES;
	p.rate = 1.0;
	[p prepareToPlay];
	p.volume = fadeIn ? 0.15f : 1.0f;

	gPlayerFinished = NO;
	gPlayer = p;

	if (![p play]) {
		MHDLog(@"play 返回 NO");
		gPlayer.delegate = nil;
		gPlayer = nil;
		return NO;
	}

	MHDLog(@"开始播放: %@ duration=%.1fs fadeIn=%d",
		[path lastPathComponent], p.duration, (int)fadeIn);

	if (fadeIn)
		MHDLog(@"渐强模式：0.15 → 1.0，耗时 %.0f 秒", kFadeInDurationSec);

	return YES;
}

static void MHWaitWhilePlaying(BOOL fadeIn)
{
	if (gPlayer == nil)
		return;

	NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
	NSTimeInterval lastLog = 0;

	while (gPlayer != nil && !gShouldStop && !gPlayerFinished) {
		NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - start;

		if (fadeIn && elapsed < kFadeInDurationSec && gPlayer.volume < 1.0f) {
			float v = 0.15f + (1.0f - 0.15f) * (float)(elapsed / kFadeInDurationSec);
			if (v > 1.0f) v = 1.0f;
			gPlayer.volume = v;
		}

		if (elapsed - lastLog >= 10.0) {
			lastLog = elapsed;
			MHDLog(@"播放中 %.0fs / %.0fs vol=%.2f",
				elapsed, gPlayer.duration, gPlayer.volume);
		}

		if (!gPlayer.playing && !gPlayerFinished) {
			// 等待 delegate 或确认结束
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
			if (!gPlayer.playing)
				break;
		}

		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}
	if (gPlayer != nil) {
		[gPlayer stop];
		gPlayer.delegate = nil;
		gPlayer = nil;
	}
	MHDLog(@"播放结束%@", gShouldStop ? @"（被停止）" : @"");
}

static void MHStopPlayback(void)
{
	if (gPlayer != nil) {
		[gPlayer stop];
		gPlayer.delegate = nil;
		gPlayer = nil;
	}
	MHDeactivateAudioSession();
}

#pragma mark - 队列工具

static NSArray *MHAlarmPlaylistItems(void)
{
	NSDictionary *alarm = MHLoadPlist(kAlarmPlistPath);
	NSArray *pl = [alarm[@"alarmPlaylist"] isKindOfClass:[NSArray class]]
		? alarm[@"alarmPlaylist"] : nil;
	if ([pl count] == 0)
		return @[@{@"sourceId": @"briefing", @"enabled": @YES, @"title": @"每日科技早报"}];
	return pl;
}

static NSDictionary *MHLatestEpisodeBySourceFromJSON(NSDictionary *feedsJSON)
{
	NSMutableDictionary *bySource = [NSMutableDictionary dictionary];
	id rawEntries = [feedsJSON isKindOfClass:[NSDictionary class]] ? feedsJSON[@"entries"] : nil;
	if (![rawEntries isKindOfClass:[NSArray class]])
		return bySource;

	for (id one in (NSArray *)rawEntries) {
		if (![one isKindOfClass:[NSDictionary class]])
			continue;
		NSDictionary *ep = (NSDictionary *)one;
		NSString *sid = MHStringValue(ep, @"source_id", nil);
		NSString *eid = MHStringValue(ep, @"id", nil);
		if ([sid length] == 0 || [eid length] == 0)
			continue;
		NSDictionary *cur = bySource[sid];
		NSString *pubNew = MHStringValue(ep, @"published_at", @"");
		NSString *pubCur = cur ? MHStringValue(cur, @"published_at", @"") : @"";
		if (cur == nil || [pubNew compare:pubCur] == NSOrderedDescending) {
			bySource[sid] = ep;
		}
	}
	return bySource;
}

#pragma mark - 子命令：--prefetch

static int MHDoPrefetchImpl(void)
{
	MHDLog(@"=== --prefetch 开始 ===");
	MHInstallSignalHandlers();
	MHStartNetwork();

	NSArray *playlist = MHAlarmPlaylistItems();
	BOOL needFeeds = NO;
	for (id one in playlist) {
		if (![one isKindOfClass:[NSDictionary class]]) continue;
		BOOL en = [one[@"enabled"] isKindOfClass:[NSNumber class]] ? [one[@"enabled"] boolValue] : YES;
		NSString *sid = MHStringValue(one, @"sourceId", @"");
		if (en && [sid hasPrefix:@"feed:"]) {
			needFeeds = YES;
			break;
		}
	}

	NSDictionary *json = MHFetchLatestBriefing(30.0);
	if (json == nil && !needFeeds) {
		MHDLog(@"拉不到早报，预取放弃");
		return 1;
	}

	NSDictionary *latestBySource = needFeeds ? MHLatestEpisodeBySourceFromJSON(MHFetchFeedEpisodes(30.0)) : @{};
	NSMutableArray *resolvedQueue = [NSMutableArray array];
	NSMutableSet *protectedIds = [NSMutableSet set];
	BOOL briefingOK = NO;

	for (id one in playlist) {
		if (gShouldStop)
			break;
		if (![one isKindOfClass:[NSDictionary class]])
			continue;
		BOOL en = [one[@"enabled"] isKindOfClass:[NSNumber class]] ? [one[@"enabled"] boolValue] : YES;
		if (!en)
			continue;
		NSString *sourceId = MHStringValue(one, @"sourceId", @"");
		if ([sourceId isEqualToString:@"briefing"]) {
			NSString *date = MHStringValue(json, @"date", nil);
			NSDictionary *audio = [json isKindOfClass:[NSDictionary class]] ? json[@"audio"] : nil;
			if ([audio isKindOfClass:[NSDictionary class]] && [date length] > 0) {
				NSString *sha = MHStringValue(audio, @"sha256", nil);
				long long size = MHLongLongValue(audio, @"size_bytes", -1);
				MHDLog(@"今日 %@ audio sha=%.8s size=%lld", date,
					[sha length] >= 8 ? [sha UTF8String] : "-", size);
				if (MHVerifyAudio(date, sha, size)) {
					MHDLog(@"本地已缓存且校验通过，无需下载");
					briefingOK = YES;
				} else if (MHDownloadAudio(date, MHStringValue(audio, @"url", nil), 300.0)) {
					if (MHVerifyAudio(date, sha, size)) {
						briefingOK = YES;
					} else {
						[[NSFileManager defaultManager] removeItemAtPath:
							MHAudioPathForDate(date) error:NULL];
						MHDLog(@"早报校验失败已删除: %@", date);
					}
				}
				if (briefingOK) {
					NSString *p = MHAudioPathForDate(date);
					[resolvedQueue addObject:@{
						@"sourceId": @"briefing",
						@"date": date,
						@"title": @"每日科技早报",
						@"path": p ?: @""
					}];
				}
			}
		} else if ([sourceId hasPrefix:@"feed:"]) {
			NSString *sid = [sourceId substringFromIndex:5];
			NSDictionary *ep = latestBySource[sid];
			if (ep == nil)
				continue;
			NSString *eid = MHStringValue(ep, @"id", nil);
			NSDictionary *audio = [ep[@"audio"] isKindOfClass:[NSDictionary class]] ? ep[@"audio"] : nil;
			BOOL avail = [audio[@"available"] isKindOfClass:[NSNumber class]]
				? [audio[@"available"] boolValue] : NO;
			if (!avail || [eid length] == 0)
				continue;
			[protectedIds addObject:eid];

			NSString *fPath = MHFeedAudioPathForEpisode(eid);
			long long expectedSize = MHLongLongValue(audio, @"size_bytes", -1);
			long long existing = MHFileSize(fPath);
			BOOL feedOK = (existing > 0 && (expectedSize <= 0 || existing == expectedSize));
			if (!feedOK) {
				if (existing > 0)
					[[NSFileManager defaultManager] removeItemAtPath:fPath error:NULL];
				NSString *uPath = MHStringValue(audio, @"url", nil);
				if ([uPath length] == 0)
					uPath = [NSString stringWithFormat:@"/api/v1/feeds/audio/%@.mp3", eid];
				if (MHDownloadURLPathToFile(uPath, fPath, 300.0)) {
					long long got = MHFileSize(fPath);
					if (expectedSize <= 0 || got == expectedSize) {
						feedOK = YES;
					} else {
						MHDLog(@"订阅音频大小校验失败: %@ got=%lld expected=%lld", eid, got, expectedSize);
						[[NSFileManager defaultManager] removeItemAtPath:fPath error:NULL];
					}
				}
			}
			if (feedOK) {
				[resolvedQueue addObject:@{
					@"sourceId": sourceId,
					@"episodeId": eid,
					@"title": MHStringValue(ep, @"title", sourceId),
					@"path": fPath ?: @""
				}];
			}
		}
	}

	if ([resolvedQueue count] > 0) {
		NSDictionary *resolvedPlist = @{
			@"updatedAt": @([[NSDate date] timeIntervalSince1970]),
			@"tracks": resolvedQueue
		};
		[resolvedPlist writeToFile:kResolvedQueuePath atomically:YES];
		chmod([kResolvedQueuePath fileSystemRepresentation], 0644);
		chown([kResolvedQueuePath fileSystemRepresentation], 501, 501);
		MHDLog(@"已写入 alarm_resolved_queue.plist (%lu 轨)",
			(unsigned long)[resolvedQueue count]);
	}

	// 保护 playlists.plist 中启用的最新单集
	NSDictionary *pls = MHLoadPlist(kPlaylistsPath);
	for (NSString *key in @[@"homePlaylist", @"alarmPlaylist"]) {
		NSArray *arr = [pls[key] isKindOfClass:[NSArray class]] ? pls[key] : nil;
		for (id item in arr) {
			if (![item isKindOfClass:[NSDictionary class]]) continue;
			BOOL en = [item[@"enabled"] isKindOfClass:[NSNumber class]] ? [item[@"enabled"] boolValue] : NO;
			NSString *sid = MHStringValue(item, @"sourceId", @"");
			if (en && [sid hasPrefix:@"feed:"]) {
				NSDictionary *ep = latestBySource[[sid substringFromIndex:5]];
				NSString *eid = MHStringValue(ep, @"id", nil);
				if ([eid length] > 0)
					[protectedIds addObject:eid];
			}
		}
	}

	MHPruneAudioCache();
	MHPruneFeedCacheProtecting(protectedIds);

	if ([resolvedQueue count] == 0 && !briefingOK) {
		MHDLog(@"=== --prefetch 结束 rc=1（无可用音频）===");
		return 1;
	}
	MHDLog(@"=== --prefetch 结束 rc=0 ===");
	return 0;
}

static int MHDoPrefetch(void)
{
	MHWritePidToPath(kPrefetchPidPath);
	int rc = MHDoPrefetchImpl();
	MHRemovePidAtPath(kPrefetchPidPath);
	return rc;
}

#pragma mark - 子命令：--fire

static int MHDoFire(BOOL noDelay)
{
	MHDLog(@"=== --fire 开始 ===");
	gShouldStop = 0;
	gAudioInterrupted = NO;
	MHInstallSignalHandlers();

	// 1) 防双响
	NSString *now = MHCurrentMinuteStamp();
	NSString *last = MHReadFiredStamp();
	if ([last isEqualToString:now]) {
		MHDLog(@"防双响：本分钟(%@)已被触发过，跳过", now);
		MHDLog(@"=== --fire 结束 rc=0（跳过）===");
		return 0;
	}

	// 2) 结束可能残留的旧实例（等其优雅退出）
	pid_t old = MHReadLivePid();
	if (old > 0 && old != getpid()) {
		MHDLog(@"发现旧实例 pid=%d，发 SIGTERM", (int)old);
		kill(old, SIGTERM);
		for (int i = 0; i < 15; i++) {
			usleep(100 * 1000);
			if (kill(old, 0) != 0)
				break;
		}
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
		MHDLog(@"=== --fire 结束 rc=0（等待期被停止）===");
		return 0;
	}

	// 5) 若 --prefetch 正在运行（设备深睡后 launchd 常把 T-15 与 T-0 合并补跑），
	//    先短暂等它写完 alarm_resolved_queue.plist，避免读到过期队列只播 1 轨。
	pid_t pf = MHReadLivePidAtPath(kPrefetchPidPath);
	if (pf > 0 && pf != getpid()) {
		MHDLog(@"检测到 --prefetch 正在运行 pid=%d，最多等待 %.0f 秒", (int)pf,
			kPrefetchWaitMaxSec);
		NSTimeInterval pfDeadline =
			[NSDate timeIntervalSinceReferenceDate] + kPrefetchWaitMaxSec;
		BOOL pfDone = NO;
		while (!gShouldStop && [NSDate timeIntervalSinceReferenceDate] < pfDeadline) {
			pid_t live = MHReadLivePidAtPath(kPrefetchPidPath);
			if (live <= 0 || live != pf) {
				pfDone = YES;
				break;
			}
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
			}
		}
		if (pfDone)
			MHDLog(@"--prefetch 已结束，继续解析队列");
		else
			MHDLog(@"--prefetch 超时仍在运行，将自行解析队列");
		if (gShouldStop) {
			MHRemovePidFile();
			MHDLog(@"=== --fire 结束 rc=0（等待 prefetch 期间被停止）===");
			return 0;
		}
	}

	// 6) 按 alarmPlaylist 顺序解析待播队列：
	//    - briefing 用今日缓存（缺则 8 秒内快速拉取）
	//    - feed:* 优先用 2 小时内生成的 alarm_resolved_queue.plist 且文件有效；
	//      队列缺失 / 过期 / 不完整时，--fire 自己联网解析最新单集并后台下载，
	//      绝不退化成「只播早报」。
	NSDictionary *alarm = MHLoadPlist(kAlarmPlistPath);
	BOOL fadeIn = [alarm[@"fadeIn"] isKindOfClass:[NSNumber class]] ?
		[alarm[@"fadeIn"] boolValue] : YES;

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd"];
	NSString *today = [df stringFromDate:[NSDate date]];

	NSDictionary *resolvedPlist = MHLoadPlist(kResolvedQueuePath);
	BOOL resolvedFresh = NO;
	id upd = resolvedPlist[@"updatedAt"];
	if ([upd isKindOfClass:[NSNumber class]] || [upd isKindOfClass:[NSString class]]) {
		NSTimeInterval ts = [upd doubleValue];
		NSTimeInterval age = [[NSDate date] timeIntervalSince1970] - ts;
		if (age >= 0 && age <= kResolvedQueueMaxAgeSec)
			resolvedFresh = YES;
	}
	NSArray *resolvedTracks = (resolvedFresh &&
		[resolvedPlist[@"tracks"] isKindOfClass:[NSArray class]])
		? resolvedPlist[@"tracks"] : @[];
	NSMutableDictionary *resolvedBySource = [NSMutableDictionary dictionary];
	for (id rt in resolvedTracks) {
		if (![rt isKindOfClass:[NSDictionary class]]) continue;
		NSString *sid = MHStringValue(rt, @"sourceId", @"");
		if ([sid length] > 0)
			resolvedBySource[sid] = rt;
	}
	if (resolvedPlist == nil)
		MHDLog(@"预解析队列不存在，--fire 自行解析全部启用源");
	else if (!resolvedFresh)
		MHDLog(@"预解析队列已过期（>%.0f 秒），--fire 自行解析全部启用源",
			kResolvedQueueMaxAgeSec);

	NSArray *playlist = MHAlarmPlaylistItems();

	// entries：按播放顺序排列的轨迹。每项：
	//   sourceId / title / path（已就绪的本地文件）/ pending（YES=等后台下载）/
	//   finalPath（后台下载落点）
	NSMutableArray *entries = [NSMutableArray array];
	BOOL briefingEnabled = NO;
	BOOL briefingInQueue = NO;
	NSMutableArray *missingFeedSids = [NSMutableArray array];

	for (id item in playlist) {
		if (![item isKindOfClass:[NSDictionary class]]) continue;
		BOOL en = [item[@"enabled"] isKindOfClass:[NSNumber class]] ? [item[@"enabled"] boolValue] : YES;
		if (!en) continue;
		NSString *sourceId = MHStringValue(item, @"sourceId", @"");
		NSString *title = MHStringValue(item, @"title", sourceId);
		if ([sourceId isEqualToString:@"briefing"]) {
			briefingEnabled = YES;
			NSString *todayPath = MHAudioPathForDate(today);
			if (MHFileSize(todayPath) > 0) {
				[entries addObject:@{@"sourceId": sourceId, @"title": title,
					@"path": todayPath ?: @""}];
				briefingInQueue = YES;
			}
		} else if ([sourceId hasPrefix:@"feed:"]) {
			NSDictionary *rt = resolvedBySource[sourceId];
			NSString *p = MHStringValue(rt, @"path", nil);
			if (MHFileSize(p) > 0) {
				[entries addObject:@{@"sourceId": sourceId,
					@"title": MHStringValue(rt, @"title", title), @"path": p ?: @""}];
			} else {
				// 预解析队列没有可用文件：占住顺序，稍后自解析。
				[missingFeedSids addObject:sourceId];
				[entries addObject:@{@"sourceId": sourceId, @"title": title,
					@"path": @""}];
			}
		}
	}

	MHDLog(@"今日 %@ 音频缓存: %@ (%lld B)，预解析队列 %@，待自解析订阅源 %lu 个",
		today, briefingInQueue ? @"有" : @"无", MHFileSize(MHAudioPathForDate(today)),
		resolvedFresh ? @"有效" : @"缺失/过期", (unsigned long)[missingFeedSids count]);

	MHConfigureAudioSession();

	// 7) 今日早报启用但尚未离线：8 秒内快速拉取（这是唯一值得阻塞的，早报恒首位）
	if (briefingEnabled && !briefingInQueue && !gShouldStop) {
		MHDLog(@"本地无今日音频，尝试 %.0f 秒内快速拉取", kQuickFetchTimeoutSec);
		MHStartNetwork();

		NSDictionary *json = MHFetchLatestBriefing(kQuickFetchTimeoutSec);
		NSString *date = json ? MHStringValue(json, @"date", nil) : nil;
		NSDictionary *audio = json ? json[@"audio"] : nil;

		if ([date length] > 0 && [audio isKindOfClass:[NSDictionary class]]) {
			NSString *sha = MHStringValue(audio, @"sha256", nil);
			NSString *path = MHAudioPathForDate(date);
			if (MHDownloadAudio(date, MHStringValue(audio, @"url", nil), kQuickFetchTimeoutSec) &&
				MHVerifyAudio(date, sha, MHLongLongValue(audio, @"size_bytes", -1))) {
				MHDLog(@"快速拉取成功，加入队列首位");
				[entries insertObject:@{@"sourceId": @"briefing",
					@"title": @"每日科技早报", @"path": path ?: @""} atIndex:0];
			}
		}
	}

	// 8) 自解析缺失的订阅源（完全异步，不阻塞早报起播）：
	//    先在主线程给每个缺源建占位槽（保持 alarmPlaylist 顺序），
	//    再后台拉 /feeds/episodes → 逐源解析最新单集 → 并发下载。
	//    播到某一轨时若还在下载，步骤 9 会等它就绪（最多 kPendingTrackWaitMaxSec）。
	NSMutableArray *pendingSources = [NSMutableArray array];   // sourceId 列表
	if ([missingFeedSids count] > 0 && !gShouldStop) {
		MHStartNetwork();
		[MHFireResolveOutcome() removeAllObjects];
		pendingSources = [missingFeedSids mutableCopy];
		MHDLog(@"自解析 %lu 个订阅源（后台异步拉取 /feeds/episodes）",
			(unsigned long)[pendingSources count]);

		__weak NSMutableArray *weakEntries = entries;
		MHStartAsyncJSONFetch(@"/api/v1/feeds/episodes?limit=50&offset=0",
			kFeedResolveTimeoutSec, ^(NSDictionary *feedsJSON) {
			NSMutableArray *strongEntries = weakEntries;
			if (strongEntries == nil)
				return;
			if (feedsJSON == nil) {
				MHDLog(@"自解析：/feeds/episodes 拉取失败，本轮无法补齐订阅源");
				for (NSString *sid in pendingSources)
					MHFireResolveOutcome()[sid] = @2;
				return;
			}
			NSDictionary *latestBySource = MHLatestEpisodeBySourceFromJSON(feedsJSON);

			// 按 sourceId 找到 entries 里的占位项并回填
			for (NSUInteger i = 0; i < [strongEntries count]; i++) {
				NSMutableDictionary *e = [strongEntries[i] mutableCopy];
				NSString *sourceId = e[@"sourceId"];
				if (![pendingSources containsObject:sourceId]) continue;
				if ([e[@"path"] length] > 0) continue;
				NSString *sid = [sourceId substringFromIndex:5];
				NSDictionary *ep = latestBySource[sid];
				if (ep == nil) {
					MHDLog(@"自解析：源 %@ 无最新单集", sourceId);
					MHFireResolveOutcome()[sourceId] = @2;
					continue;
				}
				NSString *eid = MHStringValue(ep, @"id", nil);
				NSDictionary *audio = [ep[@"audio"] isKindOfClass:[NSDictionary class]]
					? ep[@"audio"] : nil;
				BOOL avail = [audio[@"available"] isKindOfClass:[NSNumber class]]
					? [audio[@"available"] boolValue] : NO;
				if (!avail || [eid length] == 0) {
					MHDLog(@"自解析：源 %@ 最新单集无音频", sourceId);
					MHFireResolveOutcome()[sourceId] = @2;
					continue;
				}
				e[@"title"] = MHStringValue(ep, @"title", e[@"title"]);

				NSString *fPath = MHFeedAudioPathForEpisode(eid);
				long long expectedSize = MHLongLongValue(audio, @"size_bytes", -1);
				long long existing = MHFileSize(fPath);
				if (existing > 0 && (expectedSize <= 0 || existing == expectedSize)) {
					e[@"path"] = fPath ?: @"";
					[e removeObjectForKey:@"pending"];
					[e removeObjectForKey:@"finalPath"];
					MHDLog(@"自解析：源 %@ 已缓存 %@ size=%lld", sourceId, eid, existing);
				} else if ([fPath length] > 0) {
					NSString *uPath = MHStringValue(audio, @"url", nil);
					if ([uPath length] == 0)
						uPath = [NSString stringWithFormat:@"/api/v1/feeds/audio/%@.mp3", eid];
					e[@"pending"] = @YES;
					e[@"finalPath"] = fPath;
					MHDLog(@"自解析：源 %@ 后台下载 %@", sourceId, eid);
					MHStartAsyncDownload(uPath, fPath, expectedSize, eid, ^(BOOL ok) {
						if (!ok)
							MHDLog(@"自解析：源 %@ 下载失败（播到时仍无文件将跳过）", sourceId);
					});
				}
				strongEntries[i] = e;
				MHFireResolveOutcome()[sourceId] = @1;
			}
		});
	}

	// 9) 顺序连播（单条失败/未就绪自动跳下一条；首条按配置渐强）
	BOOL anyPlayed = NO;
	if (!gShouldStop && [entries count] > 0) {
		NSUInteger total = [entries count];
		for (NSUInteger idx = 0; idx < total && !gShouldStop; idx++) {
			NSDictionary *e = entries[idx];
			NSString *p = e[@"path"];
			if ([p length] == 0 && e[@"pending"] != nil) {
				NSString *finalPath = e[@"finalPath"];
				MHDLog(@"等待后台下载：%lu/%lu %@", (unsigned long)(idx + 1),
					(unsigned long)total, e[@"sourceId"]);
				NSTimeInterval dl = [NSDate timeIntervalSinceReferenceDate] +
					kPendingTrackWaitMaxSec;
				while (!gShouldStop && MHFileSize(finalPath) <= 0 &&
					[NSDate timeIntervalSinceReferenceDate] < dl) {
					id st = MHFireDLState()[finalPath];
					if (st != nil && [st integerValue] == 3)
						break;   // 已确认失败，不必空等
					@autoreleasepool {
						[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
							beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
					}
				}
				if (MHFileSize(finalPath) > 0)
					p = finalPath;
			} else if ([p length] == 0) {
				// 后台 /feeds/episodes 可能还没回来：等到有结果或超时。
				NSString *sourceId = e[@"sourceId"];
				MHDLog(@"等待后台解析：%lu/%lu %@", (unsigned long)(idx + 1),
					(unsigned long)total, sourceId);
				NSTimeInterval dl = [NSDate timeIntervalSinceReferenceDate] +
					kPendingTrackWaitMaxSec;
				while (!gShouldStop && [NSDate timeIntervalSinceReferenceDate] < dl) {
					id outcome = MHFireResolveOutcome()[sourceId];
					if (outcome != nil && [outcome integerValue] == 2)
						break;   // 已确认该源无可用音频
					NSDictionary *cur = entries[idx];
					if ([cur[@"path"] length] > 0) {
						p = cur[@"path"];
						break;
					}
					if (cur[@"pending"] != nil) {
						NSString *fp = cur[@"finalPath"];
						id st = MHFireDLState()[fp];
						if (MHFileSize(fp) > 0) {
							p = fp;
							break;
						}
						if (st != nil && [st integerValue] == 3)
							break;
					}
					@autoreleasepool {
						[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
							beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
					}
				}
			}
			if ([p length] == 0) {
				MHDLog(@"跳过无音频轨 %lu/%lu: %@", (unsigned long)(idx + 1),
					(unsigned long)total, e[@"sourceId"]);
				continue;
			}
			BOOL trackFade = !anyPlayed ? fadeIn : NO;
			if (!MHPlayFile(p, trackFade)) {
				MHDLog(@"跳过失败轨 %lu/%lu: %@", (unsigned long)(idx + 1),
					(unsigned long)total, [p lastPathComponent]);
				continue;
			}
			if (!anyPlayed) {
				anyPlayed = YES;
				MHWriteFiredStamp(now);
			}
			MHWaitWhilePlaying(trackFade);
		}
	}

	// 10) 兜底铃声：全部不可用时绝不漏响
	if (!anyPlayed && !gShouldStop) {
		MHDLog(@"音频不可用 → 回落到内置兜底铃声 %@", kFallbackChimePath);
		if (MHFileSize(kFallbackChimePath) > 0) {
			if (MHPlayFile(kFallbackChimePath, NO)) {
				anyPlayed = YES;
				MHWriteFiredStamp(now);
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

	// 11) 收尾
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

		[[NSFileManager defaultManager] createDirectoryAtPath:kAppSupportDir
			withIntermediateDirectories:YES attributes:nil error:NULL];
		[[NSFileManager defaultManager] createDirectoryAtPath:kAudioCacheDir
			withIntermediateDirectories:YES attributes:nil error:NULL];
		[[NSFileManager defaultManager] createDirectoryAtPath:kFeedAudioCacheDir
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
