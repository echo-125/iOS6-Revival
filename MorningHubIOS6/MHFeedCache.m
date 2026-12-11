#import "MHFeedCache.h"

#import "MHAPI.h"
#import "MHLog.h"

NSString *const MHFeedCacheStatusChangedNotification = @"MHFeedCacheStatusChanged";
NSString *const MHFeedAudioCacheDirectory =
	@"/var/mobile/Library/Caches/MorningHub/feeds_audio";

@interface MHFeedCache ()
@property (nonatomic, strong) NSMutableDictionary *tasks;      // episodeId -> LNKTask
@property (nonatomic, strong) NSMutableDictionary *progress;   // episodeId -> NSNumber
@property (nonatomic, strong) NSMutableSet *recovering416;     // 正在做 416 恢复的 episodeId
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
		_recovering416 = [NSMutableSet set];
		[[NSFileManager defaultManager] createDirectoryAtPath:MHFeedAudioCacheDirectory
			withIntermediateDirectories:YES attributes:nil error:NULL];
	}
	return self;
}

- (NSString *)pathForEpisode:(NSString *)episodeId
{
	if ([episodeId length] == 0)
		return nil;
	return [MHFeedAudioCacheDirectory stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", episodeId]];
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
	if ([episodeId length] == 0) {
		if (completion)
			completion(nil, [NSError errorWithDomain:MHAPIErrorDomain code:MHAPIErrorCodeNotConfigured
				userInfo:@{NSLocalizedDescriptionKey: @"缺少 episode_id"}]);
		return;
	}

	NSString *path = [self pathForEpisode:episodeId];
	long long existing = [MHAPI fileSizeAtPath:path];
	long long expected = episode ? episode.audioSizeBytes : -1;

	// 已有文件：大小匹配即复用（feed 音频没有 sha256，契约只要求校验 size_bytes）。
	if (existing > 0 && (expected <= 0 || existing == expected)) {
		MHLog(@"feed audio cache hit: %@ (%lld B)", episodeId, existing);
		if (completion)
			completion(path, nil);
		return;
	}
	if (existing > 0) {
		MHLog(@"feed audio 大小不符，删除重下: %@ 本地=%lld 期望=%lld",
			episodeId, existing, expected);
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		existing = 0;
	}

	if ([self isDownloadingForEpisode:episodeId])
		return;

	long long resumeFrom = existing > 0 ? existing : 0;

	__block LNKTask *task = nil;
	task = [[MHAPI shared] downloadFeedAudio:episodeId toPath:path resumeFrom:resumeFrom
		version:(episode ? episode.audioEtag : @"")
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
			if (error != nil) {
				// HTTP 416：删除本地越界残留分片，去掉 Range 整份重下一次。
				NSNumber *st = error.userInfo[@"LNKHTTPStatus"];
				if (st != nil && [st integerValue] == 416 &&
					![_recovering416 containsObject:episodeId]) {
					[_recovering416 addObject:episodeId];
					[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
					MHLog(@"feed audio 416 恢复：删除残留并整份重下 %@", episodeId);
					__weak MHFeedCache *weakSelf = self;
					[self ensureAudioForEpisode:episodeId meta:episode progress:progress
						completion:^(NSString *p2, NSError *e2) {
							[weakSelf.recovering416 removeObject:episodeId];
							if (completion) completion(p2, e2);
						}];
					return;
				}
				MHLog(@"feed audio FAILED: %@ err=%@", episodeId, [MHAPI messageForError:error]);
				if (completion) completion(nil, error);
				return;
			}
			long long finalSize = [MHAPI fileSizeAtPath:savedPath];
			// 严格校验 size_bytes。
			if (expected > 0 && finalSize != expected) {
				[[NSFileManager defaultManager] removeItemAtPath:savedPath error:NULL];
				MHLog(@"feed audio 校验失败，已删除: %@ 本地=%lld 期望=%lld",
					episodeId, finalSize, expected);
				NSError *verifyError = [NSError errorWithDomain:MHAPIErrorDomain
					code:MHAPIErrorCodeBadJSON
					userInfo:@{NSLocalizedDescriptionKey:
						[NSString stringWithFormat:@"音频校验失败：大小 %lld != %lld", finalSize, expected]}];
				if (completion) completion(nil, verifyError);
				return;
			}
			MHLog(@"feed audio done: %@ size=%lld", episodeId, finalSize);
			if (completion) completion(savedPath, nil);
		}];

	if (task != nil) {
		@synchronized (self) {
			_tasks[episodeId] = task;
		}
	}
}

- (void)cancelDownloadForEpisode:(NSString *)episodeId
{
	LNKTask *task = nil;
	@synchronized (self) {
		task = _tasks[episodeId];
		[_tasks removeObjectForKey:episodeId];
		[_progress removeObjectForKey:episodeId];
	}
	[task cancel];
}

- (BOOL)removeAudioForEpisode:(NSString *)episodeId
{
	NSString *p = [self pathForEpisode:episodeId];
	if (p == nil)
		return NO;
	return [[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
}

#pragma mark - 受保护 LRU

- (NSInteger)pruneProtecting:(NSSet *)protectedIds maxBytes:(long long)maxBytes
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *names = [fm contentsOfDirectoryAtPath:MHFeedAudioCacheDirectory error:NULL];
	if (names == nil)
		return 0;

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
