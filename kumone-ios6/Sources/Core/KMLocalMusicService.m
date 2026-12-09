#import "KMLocalMusicService.h"

#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMLyricLine.h"
#import "KMLyricParser.h"
#import "KMTrack.h"
#import "KMUnblockService.h"

NSString *const kKMLocalMusicCacheDidUpdateNotification = @"KMLocalMusicCacheDidUpdateNotification";

@implementation KMLocalLyricResult
@end

@interface KMLocalMusicService ()
@property (nonatomic, strong) dispatch_queue_t scanQueue;
@end

@implementation KMLocalMusicService

+ (instancetype)shared {
	static KMLocalMusicService *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMLocalMusicService alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_scanQueue = dispatch_queue_create("com.kumone.ios6.localmusic", NULL);
	}
	return self;
}

- (NSArray *)scanLocalTracksSync {
	NSMutableArray *result = [NSMutableArray array];
	@autoreleasepool {
		MPMediaQuery *query = [MPMediaQuery songsQuery];
		NSArray *items = [query items];
		for (MPMediaItem *item in items) {
			@autoreleasepool {
				NSURL *assetURL = [item valueForProperty:MPMediaItemPropertyAssetURL];
				if (![assetURL isKindOfClass:[NSURL class]] || [[assetURL absoluteString] length] == 0) {
					continue;
				}
				NSNumber *persistentID = [item valueForProperty:MPMediaItemPropertyPersistentID];
				if (![persistentID isKindOfClass:[NSNumber class]]) {
					continue;
				}
				NSString *title = [item valueForProperty:MPMediaItemPropertyTitle];
				if (![title isKindOfClass:[NSString class]] || [title length] == 0) {
					title = @"未知歌曲";
				}
				NSString *artist = [item valueForProperty:MPMediaItemPropertyArtist];
				if (![artist isKindOfClass:[NSString class]] || [artist length] == 0) {
					artist = @"未知歌手";
				}
				NSString *album = [item valueForProperty:MPMediaItemPropertyAlbumTitle];
				if (![album isKindOfClass:[NSString class]]) {
					album = @"";
				}
				NSNumber *durationSec = [item valueForProperty:MPMediaItemPropertyPlaybackDuration];
				NSInteger durationMs = 0;
				if ([durationSec respondsToSelector:@selector(doubleValue)]) {
					double secs = [durationSec doubleValue];
					if (secs > 0.0) {
						durationMs = (NSInteger)llround(secs * 1000.0);
					}
				}

				KMTrack *track = [[KMTrack alloc] init];
				track.trackId = 0;
				track.isLocal = YES;
				track.localPersistentID = persistentID;
				track.localAssetURL = assetURL;
				track.trackIdString = [NSString stringWithFormat:@"local:%llu",
									   [persistentID unsignedLongLongValue]];
				track.name = title;
				track.artist = artist;
				track.album = album;
				track.durationMs = durationMs;
				[result addObject:track];
			}
		}
	}
	return result;
}

- (NSString *)localMusicCacheFilePath {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *caches = ([paths count] > 0)
		? [paths objectAtIndex:0]
		: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches"];
	[[NSFileManager defaultManager] createDirectoryAtPath:caches
							  withIntermediateDirectories:YES
											   attributes:nil
													error:NULL];
	return [caches stringByAppendingPathComponent:@"local_music_cache.json"];
}

- (BOOL)hasLocalMusicCache {
	return [[NSFileManager defaultManager] fileExistsAtPath:[self localMusicCacheFilePath]];
}

- (NSUInteger)cachedLocalTrackCount {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if ([defaults objectForKey:@"kumone.localTrackCount"] != nil && [self hasLocalMusicCache]) {
		return (NSUInteger)MAX(0, [defaults integerForKey:@"kumone.localTrackCount"]);
	}
	if ([self hasLocalMusicCache]) {
		NSArray *cached = [self loadCachedLocalTracks];
		return [cached count];
	}
	return 0;
}

- (NSArray *)loadCachedLocalTracks {
	NSString *path = [self localMusicCacheFilePath];
	NSMutableArray *result = nil;
	@autoreleasepool {
		NSData *data = [NSData dataWithContentsOfFile:path];
		if ([data length] == 0) {
			return nil;
		}
		id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (![parsed isKindOfClass:[NSDictionary class]]) {
			return nil;
		}
		NSArray *rawList = [(NSDictionary *)parsed objectForKey:@"tracks"];
		if (![rawList isKindOfClass:[NSArray class]]) {
			return nil;
		}
		result = [NSMutableArray arrayWithCapacity:[rawList count]];
		for (id item in rawList) {
			@autoreleasepool {
				if (![item isKindOfClass:[NSDictionary class]]) {
					continue;
				}
				KMTrack *t = [KMTrack trackWithDictionary:item];
				if (t != nil && t.isLocal && t.localAssetURL != nil) {
					[result addObject:t];
				}
			}
		}
		[[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)[result count]
												   forKey:@"kumone.localTrackCount"];
	}
	return result;
}

- (void)clearLocalMusicCache {
	NSString *path = [self localMusicCacheFilePath];
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"kumone.localTrackCount"];
	[[NSUserDefaults standardUserDefaults] synchronize];
	dispatch_async(self.scanQueue, ^{
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		dispatch_async(dispatch_get_main_queue(), ^{
			[[NSNotificationCenter defaultCenter] postNotificationName:kKMLocalMusicCacheDidUpdateNotification
																object:self];
		});
	});
}

- (void)scanAndCacheLocalTracksWithCompletion:(void (^)(NSArray *tracks, NSError *error))completion {
	NSString *cachePath = [self localMusicCacheFilePath];
	dispatch_async(self.scanQueue, ^{
		NSArray *tracks = [self scanLocalTracksSync];
		NSUInteger count = [tracks count];
		@autoreleasepool {
			NSMutableArray *serialized = [NSMutableArray arrayWithCapacity:count];
			for (KMTrack *t in tracks) {
				@autoreleasepool {
					if ([t isKindOfClass:[KMTrack class]]) {
						[serialized addObject:[t dictionaryRepresentation]];
					}
				}
			}
			NSDictionary *payload = @{
				@"updatedAt": @([[NSDate date] timeIntervalSince1970]),
				@"tracks": serialized,
			};
			NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
			if (data != nil) {
				[data writeToFile:cachePath atomically:YES];
			}
		}
		[[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)count forKey:@"kumone.localTrackCount"];
		[[NSUserDefaults standardUserDefaults] synchronize];
		[[KMDiagnostics shared] log:@"local-music: scanned & cached %lu playable tracks",
			(unsigned long)count];
		dispatch_async(dispatch_get_main_queue(), ^{
			[[NSNotificationCenter defaultCenter] postNotificationName:kKMLocalMusicCacheDidUpdateNotification
																object:self];
			if (completion) {
				completion(tracks, nil);
			}
		});
	});
}

- (void)fetchLocalTracksWithCompletion:(void (^)(NSArray *tracks, NSError *error))completion {
	[self scanAndCacheLocalTracksWithCompletion:completion];
}

- (void)fetchLocalTrackCountWithCompletion:(void (^)(NSUInteger count))completion {
	dispatch_async(self.scanQueue, ^{
		NSUInteger count = 0;
		@autoreleasepool {
			MPMediaQuery *query = [MPMediaQuery songsQuery];
			for (MPMediaItem *item in [query items]) {
				@autoreleasepool {
					NSURL *assetURL = [item valueForProperty:MPMediaItemPropertyAssetURL];
					if ([assetURL isKindOfClass:[NSURL class]] && [[assetURL absoluteString] length] > 0) {
						count += 1;
					}
				}
			}
		}
		[[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)count forKey:@"kumone.localTrackCount"];
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) {
				completion(count);
			}
		});
	});
}

#pragma mark - 3-Tier Local Lyrics

- (NSString *)localLyricsCacheDirectory {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *caches = ([paths count] > 0)
		? [paths objectAtIndex:0]
		: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches"];
	return [caches stringByAppendingPathComponent:@"local_lyrics"];
}

- (NSString *)externalLyricsDirectory {
	return @"/var/mobile/Media/KumoneLyrics";
}

- (NSString *)cacheFilePathForPersistentID:(NSNumber *)persistentID {
	if (![persistentID respondsToSelector:@selector(unsignedLongLongValue)]) {
		return nil;
	}
	NSString *fileName = [NSString stringWithFormat:@"%llu.json",
						  [persistentID unsignedLongLongValue]];
	return [[self localLyricsCacheDirectory] stringByAppendingPathComponent:fileName];
}

- (void)clearLocalLyricsCache {
	NSString *dir = [self localLyricsCacheDirectory];
	dispatch_async(self.scanQueue, ^{
		[[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
	});
}

- (NSString *)decodeLyricData:(NSData *)data {
	if ([data length] == 0) {
		return nil;
	}
	// Strip UTF-8 BOM if present
	const unsigned char *bytes = (const unsigned char *)[data bytes];
	if ([data length] >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
		NSString *utf8Bom = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(3, [data length] - 3)]
												  encoding:NSUTF8StringEncoding];
		if (utf8Bom != nil) {
			return utf8Bom;
		}
	}
	NSString *utf8 = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	if (utf8 != nil) {
		return utf8;
	}
	NSStringEncoding gb18030 = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
	NSString *gbText = [[NSString alloc] initWithData:data encoding:gb18030];
	if (gbText != nil) {
		return gbText;
	}
	return [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

- (NSArray *)untimedLinesFromText:(NSString *)rawText {
	if (![rawText isKindOfClass:[NSString class]] || [rawText length] == 0) {
		return @[];
	}
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	NSArray *rawLines = [rawText componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	NSMutableArray *result = [NSMutableArray array];
	for (NSString *raw in rawLines) {
		NSString *line = [raw stringByTrimmingCharactersInSet:ws];
		if ([line length] == 0) {
			continue;
		}
		// Skip LRC metadata tags such as [ti:...], [ar:...], [al:...], [by:...], [offset:...]
		if ([line hasPrefix:@"["] && [line hasSuffix:@"]"] && [line rangeOfString:@":"].location != NSNotFound) {
			continue;
		}
		KMLyricLine *entry = [[KMLyricLine alloc] init];
		entry.timeMs = 0;
		entry.text = line;
		entry.translation = @"";
		[result addObject:entry];
	}
	return result;
}

- (KMLocalLyricResult *)parseText:(NSString *)text
					  sourceLabel:(NSString *)sourceLabel
							 tier:(NSInteger)tier {
	if (![text isKindOfClass:[NSString class]] || [text length] == 0) {
		return nil;
	}
	NSArray *timed = [KMLyricParser linesFromLyricResponse:@{@"lrc": @{@"lyric": text}}];
	if ([timed count] > 0) {
		KMLocalLyricResult *res = [[KMLocalLyricResult alloc] init];
		res.lines = timed;
		res.untimed = NO;
		res.sourceLabel = sourceLabel;
		res.tier = tier;
		return res;
	}
	NSArray *untimed = [self untimedLinesFromText:text];
	if ([untimed count] > 0) {
		KMLocalLyricResult *res = [[KMLocalLyricResult alloc] init];
		res.lines = untimed;
		res.untimed = YES;
		res.sourceLabel = sourceLabel;
		res.tier = tier;
		return res;
	}
	return nil;
}

- (NSString *)sanitizeFileNameComponent:(NSString *)text {
	if (![text isKindOfClass:[NSString class]]) {
		return @"";
	}
	NSCharacterSet *bad = [NSCharacterSet characterSetWithCharactersInString:@"/\\:?*\"<>|"];
	NSArray *parts = [text componentsSeparatedByCharactersInSet:bad];
	return [[parts componentsJoinedByString:@"_"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (KMLocalLyricResult *)loadTier1ForTrack:(KMTrack *)track {
	// 1a. Cached matched/parsed JSON by persistentID
	NSString *cachePath = [self cacheFilePathForPersistentID:track.localPersistentID];
	if ([cachePath length] > 0) {
		NSData *data = [NSData dataWithContentsOfFile:cachePath];
		if ([data length] > 0) {
			id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
			if ([obj isKindOfClass:[NSDictionary class]]) {
				id rawLines = [(NSDictionary *)obj objectForKey:@"lines"];
				if ([rawLines isKindOfClass:[NSArray class]] && [(NSArray *)rawLines count] > 0) {
					NSMutableArray *lines = [NSMutableArray arrayWithCapacity:[(NSArray *)rawLines count]];
					for (id row in (NSArray *)rawLines) {
						KMLyricLine *line = [KMLyricLine lineWithArray:row];
						if (line != nil) {
							[lines addObject:line];
						}
					}
					if ([lines count] > 0) {
						KMLocalLyricResult *res = [[KMLocalLyricResult alloc] init];
						res.lines = lines;
						res.untimed = [[(NSDictionary *)obj objectForKey:@"untimed"] boolValue];
						NSString *savedLabel = [(NSDictionary *)obj objectForKey:@"sourceLabel"];
						res.sourceLabel = ([savedLabel isKindOfClass:[NSString class]] && [savedLabel length] > 0)
							? savedLabel
							: @"本地音乐 · 匹配歌词";
						res.tier = 1;
						return res;
					}
				}
			}
		}
	}

	// 1b. External LRC files under /var/mobile/Media/KumoneLyrics/
	NSString *extDir = [self externalLyricsDirectory];
	NSFileManager *fm = [NSFileManager defaultManager];
	BOOL isDir = NO;
	if (![fm fileExistsAtPath:extDir isDirectory:&isDir] || !isDir) {
		return nil;
	}

	NSString *title = [track.name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
	NSString *artist = [track.artist stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
	NSString *cleanTitle = [self sanitizeFileNameComponent:title];
	NSString *cleanArtist = [self sanitizeFileNameComponent:artist];

	NSMutableArray *candidates = [NSMutableArray array];
	if ([cleanArtist length] > 0 && ![artist isEqualToString:@"未知歌手"] && [cleanTitle length] > 0) {
		[candidates addObject:[NSString stringWithFormat:@"%@ - %@.lrc", cleanArtist, cleanTitle]];
		[candidates addObject:[NSString stringWithFormat:@"%@-%@.lrc", cleanArtist, cleanTitle]];
	}
	if ([cleanTitle length] > 0) {
		[candidates addObject:[NSString stringWithFormat:@"%@.lrc", cleanTitle]];
	}

	for (NSString *fileName in candidates) {
		NSString *fullPath = [extDir stringByAppendingPathComponent:fileName];
		if ([fm fileExistsAtPath:fullPath]) {
			NSData *data = [NSData dataWithContentsOfFile:fullPath];
			NSString *text = [self decodeLyricData:data];
			KMLocalLyricResult *parsed = [self parseText:text sourceLabel:@"本地音乐 · 外挂歌词" tier:1];
			if (parsed != nil) {
				return parsed;
			}
		}
	}
	return nil;
}

- (KMLocalLyricResult *)loadTier2EmbeddedForTrack:(KMTrack *)track {
	__block NSString *embedded = nil;
	@autoreleasepool {
		if (track.localPersistentID != nil) {
			MPMediaQuery *query = [MPMediaQuery songsQuery];
			MPMediaPropertyPredicate *pred =
				[MPMediaPropertyPredicate predicateWithValue:track.localPersistentID
												 forProperty:MPMediaItemPropertyPersistentID];
			[query addFilterPredicate:pred];
			NSArray *items = [query items];
			MPMediaItem *item = ([items count] > 0) ? [items objectAtIndex:0] : nil;
			id val = [item valueForProperty:MPMediaItemPropertyLyrics];
			if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
				embedded = [val copy];
			}
		}
		if ([embedded length] == 0 && track.localAssetURL != nil) {
			AVURLAsset *asset = [AVURLAsset URLAssetWithURL:track.localAssetURL options:nil];
			NSString *assetLyrics = [asset lyrics];
			if ([assetLyrics isKindOfClass:[NSString class]] && [assetLyrics length] > 0) {
				embedded = [assetLyrics copy];
			}
		}
	}
	if ([embedded length] == 0) {
		return nil;
	}
	return [self parseText:embedded sourceLabel:@"本地音乐 · 内嵌歌词" tier:2];
}

- (void)saveMatchedLyrics:(NSArray *)lines
			  sourceLabel:(NSString *)sourceLabel
		  forPersistentID:(NSNumber *)persistentID {
	if ([lines count] == 0) {
		return;
	}
	NSString *path = [self cacheFilePathForPersistentID:persistentID];
	if ([path length] == 0) {
		return;
	}
	NSMutableArray *serialized = [NSMutableArray arrayWithCapacity:[lines count]];
	for (KMLyricLine *line in lines) {
		[serialized addObject:@[
			@(line.timeMs),
			line.text ?: @"",
			line.translation ?: @"",
		]];
	}
	NSDictionary *payload = @{
		@"untimed": @NO,
		@"sourceLabel": sourceLabel ?: @"本地音乐 · 匹配歌词",
		@"lines": serialized,
	};
	NSString *dir = [self localLyricsCacheDirectory];
	dispatch_async(self.scanQueue, ^{
		@autoreleasepool {
			[[NSFileManager defaultManager] createDirectoryAtPath:dir
									  withIntermediateDirectories:YES
													   attributes:nil
															error:NULL];
			NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
			if ([data length] > 0) {
				[data writeToFile:path atomically:YES];
			}
		}
	});
}

- (KMTrack *)bestOnlineMatchForLocalTrack:(KMTrack *)localTrack fromCandidates:(NSArray *)candidates {
	if ([candidates count] == 0) {
		return nil;
	}
	NSString *targetTitle = [localTrack.name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
	NSString *targetArtist = [localTrack.artist stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
	BOOL hasArtist = ([targetArtist length] > 0 && ![targetArtist isEqualToString:@"未知歌手"]);

	for (KMTrack *cand in candidates) {
		if (![cand isKindOfClass:[KMTrack class]] || cand.trackId <= 0) {
			continue;
		}
		if (localTrack.durationMs > 0 && cand.durationMs > 0) {
			long diff = labs((long)(cand.durationMs - localTrack.durationMs));
			if (diff > 5000) {
				continue;
			}
		}
		if (hasArtist) {
			if ([KMUnblockService matchesTrackName:targetTitle
											artist:targetArtist
										durationMs:localTrack.durationMs
									candidateTitle:cand.name
								   candidateArtist:cand.artist
							   candidateDurationMs:cand.durationMs]) {
				return cand;
			}
		} else {
			NSString *candTitle = [cand.name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
			if ([candTitle compare:targetTitle options:NSCaseInsensitiveSearch] == NSOrderedSame ||
				[candTitle rangeOfString:targetTitle options:NSCaseInsensitiveSearch].location != NSNotFound ||
				[targetTitle rangeOfString:candTitle options:NSCaseInsensitiveSearch].location != NSNotFound) {
				return cand;
			}
		}
	}
	return nil;
}

- (void)fetchLyricsForLocalTrack:(KMTrack *)track
					  completion:(void (^)(KMLocalLyricResult *result))completion {
	if (track == nil || !track.isLocal) {
		KMLocalLyricResult *empty = [[KMLocalLyricResult alloc] init];
		empty.sourceLabel = @"本地音乐";
		if (completion) completion(empty);
		return;
	}

	dispatch_async(self.scanQueue, ^{
		@autoreleasepool {
			KMLocalLyricResult *tier1 = [self loadTier1ForTrack:track];
			if (tier1 != nil) {
				[[KMDiagnostics shared] log:@"local-lyric: tier1 hit (%lu lines) for %@",
					(unsigned long)[tier1.lines count], track.name ?: @""];
				dispatch_async(dispatch_get_main_queue(), ^{
					if (completion) completion(tier1);
				});
				return;
			}

			KMLocalLyricResult *tier2 = [self loadTier2EmbeddedForTrack:track];
			if (tier2 != nil) {
				[[KMDiagnostics shared] log:@"local-lyric: tier2 embedded hit (%lu lines, untimed=%d) for %@",
					(unsigned long)[tier2.lines count], tier2.untimed ? 1 : 0, track.name ?: @""];
				dispatch_async(dispatch_get_main_queue(), ^{
					if (completion) completion(tier2);
				});
				return;
			}
		}

		// Tier 3: online NetEase search + lyric fetch + persist to local_lyrics/<persistentID>.json
		dispatch_async(dispatch_get_main_queue(), ^{
			NSString *title = [track.name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
			NSString *artist = [track.artist stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
			if ([title length] == 0 || [title isEqualToString:@"未知歌曲"]) {
				KMLocalLyricResult *empty = [[KMLocalLyricResult alloc] init];
				empty.sourceLabel = @"本地音乐";
				if (completion) completion(empty);
				return;
			}
			NSString *keywords = ([artist length] > 0 && ![artist isEqualToString:@"未知歌手"])
				? [NSString stringWithFormat:@"%@ %@", title, artist]
				: title;

			[[KMAPIClient sharedClient] searchWithKeywords:keywords
													  type:KMSearchTypeSong
													 limit:5
													offset:0
												completion:^(NSArray *items, BOOL hasMore, NSError *error) {
				(void)hasMore;
				KMTrack *matched = (error == nil) ? [self bestOnlineMatchForLocalTrack:track fromCandidates:items] : nil;
				if (matched == nil) {
					KMLocalLyricResult *empty = [[KMLocalLyricResult alloc] init];
					empty.sourceLabel = @"本地音乐";
					if (completion) completion(empty);
					return;
				}
				[[KMAPIClient sharedClient] fetchLyricForTrackId:matched.trackId
													  completion:^(NSArray *lines, NSError *lyricError) {
					if (lyricError == nil && [lines count] > 0) {
						[self saveMatchedLyrics:lines
									sourceLabel:@"本地音乐 · 匹配歌词"
								forPersistentID:track.localPersistentID];
						[[KMDiagnostics shared] log:@"local-lyric: tier3 matched id=%lld (%lu lines) for %@",
							matched.trackId, (unsigned long)[lines count], track.name ?: @""];
						KMLocalLyricResult *res = [[KMLocalLyricResult alloc] init];
						res.lines = lines;
						res.untimed = NO;
						res.sourceLabel = @"本地音乐 · 匹配歌词";
						res.tier = 3;
						if (completion) completion(res);
					} else {
						KMLocalLyricResult *empty = [[KMLocalLyricResult alloc] init];
						empty.sourceLabel = @"本地音乐";
						if (completion) completion(empty);
					}
				}];
			}];
		});
	});
}

@end
