#import "LMLocalMusicService.h"
#import "LMTrack.h"
#import "LMLyricParser.h"
#import "LMLyricLine.h"
#import "LMLyricService.h"
#import "LMNetEaseProvider.h"
#import "LMStoragePaths.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import <MediaPlayer/MediaPlayer.h>

@interface LMLocalMusicService ()
@property (nonatomic, strong) NSArray *cachedTracks;
@property (nonatomic, assign) BOOL scanned;
@property (nonatomic, strong) dispatch_queue_t lyricQueue;
@end

@implementation LMLocalMusicService

+ (NSCache *)artCache {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cache = [[NSCache alloc] init];
		cache.countLimit = 120;
		// countLimit alone let 120 full-size artworks through: at 400x400 @2x
		// that is ~1.5MB each, far past the 55MB RSS ceiling. Bound by bytes.
		cache.totalCostLimit = 12 * 1024 * 1024;
	});
	return cache;
}

// Pixel cost of an artwork, in bytes, for NSCache eviction accounting.
static NSUInteger LMLocalArtCost(UIImage *image) {
	if (image == nil) return 0;
	CGFloat scale = image.scale > 0.0 ? image.scale : 1.0;
	CGFloat w = image.size.width * scale;
	CGFloat h = image.size.height * scale;
	if (w <= 0.0 || h <= 0.0) return 0;
	return (NSUInteger)(w * h * 4.0);
}

+ (instancetype)shared {
	static LMLocalMusicService *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMLocalMusicService alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_lyricQueue = dispatch_queue_create("com.lumone.ios6.local_lyric", NULL);
	}
	return self;
}

- (void)refresh {
	_scanned = NO;
	_cachedTracks = nil;
}

- (NSArray *)allLocalTracks {
	if (_scanned) {
		return self.cachedTracks ?: @[];
	}
	_scanned = YES;
	NSMutableArray *tracks = [NSMutableArray array];
	MPMediaQuery *query = [MPMediaQuery songsQuery];
	NSArray *items = [query items];
	for (MPMediaItem *item in items) {
		NSURL *asset = [item valueForProperty:MPMediaItemPropertyAssetURL];
		NSNumber *pid = [item valueForProperty:MPMediaItemPropertyPersistentID];
		if (asset == nil || pid == nil) {
			continue;
		}
		LMTrack *track = [[LMTrack alloc] init];
		track.provider = @"local";
		track.isLocal = YES;
		track.localAssetURL = asset;
		track.localPersistentID = pid;
		track.providerTrackID = [NSString stringWithFormat:@"%llu", [pid unsignedLongLongValue]];
		track.trackIdString = [NSString stringWithFormat:@"local:%llu", [pid unsignedLongLongValue]];
		NSString *title = [item valueForProperty:MPMediaItemPropertyTitle];
		track.name = [title isKindOfClass:[NSString class]] ? title : @"";
		NSString *artist = [item valueForProperty:MPMediaItemPropertyArtist];
		track.artist = [artist isKindOfClass:[NSString class]] ? artist : @"";
		NSString *album = [item valueForProperty:MPMediaItemPropertyAlbumTitle];
		track.album = [album isKindOfClass:[NSString class]] ? album : @"";
		NSNumber *dur = [item valueForProperty:MPMediaItemPropertyPlaybackDuration];
		track.durationMs = (NSInteger)([dur doubleValue] * 1000.0);
		[tracks addObject:track];
	}
	self.cachedTracks = tracks;
	LMLog(@"local: scanned %lu playable tracks", (unsigned long)[tracks count]);
	return self.cachedTracks;
}

- (NSUInteger)trackCount {
	return [[self allLocalTracks] count];
}

- (NSString *)stringFromData:(NSData *)data {
	if ([data length] == 0) return nil;
	// Strip UTF-8 BOM if present.
	const unsigned char *bytes = [data bytes];
	if ([data length] >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
		data = [data subdataWithRange:NSMakeRange(3, [data length] - 3)];
	}
	NSString *utf8 = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	if (utf8 != nil) return utf8;
	NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
	NSString *gbText = [[NSString alloc] initWithData:data encoding:gb];
	if (gbText != nil) return gbText;
	return [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}

- (NSString *)cachedLocalLyricPathForPid:(NSNumber *)pid {
	if (pid == nil) return nil;
	NSString *dir = [[LMStoragePaths shared] localLyricsDirectory];
	return [dir stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%llu.json", [pid unsignedLongLongValue]]];
}

- (NSArray *)loadCachedOnlineLyricsForPid:(NSNumber *)pid {
	NSString *path = [self cachedLocalLyricPathForPid:pid];
	if ([path length] == 0) return @[];
	NSData *data = [NSData dataWithContentsOfFile:path];
	if ([data length] == 0) return @[];
	id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
	if (![obj isKindOfClass:[NSDictionary class]]) return @[];
	NSArray *raw = [(NSDictionary *)obj objectForKey:@"lines"];
	if (![raw isKindOfClass:[NSArray class]]) return @[];
	NSMutableArray *lines = [NSMutableArray arrayWithCapacity:[raw count]];
	for (id item in raw) {
		LMLyricLine *line = [LMLyricLine lineWithArray:item];
		if (line != nil) [lines addObject:line];
	}
	return lines;
}

- (void)saveMatchedLyrics:(NSArray *)lines forPid:(NSNumber *)pid {
	if (pid == nil || [lines count] == 0) return;
	NSString *dir = [[LMStoragePaths shared] localLyricsDirectory];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
		withIntermediateDirectories:YES attributes:nil error:NULL];
	NSMutableArray *encoded = [NSMutableArray arrayWithCapacity:[lines count]];
	for (LMLyricLine *line in lines) {
		[encoded addObject:@[@(line.timeMs), line.text ?: @"", line.translation ?: @""]];
	}
	NSDictionary *payload = @{@"lines": encoded};
	NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
	NSString *path = [self cachedLocalLyricPathForPid:pid];
	if (data != nil && [path length] > 0) {
		[data writeToFile:path atomically:YES];
	}
}

- (void)clearLocalLyricsCache {
	NSString *dir = [[LMStoragePaths shared] localLyricsDirectory];
	[[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
		withIntermediateDirectories:YES attributes:nil error:NULL];
}

- (NSArray *)lyricsForLocalTrack:(LMTrack *)track {
	if (track == nil || track.localPersistentID == nil) return @[];
	// 1) side-loaded .lrc
	unsigned long long pid = [track.localPersistentID unsignedLongLongValue];
	NSString *path = [NSString stringWithFormat:@"/var/mobile/Media/LumoneLyrics/%llu.lrc", pid];
	NSData *data = [NSData dataWithContentsOfFile:path];
	if ([data length] > 0) {
		NSString *body = [self stringFromData:data];
		if ([body length] > 0) {
			NSArray *parsed = [LMLyricParser parseLRCBody:body];
			if ([parsed count] > 0) return parsed;
			return [LMLyricParser parsePlainTextBody:body];
		}
	}
	// 1b) previously matched online lyrics cache
	NSArray *cached = [self loadCachedOnlineLyricsForPid:track.localPersistentID];
	if ([cached count] > 0) return cached;

	// 2) embedded metadata
	MPMediaQuery *query = [MPMediaQuery songsQuery];
	MPMediaPropertyPredicate *pred = [MPMediaPropertyPredicate predicateWithValue:track.localPersistentID
		forProperty:MPMediaItemPropertyPersistentID];
	[query addFilterPredicate:pred];
	NSArray *items = [query items];
	if ([items count] > 0) {
		MPMediaItem *item = [items objectAtIndex:0];
		NSString *lyric = [item valueForProperty:MPMediaItemPropertyLyrics];
		if ([lyric isKindOfClass:[NSString class]] && [lyric length] > 0) {
			NSArray *lrc = [LMLyricParser parseLRCBody:lyric];
			if ([lrc count] > 0) return lrc;
			return [LMLyricParser parsePlainTextBody:lyric];
		}
	}
	return @[];
}

+ (NSString *)normalizedMatchString:(NSString *)raw {
	if (![raw isKindOfClass:[NSString class]] || [raw length] == 0) return @"";
	NSString *s = [[raw lowercaseString] stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	for (NSString *open in @[@"(", @"（", @"["]) {
		NSRange r = [s rangeOfString:open];
		if (r.location != NSNotFound && r.location > 0) {
			s = [[s substringToIndex:r.location] stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		}
	}
	return s;
}

- (LMTrack *)bestOnlineMatchForLocalTrack:(LMTrack *)local candidates:(NSArray *)candidates {
	if ([candidates count] == 0) return nil;
	NSString *targetTitle = [LMLocalMusicService normalizedMatchString:local.name];
	NSString *targetArtist = [LMLocalMusicService normalizedMatchString:local.artist];
	if ([targetTitle length] == 0) return nil;

	LMTrack *best = nil;
	NSInteger bestScore = -1000;
	for (id item in candidates) {
		if (![item isKindOfClass:[LMTrack class]]) continue;
		LMTrack *cand = (LMTrack *)item;
		if (cand.trackId <= 0) continue;
		NSString *candTitle = [LMLocalMusicService normalizedMatchString:cand.name];
		NSString *candArtist = [LMLocalMusicService normalizedMatchString:cand.artist];
		NSInteger score = 0;
		if ([candTitle isEqualToString:targetTitle]) {
			score += 50;
		} else if ([candTitle rangeOfString:targetTitle].location != NSNotFound ||
			[targetTitle rangeOfString:candTitle].location != NSNotFound) {
			score += 22;
		} else {
			score -= 30;
		}
		if ([targetArtist length] > 0 && [candArtist length] > 0) {
			if ([candArtist isEqualToString:targetArtist] ||
				[candArtist rangeOfString:targetArtist].location != NSNotFound ||
				[targetArtist rangeOfString:candArtist].location != NSNotFound) {
				score += 30;
			} else {
				score -= 10;
			}
		}
		if (local.durationMs > 0 && cand.durationMs > 0) {
			NSInteger diff = labs((long)(local.durationMs - cand.durationMs));
			if (diff <= 5000) score += 20;
			else if (diff <= 15000) score += 8;
			else if (diff >= 45000) score -= 15;
		}
		if (score > bestScore) {
			bestScore = score;
			best = cand;
		}
	}
	return (bestScore >= 20) ? best : nil;
}

- (void)fetchLyricsForLocalTrack:(LMTrack *)track
					  completion:(void (^)(NSArray *lines, BOOL matchedOnline))completion {
	if (track == nil || !track.isLocal) {
		if (completion) completion(@[], NO);
		return;
	}
	dispatch_async(self.lyricQueue, ^{
		NSArray *local = [self lyricsForLocalTrack:track];
		if ([local count] > 0) {
			dispatch_async(dispatch_get_main_queue(), ^{
				if (completion) completion(local, NO);
			});
			return;
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			NSString *title = [track.name stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
			NSString *artist = [track.artist stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
			if ([title length] == 0 || [title isEqualToString:@"未知歌曲"]) {
				if (completion) completion(@[], NO);
				return;
			}
			NSString *cleanTitle = [LMLocalMusicService normalizedMatchString:title];
			NSString *keywords = ([artist length] > 0 && ![artist isEqualToString:@"未知歌手"])
				? [NSString stringWithFormat:@"%@ %@", ([cleanTitle length] > 0 ? cleanTitle : title), artist]
				: ([cleanTitle length] > 0 ? cleanTitle : title);
			[[LMNetEaseProvider shared] searchWithKeywords:keywords type:LMSearchTypeSong
				limit:8 offset:0
				completion:^(NSArray *items, BOOL hasMore, NSError *error) {
					(void)hasMore;
					if (error != nil || [items count] == 0) {
						if (completion) completion(@[], NO);
						return;
					}
					LMTrack *matched = [self bestOnlineMatchForLocalTrack:track candidates:items];
					if (matched == nil) {
						if (completion) completion(@[], NO);
						return;
					}
					[[LMLyricService shared] linesForTrackId:matched.trackId
						completion:^(NSArray *lines, NSError *lyricError) {
							if (lyricError == nil && [lines count] > 0) {
								dispatch_async(self.lyricQueue, ^{
									[self saveMatchedLyrics:lines forPid:track.localPersistentID];
								});
								LMLog(@"local-lyric: matched id=%lld (%lu lines) for %@",
									matched.trackId, (unsigned long)[lines count], title);
								if (completion) completion(lines, YES);
							} else {
								if (completion) completion(@[], NO);
							}
						}];
				}];
		});
	});
}

- (UIImage *)cachedArtworkForTrack:(LMTrack *)track size:(CGSize)size {
	if (track.localPersistentID == nil) return nil;
	NSString *key = [NSString stringWithFormat:@"%@-%.0fx%.0f",
		track.localPersistentID, size.width, size.height];
	return [[LMLocalMusicService artCache] objectForKey:key];
}

- (UIImage *)artworkForTrack:(LMTrack *)track size:(CGSize)size {
	if (track == nil) return nil;
	UIImage *cached = [self cachedArtworkForTrack:track size:size];
	if (cached != nil) return cached;
	MPMediaQuery *query = [MPMediaQuery songsQuery];
	MPMediaPropertyPredicate *pred = [MPMediaPropertyPredicate predicateWithValue:track.localPersistentID
		forProperty:MPMediaItemPropertyPersistentID];
	[query addFilterPredicate:pred];
	NSArray *items = [query items];
	if ([items count] == 0) return nil;
	MPMediaItemArtwork *artwork = [[items objectAtIndex:0] valueForProperty:MPMediaItemPropertyArtwork];
	UIImage *image = [artwork imageWithSize:size];
	if (image != nil && track.localPersistentID != nil) {
		NSString *key = [NSString stringWithFormat:@"%@-%.0fx%.0f",
			track.localPersistentID, size.width, size.height];
		[[LMLocalMusicService artCache] setObject:image forKey:key
			cost:LMLocalArtCost(image)];
	}
	return image;
}

@end
