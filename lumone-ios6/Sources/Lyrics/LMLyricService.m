#import "LMLyricService.h"
#import "LMLyricParser.h"
#import "LMLyricLine.h"
#import "LMNetEaseProvider.h"
#import "LMDiskCache.h"
#import "LMDiagnostics.h"

@interface LMLyricService ()
@property (nonatomic, strong) LMDiskCache *cache;
@end

@implementation LMLyricService

+ (instancetype)shared {
	static LMLyricService *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMLyricService alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_cache = [[LMDiskCache alloc] initWithName:@"lyrics" ttl:7 * 86400.0];
	}
	return self;
}

- (NSString *)externalLyricPathForTrackId:(long long)trackId {
	return [NSString stringWithFormat:@"/var/mobile/Media/LumoneLyrics/%lld.lrc", trackId];
}

- (NSString *)stringFromData:(NSData *)data {
	if (data == nil) {
		return nil;
	}
	NSString *utf8 = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
	if (utf8 != nil) {
		return utf8;
	}
	NSStringEncoding gb = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
	return [[NSString alloc] initWithData:data encoding:gb];
}

- (NSArray *)serializeLines:(NSArray *)lines {
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[lines count]];
	for (LMLyricLine *line in lines) {
		[out addObject:@[@(line.timeMs), line.text ?: @"", line.translation ?: @""]];
	}
	return out;
}

- (NSArray *)deserializeLines:(NSArray *)raw {
	if (![raw isKindOfClass:[NSArray class]]) {
		return @[];
	}
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[(NSArray *)raw count]];
	for (id item in (NSArray *)raw) {
		LMLyricLine *line = [LMLyricLine lineWithArray:item];
		if (line != nil) {
			[out addObject:line];
		}
	}
	return out;
}

- (void)clearCache {
	// LMDiskCache -clear already removes the directory and recreates it. Doing
	// it through the cache object rather than a raw removeItemAtPath: is what
	// keeps lyric writes working after a cache purge.
	[self.cache clear];
	[[LMDiagnostics shared] log:@"lyric: disk cache cleared"];
}

- (void)linesForTrackId:(long long)trackId completion:(LMLyricCompletion)completion {
	if (trackId <= 0) {
		if (completion) completion(@[], nil);
		return;
	}
	// 1) Side-loaded lyric file.
	NSData *external = [NSData dataWithContentsOfFile:[self externalLyricPathForTrackId:trackId]];
	if (external != nil) {
		NSString *body = [self stringFromData:external];
		if ([body length] > 0) {
			[[LMDiagnostics shared] log:@"lyric: external file used for %lld", trackId];
			if (completion) completion([LMLyricParser parseLRCBody:body], nil);
			return;
		}
	}
	// 2) Disk cache.
	NSString *key = [NSString stringWithFormat:@"lyric:%lld", trackId];
	NSDictionary *cached = [self.cache objectForKey:key];
	if ([cached isKindOfClass:[NSDictionary class]]) {
		[[LMDiagnostics shared] log:@"cache=hit key=lyric"];
		if (completion) completion([self deserializeLines:[cached objectForKey:@"lines"]], nil);
		return;
	}
	// 3) Network.
	[[LMNetEaseProvider shared] fetchLyricJSONForTrackId:trackId
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(@[], error);
				return;
			}
			NSArray *lines = [LMLyricParser linesFromLyricResponse:json];
			[self.cache setObject:@{@"lines": [self serializeLines:lines]} forKey:key];
			if (completion) completion(lines, nil);
		}];
}

@end
