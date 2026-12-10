#import "MHDataStore.h"

#import "MHAPI.h"
#import "MHConfig.h"
#import "MHLog.h"

NSString *const MHBriefingDidUpdateNotification = @"MHBriefingDidUpdate";
NSString *const MHMonitorDidUpdateNotification = @"MHMonitorDidUpdate";
NSString *const MHArchiveDidUpdateNotification = @"MHArchiveDidUpdate";
NSString *const MHConnectionStateDidChangeNotification = @"MHConnectionStateDidChange";

static NSString *const kETagDefaultsKey = @"MHBriefingETag";

@interface MHDataStore ()
@property (nonatomic, readwrite) MHBriefing *briefing;
@property (nonatomic, readwrite) MHConnectionState briefingState;
@property (nonatomic, readwrite) NSString *briefingError;
@property (nonatomic, readwrite) BOOL briefingLoading;
@property (nonatomic, readwrite) NSArray *archive;
@property (nonatomic, readwrite) NSString *archiveError;
@property (nonatomic, readwrite) MHMonitorSnapshot *monitor;
@property (nonatomic, readwrite) MHConnectionState monitorState;
@property (nonatomic, readwrite) NSString *monitorError;
@property (nonatomic, readwrite) NSDate *monitorLastUpdate;
@property (nonatomic, readwrite) BOOL isMonitorPolling;

@property (nonatomic, strong) NSTimer *monitorTimer;
@property (nonatomic, assign) BOOL monitorLoading;
// 早报请求在飞时到达的 completion，等当前请求结束后一起回调，
// 避免「点两下刷新只响一次」的静默。
@property (nonatomic, strong) NSMutableArray *pendingBriefingCompletions;
@property (nonatomic, assign) BOOL archiveLoading;
@end

@implementation MHDataStore

static MHDataStore *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHDataStore class]) {
		if (gShared == nil)
			gShared = [[MHDataStore alloc] init];
		return gShared;
	}
}

- (id)init
{
	self = [super init];
	if (self) {
		_briefingState = MHConnectionStateUnknown;
		_monitorState = MHConnectionStateUnknown;
		_archive = @[];
		_pendingBriefingCompletions = [NSMutableArray array];
		[self migrateLegacyBriefingCache];
		[self loadCachedBriefing];
	}
	return self;
}

#pragma mark - 本地缓存（冷启动时先显示上次内容）

// 路径：/var/mobile/Library/Caches/MorningHub/briefing/{date}.json
// 按日期分文件，才能做「只保留最近 2 份」的清理；旧版只有一个 briefing-latest.json。
- (NSString *)cachePathForDate:(NSString *)date
{
	if ([date length] == 0)
		return nil;
	return [MHBriefingCacheDirectory stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.json", date]];
}

// 把 P0/P1 的单文件缓存迁到新目录，然后删掉旧文件，避免它永远占着空间。
- (void)migrateLegacyBriefingCache
{
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:MHBriefingCachePath])
		return;

	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:MHBriefingCachePath];
	NSString *date = [dict isKindOfClass:[NSDictionary class]] ?
		(dict[@"date"] ?: nil) : nil;
	if ([date isKindOfClass:[NSString class]] && [date length] > 0) {
		[self saveBriefingCache:dict forDate:date];
		MHLog(@"briefing 旧缓存已迁移到 %@.json", date);
	}
	[fm removeItemAtPath:MHBriefingCachePath error:NULL];
	MHLog(@"briefing 旧单文件缓存已删除");
}

- (void)loadCachedBriefing
{
	// 取目录里最新的一份（文件名就是 yyyy-MM-dd，字典序即时间序）。
	NSString *latestPath = nil;
	NSArray *names = [[NSFileManager defaultManager]
		contentsOfDirectoryAtPath:MHBriefingCacheDirectory error:NULL];
	for (NSString *name in names) {
		if (![name hasSuffix:@".json"])
			continue;
		NSString *full = [MHBriefingCacheDirectory stringByAppendingPathComponent:name];
		if (latestPath == nil ||
			[[name stringByDeletingPathExtension]
				compare:[[latestPath lastPathComponent] stringByDeletingPathExtension]]
				== NSOrderedDescending)
			latestPath = full;
	}
	if (latestPath == nil)
		return;

	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:latestPath];
	if (![dict isKindOfClass:[NSDictionary class]])
		return;
	MHBriefing *b = [MHBriefing briefingWithDictionary:dict];
	if ([b isUsable]) {
		_briefing = b;
		MHLog(@"briefing 从本地缓存恢复: %@ items=%lu", b.date, (unsigned long)[b.items count]);
	}
}

- (void)saveBriefingCache:(NSDictionary *)json forDate:(NSString *)date
{
	NSString *path = [self cachePathForDate:date];
	if (path == nil || ![json isKindOfClass:[NSDictionary class]])
		return;

	[[NSFileManager defaultManager] createDirectoryAtPath:MHBriefingCacheDirectory
		withIntermediateDirectories:YES attributes:nil error:NULL];
	[json writeToFile:path atomically:YES];

	// 每次写新缓存都顺手清一次，保证目录里永远只有最近 2 份。
	[self pruneBriefingCache];
}

- (NSInteger)pruneBriefingCache
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHBriefingCacheDirectory error:NULL];
	if (names == nil)
		return 0;

	// 只认 yyyy-MM-dd.json，按日期倒序，第 3 份起全删。
	NSMutableArray *dates = [NSMutableArray array];
	for (NSString *name in names) {
		if (![name hasSuffix:@".json"])
			continue;
		NSString *date = [name stringByDeletingPathExtension];
		if ([date length] == 10)
			[dates addObject:date];
	}
	[dates sortUsingSelector:@selector(compare:)];

	NSInteger removed = 0;
	while ((NSInteger)[dates count] > MHLocalCacheRetentionCount) {
		NSString *oldest = dates[0];
		NSString *full = [MHBriefingCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.json", oldest]];
		if ([fm removeItemAtPath:full error:NULL]) {
			removed++;
			MHLog(@"briefing prune: removed %@.json", oldest);
		}
		[dates removeObjectAtIndex:0];
	}
	return removed;
}

- (NSString *)cachedETag
{
	return [[NSUserDefaults standardUserDefaults] objectForKey:kETagDefaultsKey];
}

- (void)setCachedETag:(NSString *)etag
{
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	if ([etag length] > 0)
		[d setObject:etag forKey:kETagDefaultsKey];
	[d synchronize];
}

- (void)clearBriefingCache
{
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:kETagDefaultsKey];
	[[NSUserDefaults standardUserDefaults] synchronize];

	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHBriefingCacheDirectory error:NULL];
	for (NSString *name in names) {
		if ([name hasSuffix:@".json"])
			[fm removeItemAtPath:
				[MHBriefingCacheDirectory stringByAppendingPathComponent:name] error:NULL];
	}
	[fm removeItemAtPath:MHBriefingCachePath error:NULL];
}

#pragma mark - 早报

- (void)refreshBriefingForce:(BOOL)force
{
	[self refreshBriefingForce:force completion:nil];
}

- (void)refreshBriefingForce:(BOOL)force completion:(MHRefreshCompletion)completion
{
	if (completion != nil)
		[_pendingBriefingCompletions addObject:[completion copy]];

	if (_briefingLoading) {
		// 已经有一个请求在飞。不重复发（服务端没必要扛两份），
		// 但 completion 会挂在 pending 里，等当前请求结束时一起回调，
		// 所以用户点两次刷新一定会收到两次反馈。
		MHLog(@"briefing 刷新请求已在进行中，本次合并等待");
		return;
	}
	_briefingLoading = YES;

	_briefingState = MHConnectionStateLoading;
	_briefingError = nil;
	[self post:MHBriefingDidUpdateNotification];

	// force = YES 时**显式传 nil**，即不带 If-None-Match。
	// 这是刷新按钮的核心语义：手动刷新必须真的问到服务端，不能拿本地 304 糊弄。
	NSString *etag = force ? nil : [self cachedETag];
	MHLog(@"briefing 刷新开始 force=%d etag=%@", (int)force, etag ?: @"(无)");

	[[MHAPI shared] fetchLatestBriefingWithETag:etag completion:
		^(NSDictionary *json, NSString *newETag, BOOL notModified, NSError *error) {
			_briefingLoading = NO;

			MHRefreshOutcome outcome = MHRefreshOutcomeFailed;

			if (error != nil) {
				// 304 之外的真实错误：保留已有内容，只把错误挂出去。
				_briefingState = MHConnectionStateError;
				_briefingError = [MHAPI messageForError:error];
				MHLog(@"briefing 刷新失败: %@", _briefingError);
				outcome = MHRefreshOutcomeFailed;
			} else if (notModified) {
				MHLog(@"briefing 304 命中，复用本地内容");
				_briefingState = MHConnectionStateOK;
				outcome = MHRefreshOutcomeNotModified;
			} else {
				MHBriefing *b = [MHBriefing briefingWithDictionary:json];
				if (![b isUsable]) {
					_briefingState = MHConnectionStateError;
					_briefingError = @"早报数据不完整";
					outcome = MHRefreshOutcomeFailed;
				} else {
					_briefing = b;
					_briefingState = MHConnectionStateOK;
					_briefingError = nil;
					[self setCachedETag:newETag];
					[self saveBriefingCache:json forDate:b.date];
					MHLog(@"briefing 已更新: %@ items=%lu audio=%@",
						b.date, (unsigned long)[b.items count],
						b.audio ? b.audio.filename : @"无");
					outcome = MHRefreshOutcomeUpdated;
				}
			}

			[self post:MHBriefingDidUpdateNotification];
			[self flushBriefingCompletionsWithOutcome:outcome error:error];
		}];
}

- (void)flushBriefingCompletionsWithOutcome:(MHRefreshOutcome)outcome error:(NSError *)error
{
	if ([_pendingBriefingCompletions count] == 0)
		return;

	NSArray *callbacks = [_pendingBriefingCompletions copy];
	[_pendingBriefingCompletions removeAllObjects];

	MHBriefing *current = _briefing;
	for (MHRefreshCompletion cb in callbacks) {
		// 主线程同步回调：调用方（刷新按钮）要立刻改 UI，晚一拍会闪。
		cb(outcome, error, current);
	}
}

#pragma mark - 归档

- (void)refreshArchive
{
	[self refreshArchiveWithCompletion:nil];
}

- (void)refreshArchiveWithCompletion:(void (^)(NSError *error))completion
{
	if (_archiveLoading) {
		if (completion)
			completion(nil);
		return;
	}
	_archiveLoading = YES;

	[[MHAPI shared] fetchArchiveWithinDays:14 completion:^(NSDictionary *json, NSError *error) {
		_archiveLoading = NO;

		if (error != nil) {
			_archiveError = [MHAPI messageForError:error];
			[self post:MHArchiveDidUpdateNotification];
			if (completion)
				completion(error);
			return;
		}

		NSMutableArray *entries = [NSMutableArray array];
		id raw = json[@"entries"];
		if ([raw isKindOfClass:[NSArray class]]) {
			for (id one in (NSArray *)raw) {
				MHArchiveEntry *e = [MHArchiveEntry entryWithDictionary:one];
				if (e)
					[entries addObject:e];
			}
		}
		_archive = entries;
		_archiveError = nil;
		MHLog(@"archive 已更新: %lu 期", (unsigned long)[entries count]);
		[self post:MHArchiveDidUpdateNotification];
		if (completion)
			completion(nil);
	}];
}

#pragma mark - 监控

- (void)refreshMonitor
{
	if (_monitorLoading)
		return;
	_monitorLoading = YES;
	_monitorState = MHConnectionStateLoading;

	[[MHAPI shared] fetchMonitorStatus:^(NSDictionary *json, NSError *error) {
		_monitorLoading = NO;

		if (error != nil) {
			_monitorState = MHConnectionStateError;
			_monitorError = [MHAPI messageForError:error];
			MHLog(@"monitor 刷新失败: %@", _monitorError);
			[self post:MHMonitorDidUpdateNotification];
			return;
		}

		MHMonitorSnapshot *snap = [MHMonitorSnapshot snapshotWithDictionary:json];
		if (![snap isUsable]) {
			_monitorState = MHConnectionStateError;
			_monitorError = @"监控数据不完整";
			[self post:MHMonitorDidUpdateNotification];
			return;
		}

		_monitor = snap;
		_monitorState = MHConnectionStateOK;
		_monitorError = nil;
		_monitorLastUpdate = [NSDate date];
		MHLog(@"monitor 已更新: level=%@ cpu=%.1f%% services=%lu containers=%lu",
			snap.level, snap.cpuPercent, (unsigned long)[snap.services count],
			(unsigned long)[snap.containers count]);
		[self post:MHMonitorDidUpdateNotification];
	}];
}

#pragma mark - 轮询

- (void)startMonitorPollingWithInterval:(NSTimeInterval)interval
{
	if (interval < 5)
		interval = 30;

	[self stopMonitorPolling];
	_isMonitorPolling = YES;

	// 立刻拉一次，别让用户干等一个 interval。
	[self refreshMonitor];

	_monitorTimer = [NSTimer scheduledTimerWithTimeInterval:interval target:self
		selector:@selector(monitorTimerFired:) userInfo:nil repeats:YES];
	MHLog(@"monitor 轮询启动，间隔 %.0fs", interval);
}

- (void)stopMonitorPolling
{
	if (_monitorTimer != nil) {
		[_monitorTimer invalidate];
		_monitorTimer = nil;
		MHLog(@"monitor 轮询停止");
	}
	_isMonitorPolling = NO;
}

- (void)monitorTimerFired:(NSTimer *)timer
{
	// App 退到后台时不发请求：省电，也避免 iOS 6 后台被挂起时留下半截连接。
	if ([[UIApplication sharedApplication] applicationState] != UIApplicationStateActive)
		return;
	[self refreshMonitor];
}

#pragma mark - 重生成

- (void)rebuildTodayWithCompletion:(void (^)(NSString *, NSError *))completion
{
	[[MHAPI shared] triggerRebuildForDate:nil completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion)
				completion(nil, error);
			return;
		}
		NSString *status = json[@"status"];
		NSString *message = json[@"message"];
		if ([message length] == 0)
			message = [NSString stringWithFormat:@"已触发重生成（%@）", status ?: @"?"];
		MHLog(@"rebuild 已触发: status=%@ date=%@", status, json[@"date"]);
		if (completion)
			completion(message, nil);
	}];
}

#pragma mark - post

- (void)post:(NSString *)name
{
	[[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}

@end
