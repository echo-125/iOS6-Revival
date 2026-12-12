#import "LMTrack.h"

@implementation LMTrack

- (NSString *)globalKey {
	if ([self.provider length] > 0 && [self.providerTrackID length] > 0)
		return [NSString stringWithFormat:@"%@:%@", self.provider, self.providerTrackID];
	if (self.isLocal && self.localPersistentID != nil)
		return [NSString stringWithFormat:@"local:%@", self.localPersistentID];
	if ([self.trackIdString length] > 0)
		return [NSString stringWithFormat:@"netease:%@", self.trackIdString];
	if (self.trackId != 0)
		return [NSString stringWithFormat:@"netease:%lld", self.trackId];
	return nil;
}

- (BOOL)hasValidIdentifier {
	return [[self globalKey] length] > 0;
}

+ (instancetype)trackWithDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]])
		return nil;
	LMTrack *t = [[LMTrack alloc] init];
	// Cached queue files are rewritten by every schema change and can also be
	// hand-edited on a jailbroken device. Assigning [NSNull null] to an NSString
	// property and popping it back crashes the crash reporter's best customer,
	// so every field goes through a type check.
	id provider = dictionary[@"provider"];
	t.provider = [provider isKindOfClass:[NSString class]] ? provider : @"netease";
	id pid = dictionary[@"pid"];
	t.providerTrackID = [pid isKindOfClass:[NSString class]] ? pid : nil;
	id tid = dictionary[@"id"];
	t.trackIdString = [tid isKindOfClass:[NSString class]] ? tid : nil;
	id name = dictionary[@"name"];
	t.name = [name isKindOfClass:[NSString class]] ? name : @"";
	id artist = dictionary[@"artist"];
	t.artist = [artist isKindOfClass:[NSString class]] ? artist : @"";
	id album = dictionary[@"album"];
	t.album = [album isKindOfClass:[NSString class]] ? album : @"";
	id dur = dictionary[@"dur"];
	t.durationMs = [dur respondsToSelector:@selector(integerValue)] ? [dur integerValue] : 0;
	id cover = dictionary[@"cover"];
	t.coverPath = [cover isKindOfClass:[NSString class]] ? cover : @"";
	id coverLg = dictionary[@"cover_lg"];
	t.coverLargePath = [coverLg isKindOfClass:[NSString class]] ? coverLg : @"";
	id isCloud = dictionary[@"isCloud"];
	t.isCloud = [isCloud respondsToSelector:@selector(boolValue)] ? [isCloud boolValue] : NO;
	id noCopy = dictionary[@"noCopyright"];
	t.noCopyright = [noCopy respondsToSelector:@selector(boolValue)] ? [noCopy boolValue] : NO;
	id isLocal = dictionary[@"isLocal"];
	t.isLocal = [isLocal respondsToSelector:@selector(boolValue)] ? [isLocal boolValue] : NO;
	id trackId = dictionary[@"trackId"];
	t.trackId = [trackId respondsToSelector:@selector(longLongValue)] ? [trackId longLongValue] : 0;
	NSString *asset = dictionary[@"localAssetURL"];
	if ([asset isKindOfClass:[NSString class]] && [asset length] > 0)
		t.localAssetURL = [NSURL URLWithString:asset];
	id localPid = dictionary[@"localPersistentID"];
	if ([localPid isKindOfClass:[NSNumber class]])
		t.localPersistentID = localPid;
	return t;
}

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

+ (instancetype)trackWithUpstreamDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	// Cloud item shape: { songId, songName, artist, album, simpleSong: {...}, privateCloud: {...} }
	id simpleSong = [dictionary objectForKey:@"simpleSong"];
	id privateCloud = [dictionary objectForKey:@"privateCloud"];
	LMTrack *track = nil;
	if ([simpleSong isKindOfClass:[NSDictionary class]] || [privateCloud isKindOfClass:[NSDictionary class]]) {
		track = [simpleSong isKindOfClass:[NSDictionary class]]
			? [self trackWithUpstreamDictionary:simpleSong]
			: [[LMTrack alloc] init];
		if (track == nil) {
			track = [[LMTrack alloc] init];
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
	} else {
		track = [[LMTrack alloc] init];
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
	}
	if (track.trackId <= 0) {
		return nil;
	}
	track.provider = @"netease";
	track.trackIdString = [NSString stringWithFormat:@"%lld", track.trackId];
	track.providerTrackID = track.trackIdString;
	return track;
}

- (NSDictionary *)dictionaryRepresentation {
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	if (self.provider) d[@"provider"] = self.provider;
	if (self.providerTrackID) d[@"pid"] = self.providerTrackID;
	if (self.trackIdString) d[@"id"] = self.trackIdString;
	if (self.name) d[@"name"] = self.name;
	if (self.artist) d[@"artist"] = self.artist;
	if (self.album) d[@"album"] = self.album;
	d[@"dur"] = @(self.durationMs);
	if (self.coverPath) d[@"cover"] = self.coverPath;
	if (self.coverLargePath) d[@"cover_lg"] = self.coverLargePath;
	d[@"isCloud"] = @(self.isCloud);
	d[@"noCopyright"] = @(self.noCopyright);
	d[@"isLocal"] = @(self.isLocal);
	d[@"trackId"] = @(self.trackId);
	if (self.localAssetURL) d[@"localAssetURL"] = [self.localAssetURL absoluteString];
	if (self.localPersistentID) d[@"localPersistentID"] = self.localPersistentID;
	return d;
}

@end
