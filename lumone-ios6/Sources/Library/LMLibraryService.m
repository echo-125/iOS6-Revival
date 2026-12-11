#import "LMLibraryService.h"
#import "LMDiskCache.h"
#import "LMSessionStore.h"
#import "LMDiagnostics.h"
#import "LMPlaylist.h"
#import "LMTrack.h"

@interface LMLibraryService ()
@property (nonatomic, strong) LMDiskCache *playlistsCache;
@property (nonatomic, strong) LMDiskCache *cloudCache;
@property (nonatomic, strong) LMDiskCache *tracksCache;
@property (nonatomic, strong) LMDiskCache *searchCache;
@end

@implementation LMLibraryService

+ (instancetype)shared {
	static LMLibraryService *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMLibraryService alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_playlistsCache = [[LMDiskCache alloc] initWithName:@"playlists" ttl:600.0];
		_cloudCache = [[LMDiskCache alloc] initWithName:@"cloud" ttl:86400.0];
		_tracksCache = [[LMDiskCache alloc] initWithName:@"tracks" ttl:600.0];
		_searchCache = [[LMDiskCache alloc] initWithName:@"search" ttl:300.0];
	}
	return self;
}

- (void)tagCachesWithCurrentUid {
	NSString *uid = [[LMSessionStore shared] uid];
	self.playlistsCache.uidTag = uid;
	self.cloudCache.uidTag = uid;
	self.tracksCache.uidTag = uid;
	self.searchCache.uidTag = uid;
}

- (NSArray *)dictionariesForTracks:(NSArray *)tracks {
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[tracks count]];
	for (LMTrack *track in tracks) {
		[out addObject:[track dictionaryRepresentation]];
	}
	return out;
}

- (NSArray *)tracksFromDictionaries:(NSArray *)dicts {
	if (![dicts isKindOfClass:[NSArray class]]) {
		return @[];
	}
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[dicts count]];
	for (id item in dicts) {
		if (![item isKindOfClass:[NSDictionary class]]) {
			continue;
		}
		LMTrack *track = [LMTrack trackWithDictionary:item];
		if (track != nil) {
			[out addObject:track];
		}
	}
	return out;
}

- (NSArray *)dictionariesForPlaylists:(NSArray *)playlists {
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[playlists count]];
	for (LMPlaylist *playlist in playlists) {
		[out addObject:[playlist dictionaryRepresentation]];
	}
	return out;
}

- (NSArray *)playlistsFromDictionaries:(NSArray *)dicts {
	if (![dicts isKindOfClass:[NSArray class]]) {
		return @[];
	}
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[dicts count]];
	for (id item in dicts) {
		if (![item isKindOfClass:[NSDictionary class]]) {
			continue;
		}
		LMPlaylist *playlist = [LMPlaylist playlistWithDictionary:item];
		if (playlist != nil) {
			[out addObject:playlist];
		}
	}
	return out;
}

#pragma mark - playlists

- (void)fetchPlaylistsWithOffset:(NSInteger)offset limit:(NSInteger)limit
                      completion:(LMLibraryPlaylistsCompletion)completion {
	[self tagCachesWithCurrentUid];
	NSString *key = [NSString stringWithFormat:@"playlists:%ld:%ld", (long)offset, (long)limit];
	NSDictionary *cached = [self.playlistsCache objectForKey:key];
	if ([cached isKindOfClass:[NSDictionary class]]) {
		[[LMDiagnostics shared] log:@"cache=hit key=%@", key];
		NSArray *playlists = [self playlistsFromDictionaries:[cached objectForKey:@"items"]];
		BOOL hasMore = [[cached objectForKey:@"hasMore"] boolValue];
		if (completion) completion(playlists, hasMore, nil);
		return;
	}
	[[LMNetEaseProvider shared] fetchPlaylistsWithOffset:offset limit:limit
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, error);
				return;
			}
			[self.playlistsCache setObject:@{@"items": [self dictionariesForPlaylists:playlists],
				@"hasMore": @(hasMore)} forKey:key];
			if (completion) completion(playlists, hasMore, nil);
		}];
}

- (void)fetchPlaylistTracks:(NSString *)playlistId completion:(LMLibraryTracksCompletion)completion {
	[self tagCachesWithCurrentUid];
	NSString *key = [NSString stringWithFormat:@"playlist:%@", playlistId];
	NSDictionary *cached = [self.tracksCache objectForKey:key];
	if ([cached isKindOfClass:[NSDictionary class]]) {
		[[LMDiagnostics shared] log:@"cache=hit key=%@", key];
		if (completion) completion([self tracksFromDictionaries:[cached objectForKey:@"items"]], nil);
		return;
	}
	[[LMNetEaseProvider shared] fetchPlaylistTracks:playlistId
		completion:^(NSArray *tracks, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			[self.tracksCache setObject:@{@"items": [self dictionariesForTracks:tracks]} forKey:key];
			if (completion) completion(tracks, nil);
		}];
}

- (void)fetchDailyRecommendWithCompletion:(LMLibraryTracksCompletion)completion {
	[[LMNetEaseProvider shared] fetchDailyRecommendWithCompletion:completion];
}

- (void)fetchPersonalFMWithCompletion:(LMLibraryTracksCompletion)completion {
	[[LMNetEaseProvider shared] fetchPersonalFMWithCompletion:completion];
}

#pragma mark - cloud

- (void)fetchCloudTracksWithOffset:(NSInteger)offset limit:(NSInteger)limit
                        completion:(LMLibraryCloudCompletion)completion {
	[self tagCachesWithCurrentUid];
	NSString *key = [NSString stringWithFormat:@"cloud:%ld:%ld", (long)offset, (long)limit];
	NSDictionary *cached = [self.cloudCache objectForKey:key];
	if ([cached isKindOfClass:[NSDictionary class]]) {
		[[LMDiagnostics shared] log:@"cache=hit key=%@", key];
		NSArray *tracks = [self tracksFromDictionaries:[cached objectForKey:@"items"]];
		BOOL hasMore = [[cached objectForKey:@"hasMore"] boolValue];
		NSInteger total = [[cached objectForKey:@"total"] integerValue];
		if (completion) completion(tracks, hasMore, total, nil);
		return;
	}
	[[LMNetEaseProvider shared] fetchCloudTracksWithOffset:offset limit:limit
		completion:^(NSArray *tracks, BOOL hasMore, NSInteger totalCount, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, 0, error);
				return;
			}
			[self.cloudCache setObject:@{@"items": [self dictionariesForTracks:tracks],
				@"hasMore": @(hasMore), @"total": @(totalCount)} forKey:key];
			if (completion) completion(tracks, hasMore, totalCount, nil);
		}];
}

#pragma mark - artist / album

- (void)fetchArtistHotTracks:(long long)artistId completion:(LMLibraryTracksCompletion)completion {
	[[LMNetEaseProvider shared] fetchArtistHotTracks:artistId completion:completion];
}

- (void)fetchAlbumTracks:(long long)albumId completion:(LMLibraryTracksCompletion)completion {
	[[LMNetEaseProvider shared] fetchAlbumTracks:albumId completion:completion];
}

#pragma mark - search

- (void)searchWithKeywords:(NSString *)keywords type:(LMSearchType)type
                     limit:(NSInteger)limit offset:(NSInteger)offset
                completion:(LMLibrarySearchCompletion)completion {
	[self tagCachesWithCurrentUid];
	NSString *key = [NSString stringWithFormat:@"search:%ld:%@:%ld:%ld",
		(long)type, keywords ?: @"", (long)limit, (long)offset];
	NSDictionary *cached = [self.searchCache objectForKey:key];
	if ([cached isKindOfClass:[NSDictionary class]]) {
		[[LMDiagnostics shared] log:@"cache=hit key=search"];
		NSArray *items = [cached objectForKey:@"items"];
		BOOL hasMore = [[cached objectForKey:@"hasMore"] boolValue];
		if (type == LMSearchTypeSong) {
			items = [self tracksFromDictionaries:items];
		} else if (type == LMSearchTypePlaylist) {
			items = [self playlistsFromDictionaries:items];
		}
		if (completion) completion(items, hasMore, nil);
		return;
	}
	[[LMNetEaseProvider shared] searchWithKeywords:keywords type:type limit:limit offset:offset
		completion:^(NSArray *items, BOOL hasMore, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, error);
				return;
			}
			NSArray *serialized = items;
			NSMutableArray *plain = [NSMutableArray arrayWithCapacity:[items count]];
			for (id item in items) {
				if ([item isKindOfClass:[LMTrack class]]) {
					[plain addObject:[(LMTrack *)item dictionaryRepresentation]];
				} else if ([item isKindOfClass:[LMPlaylist class]]) {
					[plain addObject:[(LMPlaylist *)item dictionaryRepresentation]];
				} else if ([item isKindOfClass:[NSDictionary class]]) {
					[plain addObject:item];
				}
			}
			serialized = plain;
			[self.searchCache setObject:@{@"items": serialized, @"hasMore": @(hasMore)} forKey:key];
			if (completion) completion(items, hasMore, nil);
		}];
}

- (void)clearAllCaches {
	[self.playlistsCache clear];
	[self.cloudCache clear];
	[self.tracksCache clear];
	[self.searchCache clear];
}

@end
