#import "RRStation.h"

static NSString *RRSafeString(id obj) {
    if (!obj || obj == [NSNull null]) return @"";
    if ([obj isKindOfClass:[NSString class]]) {
        return [(NSString *)obj stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    return [[obj description] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@implementation RRStation

+ (NSString *)inferCategoryFromTags:(NSString *)tags {
if ([tags length] == 0) return @"";
NSArray *cats = @[@"音乐", @"新闻", @"交通", @"经济", @"文艺", @"生活", @"体育", @"农村", @"民族", @"外语"];
for (NSString *c in cats) {
if ([tags rangeOfString:c].location != NSNotFound) return c;
}
return @"";
}

+ (instancetype)stationWithDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *url = RRSafeString(dict[@"streamURL"]);
    if ([url length] == 0) url = RRSafeString(dict[@"url_resolved"]);
    if ([url length] == 0) url = RRSafeString(dict[@"url"]);
    if ([url length] == 0) return nil;

    RRStation *s = [[RRStation alloc] init];
    s.stationUUID = RRSafeString(dict[@"stationUUID"]);
    if ([s.stationUUID length] == 0) s.stationUUID = RRSafeString(dict[@"stationuuid"]);
    s.name = RRSafeString(dict[@"name"]);
    if ([s.name length] == 0) s.name = @"未命名电台";
    s.streamURL = url;
    s.faviconURL = RRSafeString(dict[@"faviconURL"]);
    if ([s.faviconURL length] == 0) s.faviconURL = RRSafeString(dict[@"favicon"]);
    s.country = RRSafeString(dict[@"country"]);
    s.countryCode = [RRSafeString(dict[@"countryCode"]) uppercaseString];
    if ([s.countryCode length] == 0) s.countryCode = [RRSafeString(dict[@"countrycode"]) uppercaseString];
    s.language = RRSafeString(dict[@"language"]);
    s.codec = [RRSafeString(dict[@"codec"]) uppercaseString];
    s.bitrate = [dict[@"bitrate"] respondsToSelector:@selector(integerValue)] ? [dict[@"bitrate"] integerValue] : 0;
    s.tags = RRSafeString(dict[@"tags"]);
    if (dict[@"hls"] && dict[@"hls"] != [NSNull null]) {
        s.hls = [dict[@"hls"] boolValue];
    } else {
        s.hls = ([[url lowercaseString] rangeOfString:@".m3u8"].location != NSNotFound);
    }
    if (dict[@"lastCheckOK"] && dict[@"lastCheckOK"] != [NSNull null]) {
        s.lastCheckOK = [dict[@"lastCheckOK"] boolValue];
    } else if (dict[@"lastcheckok"] && dict[@"lastcheckok"] != [NSNull null]) {
        s.lastCheckOK = ([dict[@"lastcheckok"] integerValue] != 0);
    } else {
        s.lastCheckOK = YES;
    }
    s.isSeed = [dict[@"isSeed"] boolValue];
s.province = RRSafeString(dict[@"province"]);
s.category = RRSafeString(dict[@"category"]);
if ([s.category length] == 0) s.category = [self inferCategoryFromTags:s.tags];
id alts = dict[@"altURLs"];
if ([alts isKindOfClass:[NSArray class]]) {
NSMutableArray *clean = [NSMutableArray array];
for (id a in (NSArray *)alts) {
NSString *u = RRSafeString(a);
if ([u length] > 0) [clean addObject:u];
}
s.altURLs = [clean copy];
}
    if ([s.stationUUID length] == 0) {
        s.stationUUID = [s normalizedURLKey];
    }
    return s;
}

+ (instancetype)stationWithRadioBrowserJSON:(NSDictionary *)json {
    return [self stationWithDictionary:json];
}

+ (instancetype)stationWithName:(NSString *)name url:(NSString *)url {
    NSString *cleanURL = RRSafeString(url);
    if ([cleanURL length] == 0) return nil;
    RRStation *s = [[RRStation alloc] init];
    s.name = [RRSafeString(name) length] > 0 ? RRSafeString(name) : cleanURL;
    s.streamURL = cleanURL;
    s.codec = ([[cleanURL lowercaseString] rangeOfString:@".m3u8"].location != NSNotFound) ? @"HLS" : @"";
    s.hls = ([[cleanURL lowercaseString] rangeOfString:@".m3u8"].location != NSNotFound);
    s.lastCheckOK = YES;
    s.stationUUID = [s normalizedURLKey];
    return s;
}

- (id)copyWithZone:(NSZone *)zone {
    RRStation *c = [[[self class] allocWithZone:zone] init];
    c.stationUUID = self.stationUUID;
    c.name = self.name;
    c.streamURL = self.streamURL;
    c.faviconURL = self.faviconURL;
    c.country = self.country;
    c.countryCode = self.countryCode;
    c.language = self.language;
    c.codec = self.codec;
    c.bitrate = self.bitrate;
    c.tags = self.tags;
    c.hls = self.hls;
    c.lastCheckOK = self.lastCheckOK;
    c.isSeed = self.isSeed;
    c.province = self.province;
    c.category = self.category;
    c.altURLs = self.altURLs;
    return c;
}

- (NSDictionary *)dictionaryRepresentation {
    return @{
        @"stationUUID": self.stationUUID ?: @"",
        @"name": self.name ?: @"",
        @"streamURL": self.streamURL ?: @"",
        @"faviconURL": self.faviconURL ?: @"",
        @"country": self.country ?: @"",
        @"countryCode": self.countryCode ?: @"",
        @"language": self.language ?: @"",
        @"codec": self.codec ?: @"",
        @"bitrate": @(self.bitrate),
        @"tags": self.tags ?: @"",
        @"hls": @(self.hls),
        @"lastCheckOK": @(self.lastCheckOK),
        @"isSeed": @(self.isSeed),
        @"province": self.province ?: @"",
        @"category": self.category ?: @"",
        @"altURLs": self.altURLs ?: @[]
    };
}

- (NSString *)normalizedURLKey {
    NSString *u = [(self.streamURL ?: @"") lowercaseString];
    u = [u stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([u hasSuffix:@"/"]) {
        u = [u substringToIndex:[u length] - 1];
    }
    return u;
}

- (NSString *)qualitySummary {
    NSString *c = self.codec;
    if ([c length] == 0 || [c isEqualToString:@"UNKNOWN"]) {
        c = self.hls ? @"HLS" : @"LIVE";
    }
    if (self.bitrate > 0) {
        return [NSString stringWithFormat:@"%@ %ldk", c, (long)self.bitrate];
    }
    return c;
}

- (NSString *)subtitleSummary {
    NSMutableArray *parts = [NSMutableArray array];
    if ([self.province length] > 0) {
        [parts addObject:self.province];
    } else if ([self.countryCode length] > 0) {
        [parts addObject:self.countryCode];
    } else if ([self.country length] > 0) {
        [parts addObject:self.country];
    }
    if ([self.category length] > 0 && ![self.category isEqualToString:@"综合"]) {
        [parts addObject:self.category];
    }
    [parts addObject:[self qualitySummary]];
    if ([self.streamURL hasPrefix:@"https://"]) {
        [parts addObject:@"HTTPS"];
    }
    return [parts componentsJoinedByString:@" · "];
}

@end
