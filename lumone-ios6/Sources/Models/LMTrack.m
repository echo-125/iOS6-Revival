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
	t.provider = dictionary[@"provider"] ?: @"netease";
	t.providerTrackID = dictionary[@"pid"];
	t.trackIdString = dictionary[@"id"];
	t.name = dictionary[@"name"];
	t.artist = dictionary[@"artist"];
	t.album = dictionary[@"album"];
	t.durationMs = [dictionary[@"dur"] integerValue];
	t.coverPath = dictionary[@"cover"];
	t.coverLargePath = dictionary[@"cover_lg"];
	t.isCloud = [dictionary[@"isCloud"] boolValue];
	t.noCopyright = [dictionary[@"noCopyright"] boolValue];
	t.isLocal = [dictionary[@"isLocal"] boolValue];
	t.trackId = [dictionary[@"trackId"] longLongValue];
	NSString *asset = dictionary[@"localAssetURL"];
	if ([asset isKindOfClass:[NSString class]] && [asset length] > 0)
		t.localAssetURL = [NSURL URLWithString:asset];
	id pid = dictionary[@"localPersistentID"];
	if ([pid isKindOfClass:[NSNumber class]])
		t.localPersistentID = pid;
	return t;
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
