#import "LMPlaylist.h"

static NSString *const kLMPlaylistDailyId = @"daily";

@implementation LMPlaylist

+ (instancetype)playlistWithDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	LMPlaylist *playlist = [[LMPlaylist alloc] init];

	id value = [dictionary objectForKey:@"id"];
	if ([value isKindOfClass:[NSString class]]) {
		playlist.playlistId = value;
	} else if ([value isKindOfClass:[NSNumber class]]) {
		playlist.playlistId = [(NSNumber *)value stringValue];
	} else {
		playlist.playlistId = @"";
	}

	value = [dictionary objectForKey:@"name"];
	playlist.name = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"count"];
	playlist.trackCount = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;

	value = [dictionary objectForKey:@"cover"];
	playlist.coverPath = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"creator"];
	playlist.creatorName = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"specialType"];
	playlist.specialType = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;

	return playlist;
}

+ (instancetype)playlistWithUpstreamDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	LMPlaylist *playlist = [[LMPlaylist alloc] init];

	id rawId = [dictionary objectForKey:@"id"];
	if ([rawId isKindOfClass:[NSString class]]) {
		playlist.playlistId = rawId;
	} else if ([rawId isKindOfClass:[NSNumber class]]) {
		playlist.playlistId = [(NSNumber *)rawId stringValue];
	} else {
		playlist.playlistId = @"";
	}
	if ([playlist.playlistId length] == 0) {
		return nil;
	}

	id rawName = [dictionary objectForKey:@"name"];
	playlist.name = [rawName isKindOfClass:[NSString class]] ? rawName : @"";

	id rawCover = [dictionary objectForKey:@"coverImgUrl"];
	if (![rawCover isKindOfClass:[NSString class]]) {
		rawCover = [dictionary objectForKey:@"picUrl"];
	}
	playlist.coverPath = [rawCover isKindOfClass:[NSString class]] ? rawCover : @"";

	id rawCount = [dictionary objectForKey:@"trackCount"];
	if (rawCount == nil || rawCount == [NSNull null]) {
		rawCount = [dictionary objectForKey:@"track_count"];
	}
	playlist.trackCount = [rawCount respondsToSelector:@selector(integerValue)] ? [rawCount integerValue] : 0;

	id rawCreator = [dictionary objectForKey:@"creator"];
	if ([rawCreator isKindOfClass:[NSDictionary class]]) {
		id nick = [rawCreator objectForKey:@"nickname"];
		playlist.creatorName = [nick isKindOfClass:[NSString class]] ? nick : @"";
	} else {
		playlist.creatorName = @"";
	}

	id rawSpecial = [dictionary objectForKey:@"specialType"];
	playlist.specialType = [rawSpecial respondsToSelector:@selector(integerValue)] ? [rawSpecial integerValue] : 0;

	return playlist;
}

- (NSDictionary *)dictionaryRepresentation {
	return @{
		@"id": self.playlistId ?: @"",
		@"name": self.name ?: @"",
		@"count": @(self.trackCount),
		@"cover": self.coverPath ?: @"",
		@"creator": self.creatorName ?: @"",
		@"specialType": @(self.specialType),
	};
}

- (BOOL)isDaily {
	return [self.playlistId isEqualToString:kLMPlaylistDailyId];
}

- (BOOL)isLikedSongsList {
	return (self.specialType == 5);
}

- (NSString *)description {
	return [NSString stringWithFormat:@"<LMPlaylist %@ %@ (%ld tracks)>",
		self.playlistId, self.name, (long)self.trackCount];
}

@end
