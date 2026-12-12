#import "LMLocalMusicService.h"
#import "LMTrack.h"
#import "LMLyricParser.h"
#import "LMLyricLine.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import <MediaPlayer/MediaPlayer.h>

@interface LMLocalMusicService ()
@property (nonatomic, strong) NSArray *cachedTracks;
@property (nonatomic, assign) BOOL scanned;
@end

@implementation LMLocalMusicService

+ (NSCache *)artCache {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 120; });
	return cache;
}

+ (instancetype)shared {
	static LMLocalMusicService *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMLocalMusicService alloc] init];
	});
	return shared;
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

- (NSArray *)lyricsForLocalTrack:(LMTrack *)track {
	if (track == nil) return @[];
	// 1) side-loaded
	unsigned long long pid = [track.localPersistentID unsignedLongLongValue];
	NSString *path = [NSString stringWithFormat:@"/var/mobile/Media/LumoneLyrics/%llu.lrc", pid];
	NSData *data = [NSData dataWithContentsOfFile:path];
	if ([data length] > 0) {
		NSString *body = [self stringFromData:data];
		if ([body length] > 0) {
			return [LMLyricParser parseLRCBody:body];
		}
	}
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
			return [LMLyricParser parseLRCBody:lyric];
		}
	}
	return @[];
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
		[[LMLocalMusicService artCache] setObject:image forKey:key];
	}
	return image;
}

@end
