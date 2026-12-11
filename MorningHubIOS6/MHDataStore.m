#import "MHDataStore.h"

#import "MHAPI.h"
#import "MHConfig.h"
#import "MHLog.h"
#import "MHPlaylistStore.h"
#import "MHAudioCache.h"
#import "MHFeedCache.h"

NSString *const MHBriefingDidUpdateNotification = @"MHBriefingDidUpdate";
NSString *const MHMonitorDidUpdateNotification = @"MHMonitorDidUpdate";
NSString *const MHArchiveDidUpdateNotification = @"MHArchiveDidUpdate";
NSString *const MHConnectionStateDidChangeNotification = @"MHConnectionStateDidChange";
NSString *const MHFeedsDidUpdateNotification = @"MHFeedsDidUpdate";
NSString *const MHSettingsDidUpdateNotification = @"MHSettingsDidUpdate";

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
@property (nonatomic, readwrite) NSArray *feedSources;
@property (nonatomic, readwrite) NSArray *feedEpisodes;
@property (nonatomic, readwrite) NSString *feedsError;
@property (nonatomic, readwrite) BOOL feedsLoading;
@property (nonatomic, readwrite) NSArray *contentServices;
@property (nonatomic, readwrite) MHServerSettings *serverSettings;
@property (nonatomic, strong) NSString *feedETag;

@property (nonatomic, strong) NSTimer *monitorTimer;
@property (nonatomic, assign) BOOL monitorLoading;
// 早报请求在飞时到达的 completion，等当前请求结束后一起回调，
// 避免「点两下刷新只响一次」的静默。
@property (nonatomic, strong) NSMutableArray *pendingBriefingCompletions;
@property (nonatomic, assign) BOOL archiveLoading;
// v1.0.1：城市搜索请求序号
@property (nonatomic, assign) NSInteger citySearchSeq;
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
		_feedSources = @[];
		_feedEpisodes = @[];
		_contentServices = @[];
		_pendingBriefingCompletions = [NSMutableArray array];
		[self migrateLegacyBriefingCache];
		[self loadCachedBriefing];
		[self installAudioTrackPreparer];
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

	// 并发拉取 monitor/status 与 service/status，两者都回来后再统一渲染。
	__block NSDictionary *monJSON = nil;
	__block NSError *monErr = nil;
	__block NSDictionary *svcJSON = nil;
	__block int pending = 2;

	void (^finishOne)(void) = ^{
		pending--;
		if (pending > 0)
			return;
		_monitorLoading = NO;

		// 内容服务 + issues 来自 service/status。
		if ([svcJSON isKindOfClass:[NSDictionary class]]) {
			NSDictionary *components = svcJSON[@"components"];
			self.contentServices = [MHContentService contentServicesFromComponents:components];
			id issues = svcJSON[@"issues"];
			self->_contentServices = self.contentServices;
			(void)issues;
		}

		if (monErr != nil) {
			_monitorState = MHConnectionStateError;
			_monitorError = [MHAPI messageForError:monErr];
			MHLog(@"monitor 刷新失败: %@", _monitorError);
			[self post:MHMonitorDidUpdateNotification];
			return;
		}

		MHMonitorSnapshot *snap = [MHMonitorSnapshot snapshotWithDictionary:monJSON];
		if (![snap isUsable]) {
			_monitorState = MHConnectionStateError;
			_monitorError = @"监控数据不完整";
			[self post:MHMonitorDidUpdateNotification];
			return;
		}

		// 把内容服务与 service issues 融合进快照。
		snap.contentServices = self.contentServices ?: @[];
		id svcIssues = [svcJSON isKindOfClass:[NSDictionary class]] ? svcJSON[@"issues"] : nil;
		snap.serviceIssues = [svcIssues isKindOfClass:[NSArray class]] ? svcIssues : @[];

		_monitor = snap;
		_monitorState = MHConnectionStateOK;
		_monitorError = nil;
		_monitorLastUpdate = [NSDate date];
		MHLog(@"monitor 已更新: level=%@ cpu=%.1f%% services=%lu containers=%lu 内容服务=%lu",
			snap.level, snap.cpuPercent, (unsigned long)[snap.services count],
			(unsigned long)[snap.containers count], (unsigned long)[snap.contentServices count]);
		[self post:MHMonitorDidUpdateNotification];
	};

	[[MHAPI shared] fetchMonitorStatus:^(NSDictionary *json, NSError *error) {
		monJSON = json;
		monErr = error;
		finishOne();
	}];
	[[MHAPI shared] fetchServiceStatus:^(NSDictionary *json, NSError *error) {
		svcJSON = json;
		finishOne();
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

#pragma mark - 多源 Feeds

- (void)refreshFeedsForce:(BOOL)force completion:(void (^)(NSError *))completion
{
	if (_feedsLoading) {
		if (completion)
			completion(nil);
		return;
	}
	_feedsLoading = YES;
	[self post:MHFeedsDidUpdateNotification];

	[[MHAPI shared] fetchFeedSources:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			self->_feedsLoading = NO;
			self->_feedsError = [MHAPI messageForError:error];
			MHLog(@"feeds sources 刷新失败: %@", self->_feedsError);
			[self post:MHFeedsDidUpdateNotification];
			if (completion)
				completion(error);
			return;
		}

		NSMutableArray *sources = [NSMutableArray array];
		id raw = json[@"sources"];
		if ([raw isKindOfClass:[NSArray class]]) {
			for (id one in (NSArray *)raw) {
				MHFeedSource *s = [MHFeedSource sourceWithDictionary:one];
				if (s)
					[sources addObject:s];
			}
		}
		self.feedSources = sources;

		// 增量发现源，驱动两套队列（briefing 首位，新源追加）。
		MHBriefing *b = self.briefing;
		[[MHPlaylistStore shared] syncWithSources:sources
			briefingDate:(b ? b.date : @"")
			briefingDuration:(b && b.audio ? (NSInteger)b.audio.durationSec : 0)];

		NSString *etag = force ? nil : self.feedETag;
		[[MHAPI shared] fetchFeedEpisodesForSource:nil limit:50 offset:0 etag:etag
			completion:^(NSDictionary *j2, NSString *tag, BOOL notModified, NSError *e2) {
				self->_feedsLoading = NO;
				if (e2 != nil) {
					self->_feedsError = [MHAPI messageForError:e2];
					MHLog(@"feeds episodes 刷新失败: %@", self->_feedsError);
					[self post:MHFeedsDidUpdateNotification];
					if (completion) completion(e2);
					return;
				}
				if (!notModified && [j2 isKindOfClass:[NSDictionary class]]) {
					if ([tag length] > 0) self.feedETag = tag;
					NSMutableArray *eps = [NSMutableArray array];
					id rawEps = j2[@"entries"];
					if ([rawEps isKindOfClass:[NSArray class]]) {
						for (id one in (NSArray *)rawEps) {
							MHFeedEpisode *ep = [MHFeedEpisode episodeWithDictionary:one];
							if (ep) [eps addObject:ep];
						}
					}
					[eps sortUsingComparator:^NSComparisonResult(MHFeedEpisode *a, MHFeedEpisode *b2) {
						return [b2.publishedAt compare:a.publishedAt];
					}];
					self.feedEpisodes = eps;
				}
				self->_feedsError = nil;
				MHLog(@"feeds 已更新: sources=%lu episodes=%lu",
					(unsigned long)[self.feedSources count],
					(unsigned long)[self.feedEpisodes count]);
				[self post:MHFeedsDidUpdateNotification];
				if (completion) completion(nil);
			}];
	}];
}

- (MHFeedEpisode *)latestEpisodeForSourceId:(NSString *)sourceId
{
	if ([sourceId length] == 0)
		return nil;
	for (MHFeedEpisode *ep in _feedEpisodes)
		if ([ep.sourceId isEqualToString:sourceId])
			return ep;   // 已按发布时间倒序
	return nil;
}

- (void)syncFeedsWithCompletion:(void (^)(NSString *, NSError *))completion
{
	[[MHAPI shared] triggerFeedsSync:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (error.code == MHAPIErrorCodeConflict) {
				if (completion) completion(@"已有同步任务在运行，稍后自动刷新", nil);
				[self pollFeedsSyncAttempt:0 completion:nil];
				return;
			}
			if (completion) completion(nil, error);
			return;
		}
		NSString *status = json[@"status"];
		if (completion)
			completion([NSString stringWithFormat:@"同步已开始（%@），正在轮询…", status ?: @"accepted"], nil);
		[self pollFeedsSyncAttempt:0 completion:nil];
	}];
}

- (void)pollFeedsSyncAttempt:(NSInteger)attempt completion:(void (^)(NSError *))completion
{
	if (attempt >= 15) {
		[self refreshFeedsForce:YES completion:completion];
		return;
	}
	__weak MHDataStore *weakSelf = self;
	[[MHAPI shared] fetchFeedsSyncStatus:^(NSDictionary *json, NSError *error) {
		MHDataStore *ss = weakSelf;
		if (ss == nil) return;
		BOOL running = NO;
		if ([json isKindOfClass:[NSDictionary class]]) {
			id r = json[@"running"];
			if ([r isKindOfClass:[NSNumber class]]) running = [r boolValue];
			NSString *st = json[@"status"];
			if ([st isEqualToString:@"running"] || [st isEqualToString:@"pending"]) running = YES;
		}
		if (error == nil && !running) {
			[ss refreshFeedsForce:YES completion:completion];
			return;
		}
		[ss performSelector:@selector(retryPollFeedsSync:) withObject:@(attempt) afterDelay:2.0];
		(ss) ? (void)0 : (void)0;
	}];
}

- (void)retryPollFeedsSync:(NSNumber *)attempt
{
	[self pollFeedsSyncAttempt:[attempt integerValue] + 1 completion:nil];
}

- (void)ingestFeed:(NSString *)url completion:(void (^)(NSString *, NSError *))completion
{
	[[MHAPI shared] ingestFeedWithURL:url completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			NSString *msg = nil;
			if (error.code == MHAPIErrorCodeBadJSON)
				msg = @"链接或 BV 号格式不正确";
			else if (error.code == MHAPIErrorCodeConflict)
				msg = @"该视频已投喂过";
			if (completion) completion(msg, error);
			return;
		}
		NSString *st = json[@"status"];
		if (completion)
			completion([NSString stringWithFormat:@"已接受投喂（%@）", st ?: @"accepted"], nil);
		[self pollFeedsSyncAttempt:0 completion:nil];
	}];
}

#pragma mark - 内容服务 + 云端设置

- (void)refreshServiceStatus
{
	[[MHAPI shared] fetchServiceStatus:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			MHLog(@"service/status 刷新失败: %@", [MHAPI messageForError:error]);
			return;
		}
		id comps = json[@"components"];
		self.contentServices = [MHContentService contentServicesFromComponents:
			([comps isKindOfClass:[NSDictionary class]] ? comps : nil)];
		MHLog(@"内容服务已更新: %lu 项", (unsigned long)[self.contentServices count]);
		[self post:MHMonitorDidUpdateNotification];
	}];
}

- (void)refreshSettingsWithCompletion:(void (^)(NSError *))completion
{
	[[MHAPI shared] fetchSettings:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(error);
			return;
		}
		self.serverSettings = [MHServerSettings settingsWithDictionary:json];
		MHLog(@"settings 已更新: city=%@ rate=%@ disabled=%lu",
			self.serverSettings.weatherCity, self.serverSettings.ttsRate,
			(unsigned long)[self.serverSettings.disabledSources count]);
		[self post:MHSettingsDidUpdateNotification];
		if (completion) completion(nil);
	}];
}

- (void)patchSettings:(NSDictionary *)patch completion:(void (^)(NSError *))completion
{
	[[MHAPI shared] patchSettings:patch completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(error);
			return;
		}
		// PATCH 返回的就是最新完整设置，直接用它刷新，省一次往返。
		if ([json isKindOfClass:[NSDictionary class]]) {
			self.serverSettings = [MHServerSettings settingsWithDictionary:json];
			[self post:MHSettingsDidUpdateNotification];
		}
		MHLog(@"settings PATCH ok: city=%@", self.serverSettings.weatherCity);
		if (completion) completion(nil);
	}];
}

- (void)searchCities:(NSString *)query completion:(void (^)(NSArray *, NSError *))completion
{
	[[MHAPI shared] searchCities:query completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		NSMutableArray *cities = [NSMutableArray array];
		id raw = json[@"cities"];
		if ([raw isKindOfClass:[NSArray class]]) {
			for (id one in (NSArray *)raw) {
				MHCity *c = [MHCity cityWithDictionary:one];
				if (c) [cities addObject:c];
			}
		}
		if (completion) completion(cities, nil);
	}];
}

- (NSInteger)beginCitySearch
{
	@synchronized (self) {
		_citySearchSeq += 1;
		return _citySearchSeq;
	}
}

- (BOOL)isCitySearchResultCurrent:(NSInteger)seq
{
	@synchronized (self) {
		return (seq == _citySearchSeq);
	}
}

#pragma mark - 连播队列

- (void)installAudioTrackPreparer
{
	__weak MHDataStore *weakSelf = self;
	[MHAudioPlayer shared].trackPreparer = ^(MHAudioTrack *track, void (^done)(NSString *, NSError *)) {
		(void)weakSelf;
		id ctx = track.context;
		if ([ctx isKindOfClass:[MHFeedEpisode class]]) {
			MHFeedEpisode *ep = (MHFeedEpisode *)ctx;
			[[MHFeedCache shared] ensureAudioForEpisode:ep.episodeId meta:ep
				progress:nil completion:^(NSString *path, NSError *error) {
					done(path, error);
				}];
			return;
		}
		if ([ctx isKindOfClass:[NSDictionary class]] &&
			[ctx[@"kind"] isEqualToString:@"briefing"]) {
			NSString *date = ctx[@"date"];
			MHAudioMeta *meta = ctx[@"meta"];
			[[MHAudioCache shared] ensureAudioForDate:date meta:meta
				progress:nil completion:^(NSString *path, NSError *error) {
					done(path, error);
				}];
			return;
		}
		done(nil, [NSError errorWithDomain:MHAPIErrorDomain code:MHAPIErrorCodeNotConfigured
			userInfo:@{NSLocalizedDescriptionKey: @"未知音频源"}]);
	};
}

- (NSInteger)durationForQueueItem:(MHQueueItem *)item
{
	if (![item isKindOfClass:[MHQueueItem class]])
		return 0;
	if ([item isBriefing]) {
		MHBriefing *b = _briefing;
		return (b && b.audio) ? (NSInteger)b.audio.durationSec : 0;
	}
	NSString *sid = [item.sourceId hasPrefix:@"feed:"]
		? [item.sourceId substringFromIndex:5] : item.sourceId;
	MHFeedEpisode *ep = [self latestEpisodeForSourceId:sid];
	return ep ? (NSInteger)ep.durationSec : 0;
}

- (NSArray *)buildAudioQueueAlarm:(BOOL)alarm
{
	NSMutableArray *tracks = [NSMutableArray array];
	NSArray *items = [[MHPlaylistStore shared] enabledItemsAlarm:alarm];
	for (MHQueueItem *it in items) {
		if ([it isBriefing]) {
			MHBriefing *b = _briefing;
			if (b == nil || [b.date length] == 0)
				continue;
			MHAudioTrack *t = [[MHAudioTrack alloc] init];
			t.title = @"每日科技早报";
			t.durationSec = (NSInteger)(b.audio ? b.audio.durationSec : 0);
			t.context = @{@"kind": @"briefing", @"date": b.date ?: @"",
				@"meta": b.audio ?: [[MHAudioMeta alloc] init]};
			if ([[MHAudioCache shared] isCachedForDate:b.date])
				t.localPath = [[MHAudioCache shared] pathForDate:b.date];
			[tracks addObject:t];
		} else {
			NSString *sid = [it.sourceId hasPrefix:@"feed:"]
				? [it.sourceId substringFromIndex:5] : it.sourceId;
			MHFeedEpisode *ep = [self latestEpisodeForSourceId:sid];
			if (ep == nil)
				continue;
			MHAudioTrack *t = [[MHAudioTrack alloc] init];
			t.title = [ep.title length] > 0 ? ep.title : it.title;
			t.durationSec = (NSInteger)ep.durationSec;
			t.context = ep;
			if ([[MHFeedCache shared] isCachedForEpisode:ep.episodeId])
				t.localPath = [[MHFeedCache shared] pathForEpisode:ep.episodeId];
			[tracks addObject:t];
		}
	}
	MHLog(@"buildAudioQueue alarm=%d tracks=%lu", (int)alarm, (unsigned long)[tracks count]);
	return tracks;
}

- (NSInteger)pruneFeedCacheProtectingEnabled
{
	NSMutableSet *protected = [NSMutableSet set];
	for (NSNumber *alarmNum in @[@NO, @YES]) {
		for (MHQueueItem *it in [[MHPlaylistStore shared] enabledItemsAlarm:[alarmNum boolValue]]) {
			if ([it isBriefing])
				continue;
			NSString *sid = [it.sourceId hasPrefix:@"feed:"]
				? [it.sourceId substringFromIndex:5] : it.sourceId;
			MHFeedEpisode *ep = [self latestEpisodeForSourceId:sid];
			if (ep.episodeId)
				[protected addObject:ep.episodeId];
		}
	}
	NSInteger removed = [[MHFeedCache shared] pruneProtecting:protected maxBytes:MHFeedCacheMaxBytes];
	MHLog(@"feed 受保护 LRU：保护 %lu 项，清理 %ld 项，当前 %.1f MB",
		(unsigned long)[protected count], (long)removed,
		[[MHFeedCache shared] totalCacheBytes] / 1048576.0);
	return removed;
}

#pragma mark - post

- (void)post:(NSString *)name
{
	[[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}

@end
