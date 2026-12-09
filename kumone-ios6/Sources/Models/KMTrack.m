#import "KMTrack.h"

@implementation KMTrack

+ (id)firstNonNullInDict:(NSDictionary *)dict keys:(NSArray *)keys {
	if (![dict isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	for (NSString *key in keys) {
		id val = [dict objectForKey:key];
		if (val != nil && val != [NSNull null]) {
			return val;
		}
	}
	return nil;
}

+ (NSString *)joinedArtists:(id)raw {
	if (![raw isKindOfClass:[NSArray class]]) {
		return @"";
	}
	NSMutableArray *names = [NSMutableArray arrayWithCapacity:[raw count]];
	for (id item in (NSArray *)raw) {
		if (![item isKindOfClass:[NSDictionary class]]) {
			continue;
		}
		id name = [item objectForKey:@"name"];
		if ([name isKindOfClass:[NSString class]] && [(NSString *)name length] > 0) {
			[names addObject:name];
		}
	}
	return [names componentsJoinedByString:@" / "];
}

- (NSString *)trackIdString {
	if ([_trackIdString length] > 0) {
		return _trackIdString;
	}
	if (_isLocal && _localPersistentID != nil) {
		return [NSString stringWithFormat:@"local:%llu", [_localPersistentID unsignedLongLongValue]];
	}
	return [NSString stringWithFormat:@"%lld", _trackId];
}

- (BOOL)hasValidIdentifier {
	if (self.isLocal) {
		return (self.localAssetURL != nil);
	}
	return (self.trackId > 0);
}

+ (instancetype)trackWithDictionary:(NSDictionary *)dictionary {
	KMTrack *track = [[KMTrack alloc] init];
	id value = [dictionary objectForKey:@"id"];
	track.trackId = [value respondsToSelector:@selector(longLongValue)] ? [value longLongValue] : 0;

	value = [dictionary objectForKey:@"isLocal"];
	track.isLocal = [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;

	value = [dictionary objectForKey:@"localAssetURL"];
	if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
		track.localAssetURL = [NSURL URLWithString:(NSString *)value];
	}

	value = [dictionary objectForKey:@"localPersistentID"];
	if ([value isKindOfClass:[NSNumber class]] && [(NSNumber *)value unsignedLongLongValue] > 0) {
		track.localPersistentID = (NSNumber *)value;
	} else if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
		unsigned long long pid = strtoull([(NSString *)value UTF8String], NULL, 10);
		if (pid > 0) {
			track.localPersistentID = [NSNumber numberWithUnsignedLongLong:pid];
		}
	}

	value = [dictionary objectForKey:@"trackIdString"];
	if ([value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0) {
		track.trackIdString = (NSString *)value;
	} else if (track.isLocal && track.localPersistentID != nil) {
		track.trackIdString = [NSString stringWithFormat:@"local:%llu",
							   [track.localPersistentID unsignedLongLongValue]];
	}

	value = [dictionary objectForKey:@"name"];
	track.name = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"artist"];
	track.artist = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"album"];
	track.album = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"dur"];
	track.durationMs = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : 0;

	value = [dictionary objectForKey:@"cover"];
	track.coverPath = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"cover_lg"];
	track.coverLargePath = [value isKindOfClass:[NSString class]] ? value : @"";

	value = [dictionary objectForKey:@"isCloud"];
	track.isCloud = [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;

	value = [dictionary objectForKey:@"noCopyright"];
	track.noCopyright = [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;

	return track;
}

+ (instancetype)trackWithUpstreamDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	// Cloud item shape: { songId, songName, artist, album, simpleSong: {...}, privateCloud: {...} }
	id simpleSong = [dictionary objectForKey:@"simpleSong"];
	id privateCloud = [dictionary objectForKey:@"privateCloud"];
	if ([simpleSong isKindOfClass:[NSDictionary class]] || [privateCloud isKindOfClass:[NSDictionary class]]) {
		KMTrack *track = [simpleSong isKindOfClass:[NSDictionary class]]
			? [self trackWithUpstreamDictionary:simpleSong]
			: [[KMTrack alloc] init];
		if (track == nil) {
			track = [[KMTrack alloc] init];
		}
		track.isCloud = YES;
		if (track.trackId <= 0) {
			id rawId = [self firstNonNullInDict:dictionary keys:@[@"songId"]];
			if (rawId == nil && [privateCloud isKindOfClass:[NSDictionary class]]) {
				rawId = [self firstNonNullInDict:privateCloud keys:@[@"songId"]];
			}
			track.trackId = [rawId respondsToSelector:@selector(longLongValue)] ? [rawId longLongValue] : 0;
		}
		if ([track.name length] == 0) {
			id n = [self firstNonNullInDict:dictionary keys:@[@"songName", @"fileName"]];
			if (n == nil && [privateCloud isKindOfClass:[NSDictionary class]]) {
				n = [self firstNonNullInDict:privateCloud keys:@[@"song", @"fileName"]];
			}
			track.name = [n isKindOfClass:[NSString class]] ? n : @"";
		}
		if ([track.artist length] == 0) {
			id a = [self firstNonNullInDict:dictionary keys:@[@"artist"]];
			if (a == nil && [privateCloud isKindOfClass:[NSDictionary class]]) {
				a = [self firstNonNullInDict:privateCloud keys:@[@"artist"]];
			}
			track.artist = [a isKindOfClass:[NSString class]] ? a : @"";
		}
		if ([track.album length] == 0) {
			id al = [self firstNonNullInDict:dictionary keys:@[@"album"]];
			if (al == nil && [privateCloud isKindOfClass:[NSDictionary class]]) {
				al = [self firstNonNullInDict:privateCloud keys:@[@"album"]];
			}
			track.album = [al isKindOfClass:[NSString class]] ? al : @"";
		}
		return track.trackId > 0 ? track : nil;
	}

	KMTrack *track = [[KMTrack alloc] init];
	id rawId = [self firstNonNullInDict:dictionary keys:@[@"id"]];
	track.trackId = [rawId respondsToSelector:@selector(longLongValue)] ? [rawId longLongValue] : 0;
	if (track.trackId <= 0) {
		return nil;
	}

	id rawName = [self firstNonNullInDict:dictionary keys:@[@"name"]];
	track.name = [rawName isKindOfClass:[NSString class]] ? rawName : @"";

	id rawArtists = [self firstNonNullInDict:dictionary keys:@[@"ar", @"artists"]];
	track.artist = [self joinedArtists:rawArtists];

	id rawAlbum = [self firstNonNullInDict:dictionary keys:@[@"al", @"album"]];
	NSString *albumName = @"";
	NSString *picUrl = @"";
	if ([rawAlbum isKindOfClass:[NSDictionary class]]) {
		id alName = [self firstNonNullInDict:rawAlbum keys:@[@"name"]];
		if ([alName isKindOfClass:[NSString class]]) {
			albumName = alName;
		}
		id alPic = [self firstNonNullInDict:rawAlbum keys:@[@"picUrl", @"pic_url"]];
		if ([alPic isKindOfClass:[NSString class]]) {
			picUrl = alPic;
		}
	}
	track.album = albumName;
	track.coverPath = picUrl;
	track.coverLargePath = picUrl;

	id rawDur = [self firstNonNullInDict:dictionary keys:@[@"dt", @"duration"]];
	track.durationMs = [rawDur respondsToSelector:@selector(integerValue)] ? [rawDur integerValue] : 0;

	id pc = [dictionary objectForKey:@"pc"];
	track.isCloud = (pc != nil && pc != [NSNull null]);

	id noCopy = [dictionary objectForKey:@"noCopyrightRcmd"];
	track.noCopyright = (noCopy != nil && noCopy != [NSNull null]);

	return track;
}

- (NSDictionary *)dictionaryRepresentation {
	NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithObjectsAndKeys:
		@(self.trackId), @"id",
		self.name ?: @"", @"name",
		self.artist ?: @"", @"artist",
		self.album ?: @"", @"album",
		@(self.durationMs), @"dur",
		self.coverPath ?: @"", @"cover",
		self.coverLargePath ?: @"", @"cover_lg",
		@(self.isCloud), @"isCloud",
		@(self.noCopyright), @"noCopyright",
		nil];
	if (self.isLocal) {
		[dict setObject:@(YES) forKey:@"isLocal"];
		[dict setObject:([self.localAssetURL absoluteString] ?: @"") forKey:@"localAssetURL"];
		[dict setObject:(self.localPersistentID ?: @0) forKey:@"localPersistentID"];
		[dict setObject:([self trackIdString] ?: @"") forKey:@"trackIdString"];
	}
	return dict;
}

- (NSString *)description {
	return [NSString stringWithFormat:@"<KMTrack %@ %@ - %@ (%ld ms)>",
		[self trackIdString], self.name, self.artist, (long)self.durationMs];
}

- (BOOL)isEqual:(id)object {
	if (self == object) {
		return YES;
	}
	if (![object isKindOfClass:[KMTrack class]]) {
		return NO;
	}
	KMTrack *other = (KMTrack *)object;
	if (self.isLocal || other.isLocal) {
		if (self.isLocal != other.isLocal) {
			return NO;
		}
		if (self.localPersistentID != nil && other.localPersistentID != nil) {
			return [self.localPersistentID isEqualToNumber:other.localPersistentID];
		}
		return [[self trackIdString] isEqualToString:[other trackIdString]];
	}
	return self.trackId == other.trackId;
}

- (NSUInteger)hash {
	if (self.isLocal) {
		return [[self trackIdString] hash];
	}
	return (NSUInteger)self.trackId;
}

@end
