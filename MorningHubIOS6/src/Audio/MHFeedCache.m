#import "MHFeedCache.h"

#import "MHAPI.h"
#import "MHLog.h"

NSString *const MHFeedCacheStatusChangedNotification = @"MHFeedCacheStatusChanged";
NSString *const MHFeedAudioCacheDirectory =
	@"/var/mobile/Library/Caches/MorningHub/feeds_audio";

@interface MHFeedCache ()
@property (nonatomic, strong) NSMutableDictionary *tasks;               // episodeId -> LNKTask
@property (nonatomic, strong) NSMutableDictionary *progress;            // episodeId -> NSNumber
@property (nonatomic, strong) NSMutableDictionary *pendingCompletions;  // episodeId -> NSMutableArray
@property (nonatomic, strong) NSMutableSet *recovering416;              // 正在做 416 恢复的 episodeId
@end

@implementation MHFeedCache

static MHFeedCache *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHFeedCache class]) {
		if (gShared == nil)
			gShared = [[MHFeedCache alloc] init];
		return gShared;
	}
}

- (id)init
{
	self = [super init];
	if (self) {
		_tasks = [NSMutableDictionary dictionary];
		_progress = [NSMutableDictionary dictionary];
		_pendingCompletions = [NSMutableDictionary dictionary];
		_recovering416 = [NSMutableSet set];
		[[NSFileManager defaultManager] createDirectoryAtPath:MHFeedAudioCacheDirectory
			withIntermediateDirectories:YES attributes:nil error:NULL];
	}
	return self;
}

- (NSString *)pathForEpisode:(NSString *)episodeId
{
	if ([episodeId length] == 0 ||
		[episodeId rangeOfString:@"/"].location != NSNotFound ||
		[episodeId rangeOfString:@".."].location != NSNotFound)
		return nil;
	return [MHFeedAudioCacheDirectory stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", episodeId]];
}

- (NSString *)tmpPathForEpisode:(NSString *)episodeId
{
	NSString *p = [self pathForEpisode:episodeId];
	return p ? [p stringByAppendingString:@".tmp"] : nil;
}

- (void)finishEpisode:(NSString *)episodeId path:(NSString *)path error:(NSError *)error
{
	NSArray *callbacks = nil;
	@synchronized (self) {
		callbacks = [_pendingCompletions[episodeId] copy];
		[_pendingCompletions removeObjectForKey:episodeId];
	}
	[[NSNotificationCenter defaultCenter] postNotificationName:MHFeedCacheStatusChangedNotification
		object:self];
	for (MHFeedCacheCompletionBlock cb in callbacks) {
		cb(path, error);
	}
}

- (long long)cachedSizeForEpisode:(NSString *)episodeId
{
	NSString *p = [self pathForEpisode:episodeId];
	return p ? [MHAPI fileSizeAtPath:p] : -1;
}

- (BOOL)isCachedForEpisode:(NSString *)episodeId
{
	return [self cachedSizeForEpisode:episodeId] > 0;
}

- (BOOL)isDownloadingForEpisode:(NSString *)episodeId
{
	@synchronized (self) {
		return _tasks[episodeId] != nil;
	}
}

- (double)progressForEpisode:(NSString *)episodeId
{
	@synchronized (self) {
		return [_progress[episodeId] doubleValue];
	}
}

- (NSString *)statusLabelForEpisode:(NSString *)episodeId
{
	if ([self isDownloadingForEpisode:episodeId])
		return [NSString stringWithFormat:@"下载中 %.0f%%", [self progressForEpisode:episodeId] * 100];
	long long size = [self cachedSizeForEpisode:episodeId];
	if (size > 0)
		return [NSString stringWithFormat:@"已离线 %@", MHFormatBytes(size)];
	return @"未缓存";
}

- (void)ensureAudioForEpisode:(NSString *)episodeId
                          meta:(MHFeedEpisode *)episode
                      progress:(MHFeedCacheProgressBlock)progress
                    completion:(MHFeedCacheCompletionBlock)completion
{
	NSString *path = [self pathForEpisode:episodeId];
	if ([episodeId length] == 0 || path == nil) {
		if (completion)
			completion(nil, [NSError errorWithDomain:MHAPIErrorDomain code:MHAPIErrorCodeNotConfigured
				userInfo:@{NSLocalizedDescriptionKey: @"缺少或非法的 episode_id"}]);
		return;
	}

	NSString *tmpPath = [self tmpPathForEpisode:episodeId];
	long long existing = [MHAPI fileSizeAtPath:path];
	long long expected = episode ? episode.audioSizeBytes : -1;

	// 已有正式文件：大小匹配即复用（feed 音频没有 sha256，契约只要求校验 size_bytes）。
	if (existing > 0 && (expected <= 0 || existing == expected)) {
		MHLog(@"feed audio cache hit: %@ (%lld B)", episodeId, existing);
		[[NSFileManager defaultManager] removeItemAtPath:tmpPath error:NULL];
		if (completion)
			completion(path, nil);
		return;
	}
	if (existing > 0) {
		MHLog(@"feed audio 大小不符，删除重下: %@ 本地=%lld 期望=%lld",
			episodeId, existing, expected);
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		[[NSFileManager defaultManager] removeItemAtPath:tmpPath error:NULL];
		existing = 0;
	}

	BOOL alreadyDownloading = NO;
	@synchronized (self) {
		if (completion != nil) {
			NSMutableArray *list = _pendingCompletions[episodeId];
			if (list == nil) {
				list = [NSMutableArray array];
				_pendingCompletions[episodeId] = list;
			}
			[list addObject:[completion copy]];
		}
		if (_tasks[episodeId] != nil)
			alreadyDownloading = YES;
	}
	if (alreadyDownloading) {
		MHLog(@"feed audio 下载已在进行中，合并回调: %@", episodeId);
		return;
	}

	long long tmpSize = [MHAPI fileSizeAtPath:tmpPath];
	long long resumeFrom = 0;
	if (tmpSize > 0) {
		if (expected <= 0 || tmpSize < expected)
			resumeFrom = tmpSize;
		else
			[[NSFileManager defaultManager] removeItemAtPath:tmpPath error:NULL];
	}

	[self startDownloadForEpisode:episodeId meta:episode toTmpPath:tmpPath finalPath:path
		resumeFrom:resumeFrom progress:progress];
}

- (void)startDownloadForEpisode:(NSString *)episodeId
                           meta:(MHFeedEpisode *)episode
                      toTmpPath:(NSString *)tmpPath
                      finalPath:(NSString *)path
                     resumeFrom:(long long)resumeFrom
                       progress:(MHFeedCacheProgressBlock)progress
{
	long long expected = episode ? episode.audioSizeBytes : -1;
	__block LNKTask *task = nil;
	task = [[MHAPI shared] downloadFeedAudio:episodeId toPath:tmpPath resumeFrom:resumeFrom
		servedURL:(episode ? episode.audioURL : @"") etag:(episode ? episode.audioEtag : @"")
		progress:^(long long received, long long exp) {
			double fraction = 0;
			if (exp > 0) {
				long long total = resumeFrom + exp;
				fraction = total > 0 ? (double)(resumeFrom + received) / (double)total : 0;
			}
			@synchronized (self) {
				_progress[episodeId] = @(fraction);
			}
			if (progress)
				progress(fraction, resumeFrom + received, exp + resumeFrom);
		}
		completion:^(NSString *savedPath, NSError *error) {
			@synchronized (self) {
				[_tasks removeObjectForKey:episodeId];
				[_progress removeObjectForKey:episodeId];
			}
			NSFileManager *fm = [NSFileManager defaultManager];
			if (error != nil) {
				// HTTP 416：删除本地越界残留分片，去掉 Range 整份重下一次。
				NSNumber *st = error.userInfo[@"LNKHTTPStatus"];
				BOOL shouldRecover416 = NO;
				@synchronized (self) {
					if (st != nil && [st integerValue] == 416 &&
						![_recovering416 containsObject:episodeId]) {
						[_recovering416 addObject:episodeId];
						shouldRecover416 = YES;
					}
				}
				if (shouldRecover416) {
					[fm removeItemAtPath:tmpPath error:NULL];
					[fm removeItemAtPath:path error:NULL];
					MHLog(@"feed audio 416 恢复：删除残留并整份重下 %@", episodeId);
					[self startDownloadForEpisode:episodeId meta:episode toTmpPath:tmpPath
						finalPath:path resumeFrom:0 progress:progress];
					return;
				}
				@synchronized (self) {
					[_recovering416 removeObject:episodeId];
				}
				if ([error.domain isEqualToString:LNKErrorDomain] && error.code == LNKErrorCodeCancelled)
					[fm removeItemAtPath:tmpPath error:NULL];
				MHLog(@"feed audio FAILED: %@ err=%@", episodeId, [MHAPI messageForError:error]);
				[self finishEpisode:episodeId path:nil error:error];
				return;
			}
			@synchronized (self) {
				[_recovering416 removeObject:episodeId];
			}

			long long finalSize = [MHAPI fileSizeAtPath:savedPath];
			// 严格校验 size_bytes。
			if (finalSize <= 0 || (expected > 0 && finalSize != expected)) {
				[fm removeItemAtPath:savedPath error:NULL];
				MHLog(@"feed audio 校验失败，已删除: %@ 本地=%lld 期望=%lld",
					episodeId, finalSize, expected);
				NSError *verifyError = [NSError errorWithDomain:MHAPIErrorDomain
					code:MHAPIErrorCodeBadJSON
					userInfo:@{NSLocalizedDescriptionKey:
						[NSString stringWithFormat:@"音频校验失败：大小 %lld != %lld", finalSize, expected]}];
				[self finishEpisode:episodeId path:nil error:verifyError];
				return;
			}

			[fm removeItemAtPath:path error:NULL];
			NSError *moveErr = nil;
			if (![fm moveItemAtPath:savedPath toPath:path error:&moveErr]) {
				[fm removeItemAtPath:savedPath error:NULL];
				[self finishEpisode:episodeId path:nil error:moveErr ?: [NSError errorWithDomain:MHAPIErrorDomain
					code:MHAPIErrorCodeNotConfigured
					userInfo:@{NSLocalizedDescriptionKey: @"写入缓存文件失败"}]];
				return;
			}
			MHLog(@"feed audio done: %@ size=%lld", episodeId, finalSize);
			[self finishEpisode:episodeId path:path error:nil];
		}];

	if (task != nil) {
		@synchronized (self) {
			_tasks[episodeId] = task;
		}
		[[NSNotificationCenter defaultCenter] postNotificationName:MHFeedCacheStatusChangedNotification
			object:self];
	} else {
		[self finishEpisode:episodeId path:nil error:[NSError errorWithDomain:MHAPIErrorDomain
			code:MHAPIErrorCodeNotConfigured
			userInfo:@{NSLocalizedDescriptionKey: @"无法创建下载任务"}]];
	}
}

- (void)cancelDownloadForEpisode:(NSString *)episodeId
{
	if ([episodeId length] == 0)
		return;
	LNKTask *task = nil;
	@synchronized (self) {
		task = _tasks[episodeId];
		[_tasks removeObjectForKey:episodeId];
		[_progress removeObjectForKey:episodeId];
	}
	[task cancel];
	if (task == nil) {
		[self finishEpisode:episodeId path:nil error:[NSError errorWithDomain:LNKErrorDomain
			code:LNKErrorCodeCancelled
			userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}]];
	}
}

- (BOOL)removeAudioForEpisode:(NSString *)episodeId
{
	NSString *p = [self pathForEpisode:episodeId];
	if (p == nil)
		return NO;
	[[NSFileManager defaultManager] removeItemAtPath:[self tmpPathForEpisode:episodeId] error:NULL];
	BOOL ok = [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
	if (ok) {
		[[NSNotificationCenter defaultCenter] postNotificationName:MHFeedCacheStatusChangedNotification
			object:self];
	}
	return ok;
}

#pragma mark - 受保护 LRU

- (NSInteger)pruneProtecting:(NSSet *)protectedIds maxBytes:(long long)maxBytes
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHFeedAudioCacheDirectory error:NULL];
	if (names == nil)
		return 0;

	// 清理非活跃下载的孤儿 .tmp 文件，避免残留占用空间。
	for (NSString *name in names) {
		if (![name hasSuffix:@".mp3.tmp"])
			continue;
		NSString *eid = [[name stringByDeletingPathExtension] stringByDeletingPathExtension];
		if (![self isDownloadingForEpisode:eid]) {
			[fm removeItemAtPath:[MHFeedAudioCacheDirectory stringByAppendingPathComponent:name] error:NULL];
		}
	}

	// 收集 mp3 与其 mtime，总容量。
	NSMutableArray *entries = [NSMutableArray array];
	long long total = 0;
	for (NSString *name in names) {
		if (![name hasSuffix:@".mp3"])
			continue;
		NSString *full = [MHFeedAudioCacheDirectory stringByAppendingPathComponent:name];
		NSDictionary *attr = [fm attributesOfItemAtPath:full error:NULL];
		NSDate *mtime = attr[NSFileModificationDate] ?: [NSDate distantPast];
		long long size = [MHAPI fileSizeAtPath:full];
		total += size;
		NSString *eid = [name stringByDeletingPathExtension];
		[entries addObject:@{@"name": name, @"path": full, @"mtime": mtime,
			@"size": @(size), @"id": eid}];
	}

	if (total <= maxBytes)
		return 0;

	// 按 mtime 从旧到新排序，删非保护项直到 <= 上限。
	[entries sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
		return [a[@"mtime"] compare:b[@"mtime"]];
	}];

	NSInteger removed = 0;
	for (NSDictionary *e in entries) {
		if (total <= maxBytes)
			break;
		if ([protectedIds containsObject:e[@"id"]]) {
			MHLog(@"feed prune: 保护不删 %@", e[@"name"]);
			continue;
		}
		if ([fm removeItemAtPath:e[@"path"] error:NULL]) {
			total -= [e[@"size"] longLongValue];
			removed++;
			MHLog(@"feed prune: removed %@", e[@"name"]);
		}
	}
	return removed;
}

- (long long)totalCacheBytes
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHFeedAudioCacheDirectory error:NULL];
	long long total = 0;
	for (NSString *name in names) {
		if (![name hasSuffix:@".mp3"])
			continue;
		total += [MHAPI fileSizeAtPath:
			[MHFeedAudioCacheDirectory stringByAppendingPathComponent:name]];
	}
	return total;
}

- (NSInteger)cachedFileCount
{
	NSArray *names = [[NSFileManager defaultManager]
		contentsOfDirectoryAtPath:MHFeedAudioCacheDirectory error:NULL];
	NSInteger n = 0;
	for (NSString *name in names)
		if ([name hasSuffix:@".mp3"])
			n++;
	return n;
}

@end
