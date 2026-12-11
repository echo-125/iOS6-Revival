#import "MHAudioCache.h"

#import "MHAPI.h"
#import "MHConfig.h"
#import "MHLog.h"

NSString *const MHAudioCacheStatusChangedNotification = @"MHAudioCacheStatusChanged";

@interface MHAudioCache ()
@property (nonatomic, strong) NSMutableDictionary *tasks;               // date -> LNKTask
@property (nonatomic, strong) NSMutableDictionary *progress;            // date -> NSNumber
@property (nonatomic, strong) NSMutableDictionary *verified;            // date -> NSNumber(BOOL)
@property (nonatomic, strong) NSMutableDictionary *pendingCompletions;  // date -> NSMutableArray
@property (nonatomic, strong) NSMutableSet *recovering416;              // 正在做 416 恢复的 date
@end

@implementation MHAudioCache

static MHAudioCache *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHAudioCache class]) {
		if (gShared == nil)
			gShared = [[MHAudioCache alloc] init];
		return gShared;
	}
}

- (id)init
{
	self = [super init];
	if (self) {
		_tasks = [NSMutableDictionary dictionary];
		_progress = [NSMutableDictionary dictionary];
		_verified = [NSMutableDictionary dictionary];
		_pendingCompletions = [NSMutableDictionary dictionary];
		_recovering416 = [NSMutableSet set];
		[[NSFileManager defaultManager] createDirectoryAtPath:MHAudioCacheDirectory
			withIntermediateDirectories:YES attributes:nil error:NULL];
	}
	return self;
}

- (NSString *)pathForDate:(NSString *)date
{
	if ([date length] == 0 ||
		[date rangeOfString:@"/"].location != NSNotFound ||
		[date rangeOfString:@".."].location != NSNotFound)
		return nil;
	return [MHAudioCacheDirectory stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", date]];
}

- (NSString *)tmpPathForDate:(NSString *)date
{
	NSString *p = [self pathForDate:date];
	return p ? [p stringByAppendingString:@".tmp"] : nil;
}

- (void)finishDate:(NSString *)date path:(NSString *)path error:(NSError *)error
{
	NSArray *callbacks = nil;
	@synchronized (self) {
		callbacks = [_pendingCompletions[date] copy];
		[_pendingCompletions removeObjectForKey:date];
	}
	[[NSNotificationCenter defaultCenter] postNotificationName:MHAudioCacheStatusChangedNotification
		object:self];
	for (MHAudioCacheCompletionBlock cb in callbacks) {
		cb(path, error);
	}
}

- (long long)cachedSizeForDate:(NSString *)date
{
	NSString *p = [self pathForDate:date];
	if (p == nil)
		return -1;
	return [MHAPI fileSizeAtPath:p];
}

- (BOOL)isCachedForDate:(NSString *)date
{
	return [self cachedSizeForDate:date] > 0;
}

- (BOOL)isVerifiedForDate:(NSString *)date
{
	@synchronized (self) {
		return [_verified[date] boolValue];
	}
}

- (void)markVerified:(BOOL)verified forDate:(NSString *)date
{
	if ([date length] == 0)
		return;
	@synchronized (self) {
		_verified[date] = @(verified);
	}
}

- (BOOL)isDownloadingForDate:(NSString *)date
{
	@synchronized (self) {
		return _tasks[date] != nil;
	}
}

- (double)progressForDate:(NSString *)date
{
	@synchronized (self) {
		return [_progress[date] doubleValue];
	}
}

- (NSString *)statusLabelForDate:(NSString *)date
{
	if ([self isDownloadingForDate:date])
		return [NSString stringWithFormat:@"下载中 %.0f%%", [self progressForDate:date] * 100];

	long long size = [self cachedSizeForDate:date];
	if (size > 0)
		return [NSString stringWithFormat:@"已离线 %@", MHFormatBytes(size)];
	return @"未缓存";
}

#pragma mark - 校验

// 严格校验：大小与 sha256 都必须与服务端元信息一致。
// 元信息缺 sha256 时退化为只比大小（旧版服务端兼容路径）。
- (BOOL)verifyFileAtPath:(NSString *)path
                    meta:(MHAudioMeta *)meta
                  reason:(NSString **)outReason
{
	long long actualSize = [MHAPI fileSizeAtPath:path];
	if (actualSize <= 0) {
		if (outReason)
			*outReason = @"文件不存在或为空";
		return NO;
	}

	if (meta.sizeBytes > 0 && actualSize != meta.sizeBytes) {
		if (outReason)
			*outReason = [NSString stringWithFormat:@"大小不符（本地 %lld / 服务端 %lld）",
				actualSize, meta.sizeBytes];
		return NO;
	}

	if ([meta.sha256 length] == 64) {
		NSString *actual = [MHAPI sha256OfFileAtPath:path];
		if (actual == nil) {
			if (outReason)
				*outReason = @"无法计算 sha256";
			return NO;
		}
		if (![actual isEqualToString:[meta.sha256 lowercaseString]]) {
			if (outReason)
				*outReason = [NSString stringWithFormat:@"sha256 不符（本地 %.8s… / 服务端 %.8s…）",
					[actual UTF8String], [meta.sha256 UTF8String]];
			return NO;
		}
	}

	return YES;
}

#pragma mark - 下载

- (void)ensureAudioForDate:(NSString *)date
                      meta:(MHAudioMeta *)meta
                  progress:(MHAudioCacheProgressBlock)progress
                completion:(MHAudioCacheCompletionBlock)completion
{
	NSString *path = [self pathForDate:date];
	if ([date length] == 0 || path == nil) {
		if (completion)
			completion(nil, [NSError errorWithDomain:MHAPIErrorDomain code:MHAPIErrorCodeNotConfigured
				userInfo:@{NSLocalizedDescriptionKey: @"缺少或非法的日期"}]);
		return;
	}

	NSString *tmpPath = [self tmpPathForDate:date];
	long long existing = [MHAPI fileSizeAtPath:path];

	// 已有正式文件：先严格校验。通过就直接复用，不重复下载。
	if (existing > 0 && meta != nil) {
		NSString *reason = nil;
		if ([self verifyFileAtPath:path meta:meta reason:&reason]) {
			if (![self isVerifiedForDate:date]) {
				MHLog(@"audio cache hit + verified: %@ (%lld B)", date, existing);
				[self markVerified:YES forDate:date];
			}
			[[NSFileManager defaultManager] removeItemAtPath:tmpPath error:NULL];
			if (completion)
				completion(path, nil);
			return;
		}

		// 校验失败：删掉重下。文件可能是被旧缓存污染过的。
		MHLog(@"audio 校验失败，删除重下: %@ 原因=%@", date, reason ?: @"unknown");
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		[[NSFileManager defaultManager] removeItemAtPath:tmpPath error:NULL];
		[self markVerified:NO forDate:date];
		existing = 0;
	}

	BOOL alreadyDownloading = NO;
	@synchronized (self) {
		if (completion != nil) {
			NSMutableArray *list = _pendingCompletions[date];
			if (list == nil) {
				list = [NSMutableArray array];
				_pendingCompletions[date] = list;
			}
			[list addObject:[completion copy]];
		}
		if (_tasks[date] != nil)
			alreadyDownloading = YES;
	}
	if (alreadyDownloading) {
		MHLog(@"audio 下载已在进行中，合并回调: %@", date);
		return;
	}

	// 续传起点：
	//   - 若 meta == nil 且正式路径存在残留分片（如 416 自测/历史残留），迁到 .tmp 走续传；
	//   - 若 .tmp 已有部分分片，从中继续（仅当 meta == nil 或大小小于目标时）。
	NSFileManager *fm = [NSFileManager defaultManager];
	if (existing > 0 && meta == nil) {
		[fm removeItemAtPath:tmpPath error:NULL];
		if (![fm moveItemAtPath:path toPath:tmpPath error:NULL])
			[fm removeItemAtPath:path error:NULL];
	}
	long long tmpSize = [MHAPI fileSizeAtPath:tmpPath];
	long long resumeFrom = 0;
	if (tmpSize > 0) {
		if (meta == nil || (meta.sizeBytes > 0 && tmpSize < meta.sizeBytes))
			resumeFrom = tmpSize;
		else
			[fm removeItemAtPath:tmpPath error:NULL];
	}

	[self startDownloadForDate:date meta:meta toTmpPath:tmpPath finalPath:path
		resumeFrom:resumeFrom progress:progress];
}

- (void)startDownloadForDate:(NSString *)date
                        meta:(MHAudioMeta *)meta
                   toTmpPath:(NSString *)tmpPath
                   finalPath:(NSString *)path
                  resumeFrom:(long long)resumeFrom
                    progress:(MHAudioCacheProgressBlock)progress
{
	MHLog(@"audio download start: %@ resumeFrom=%lld version=%.8s",
		date, resumeFrom, [meta.sha256 length] >= 8 ? [meta.sha256 UTF8String] : "-");

	__block LNKTask *task = nil;
	task = [[MHAPI shared] downloadAudioForDate:date toPath:tmpPath resumeFrom:resumeFrom
		servedURL:meta.url etag:meta.etag
		progress:^(long long received, long long expected) {
			double fraction = 0;
			if (expected > 0) {
				long long total = resumeFrom + expected;
				fraction = total > 0 ? (double)(resumeFrom + received) / (double)total : 0;
			}
			@synchronized (self) {
				_progress[date] = @(fraction);
			}
			if (progress)
				progress(fraction, resumeFrom + received, expected + resumeFrom);
		}
		completion:^(NSString *savedPath, NSError *error) {
			@synchronized (self) {
				[_tasks removeObjectForKey:date];
				[_progress removeObjectForKey:date];
			}

			NSFileManager *fm = [NSFileManager defaultManager];
			if (error != nil) {
				// HTTP 416：本地残留分片比服务端文件还大，Range 越界。
				// 删除残留、去掉 Range，整份重下一次（只恢复一次，避免死循环）。
				NSNumber *st = error.userInfo[@"LNKHTTPStatus"];
				BOOL shouldRecover416 = NO;
				@synchronized (self) {
					if (st != nil && [st integerValue] == 416 &&
						![_recovering416 containsObject:date]) {
						[_recovering416 addObject:date];
						shouldRecover416 = YES;
					}
				}
				if (shouldRecover416) {
					[fm removeItemAtPath:tmpPath error:NULL];
					[fm removeItemAtPath:path error:NULL];
					[self markVerified:NO forDate:date];
					MHLog(@"audio 416 恢复：删除残留并整份重下 %@", date);
					[self startDownloadForDate:date meta:meta toTmpPath:tmpPath
						finalPath:path resumeFrom:0 progress:progress];
					return;
				}
				@synchronized (self) {
					[_recovering416 removeObject:date];
				}
				// 取消或失败时清掉已损坏的 .tmp，绝不留在正式路径误导缓存判据。
				if ([error.domain isEqualToString:LNKErrorDomain] && error.code == LNKErrorCodeCancelled)
					[fm removeItemAtPath:tmpPath error:NULL];
				MHLog(@"audio download FAILED: %@ err=%@", date, [MHAPI messageForError:error]);
				[self finishDate:date path:nil error:error];
				return;
			}

			@synchronized (self) {
				[_recovering416 removeObject:date];
			}

			long long finalSize = [MHAPI fileSizeAtPath:savedPath];
			MHLog(@"audio download done: %@ size=%lld", date, finalSize);

			// 严格校验：不匹配就删 tmp 文件并报错，绝不把坏文件放到正式路径。
			if (meta != nil) {
				NSString *reason = nil;
				if (![self verifyFileAtPath:savedPath meta:meta reason:&reason]) {
					[fm removeItemAtPath:savedPath error:NULL];
					[self markVerified:NO forDate:date];
					MHLog(@"audio 下载后校验失败，已删除: %@ 原因=%@", date, reason ?: @"unknown");

					NSError *verifyError = [NSError errorWithDomain:MHAPIErrorDomain
						code:MHAPIErrorCodeBadJSON
						userInfo:@{NSLocalizedDescriptionKey:
							[NSString stringWithFormat:@"音频校验失败：%@",
								reason ?: @"内容不匹配"]}];
					[self finishDate:date path:nil error:verifyError];
					return;
				}
				[self markVerified:YES forDate:date];
				MHLog(@"audio 校验通过: %@ sha256 与 size 均与服务端一致", date);
			} else if (finalSize <= 0) {
				[fm removeItemAtPath:savedPath error:NULL];
				[self finishDate:date path:nil error:[NSError errorWithDomain:MHAPIErrorDomain
					code:MHAPIErrorCodeBadJSON
					userInfo:@{NSLocalizedDescriptionKey: @"音频文件为空"}]];
				return;
			}

			// 原子替换到正式路径：.tmp 校验完才暴露给外部。
			[fm removeItemAtPath:path error:NULL];
			NSError *moveErr = nil;
			if (![fm moveItemAtPath:savedPath toPath:path error:&moveErr]) {
				[fm removeItemAtPath:savedPath error:NULL];
				[self finishDate:date path:nil error:moveErr ?: [NSError errorWithDomain:MHAPIErrorDomain
					code:MHAPIErrorCodeNotConfigured
					userInfo:@{NSLocalizedDescriptionKey: @"写入缓存文件失败"}]];
				return;
			}

			[self finishDate:date path:path error:nil];

			// 新音频落盘后立刻剪枝：只留最近 2 份。
			// 放在 completion 之后，保证调用方拿到路径时文件一定还在。
			[self pruneKeepingLatestCount:MHLocalCacheRetentionCount];
		}];

	if (task != nil) {
		@synchronized (self) {
			_tasks[date] = task;
		}
		[[NSNotificationCenter defaultCenter] postNotificationName:MHAudioCacheStatusChangedNotification
			object:self];
	} else {
		[self finishDate:date path:nil error:[NSError errorWithDomain:MHAPIErrorDomain
			code:MHAPIErrorCodeNotConfigured
			userInfo:@{NSLocalizedDescriptionKey: @"无法创建下载任务"}]];
	}
}

- (void)cancelDownloadForDate:(NSString *)date
{
	if ([date length] == 0)
		return;
	LNKTask *task = nil;
	@synchronized (self) {
		task = _tasks[date];
		[_tasks removeObjectForKey:date];
		[_progress removeObjectForKey:date];
	}
	[task cancel];
	if (task == nil) {
		[self finishDate:date path:nil error:[NSError errorWithDomain:LNKErrorDomain
			code:LNKErrorCodeCancelled
			userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}]];
	}
}

#pragma mark - 清理

// 只保留最近 N 份「按日期命名」的音频。
//
// 注意这里**不能**用「文件修改时间」判断：缓存文件是刚下载的，mtime 都是今天，
// 按 mtime 剪枝等于一个都删不掉。唯一可靠的是文件名里的日期本身，
// 所以按 yyyy-MM-dd 字典序倒排，从第 N+1 份开始删。
- (NSInteger)pruneKeepingLatestCount:(NSInteger)count
{
	if (count < 1)
		count = 1;

	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHAudioCacheDirectory error:NULL];
	if (names == nil)
		return 0;

	NSMutableArray *dates = [NSMutableArray array];
	for (NSString *name in names) {
		if ([name hasSuffix:@".mp3.tmp"]) {
			NSString *d = [[name stringByDeletingPathExtension] stringByDeletingPathExtension];
			if (![self isDownloadingForDate:d])
				[fm removeItemAtPath:[MHAudioCacheDirectory stringByAppendingPathComponent:name] error:NULL];
			continue;
		}
		if (![name hasSuffix:@".mp3"])
			continue;
		NSString *datePart = [name stringByDeletingPathExtension];
		// 严格校验格式，避免把用户手放的其它文件当成缓存删掉。
		if ([datePart length] != 10)
			continue;
		[dates addObject:datePart];
	}
	[dates sortUsingSelector:@selector(compare:)];

	NSInteger removed = 0;
	while ((NSInteger)[dates count] > count) {
		NSString *oldest = dates[0];
		NSString *full = [MHAudioCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.mp3", oldest]];
		if ([fm removeItemAtPath:full error:NULL]) {
			removed++;
			MHLog(@"audio prune: removed %@.mp3", oldest);
		}
		[dates removeObjectAtIndex:0];
	}
	return removed;
}

- (NSInteger)pruneOlderThanDays:(NSInteger)days
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHAudioCacheDirectory error:NULL];
	if (names == nil)
		return 0;

	NSDate *cutoff = [NSDate dateWithTimeIntervalSinceNow:-(days * 86400.0)];
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd"];

	NSInteger removed = 0;
	for (NSString *name in names) {
		if (![name hasSuffix:@".mp3"])
			continue;
		NSString *datePart = [name stringByDeletingPathExtension];
		NSDate *fileDate = [df dateFromString:datePart];
		if (fileDate == nil)
			continue;   // 文件名不合规，不动它
		if ([fileDate compare:cutoff] == NSOrderedAscending) {
			NSString *full = [MHAudioCacheDirectory stringByAppendingPathComponent:name];
			if ([fm removeItemAtPath:full error:NULL]) {
				removed++;
				MHLog(@"audio prune: removed %@", name);
			}
		}
	}
	return removed;
}

- (long long)totalCacheBytes
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHAudioCacheDirectory error:NULL];
	long long total = 0;
	for (NSString *name in names)
		total += [MHAPI fileSizeAtPath:
			[MHAudioCacheDirectory stringByAppendingPathComponent:name]];
	return total;
}

- (NSInteger)cachedFileCount
{
	NSArray *names = [[NSFileManager defaultManager]
		contentsOfDirectoryAtPath:MHAudioCacheDirectory error:NULL];
	NSInteger n = 0;
	for (NSString *name in names)
		if ([name hasSuffix:@".mp3"])
			n++;
	return n;
}

@end
