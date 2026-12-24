#import "RRM3UParser.h"
#import "RRStation.h"

@implementation RRM3UParser

+ (BOOL)isHLSURL:(NSString *)urlString {
	if (!urlString) return NO;
	NSURL *u = [NSURL URLWithString:urlString];
	NSString *path = [[u path] lowercaseString];
	if ([path hasSuffix:@".m3u8"]) return YES;
	NSString *lower = [urlString lowercaseString];
	return ([lower rangeOfString:@".m3u8"].location != NSNotFound);
}

+ (BOOL)isPlaylistURL:(NSString *)urlString {
	if (!urlString || [self isHLSURL:urlString]) return NO;
	NSURL *u = [NSURL URLWithString:urlString];
	NSString *path = [[u path] lowercaseString];
	return ([path hasSuffix:@".m3u"] || [path hasSuffix:@".pls"]);
}

+ (BOOL)isHLSPlaylistContent:(NSString *)content {
	if (!content) return NO;
	return ([content rangeOfString:@"#EXT-X-TARGETDURATION"].location != NSNotFound ||
			[content rangeOfString:@"#EXT-X-STREAM-INF"].location != NSNotFound ||
			[content rangeOfString:@"#EXT-X-MEDIA-SEQUENCE"].location != NSNotFound ||
			[content rangeOfString:@"#EXT-X-VERSION"].location != NSNotFound);
}

+ (NSString *)resolveURL:(NSString *)raw baseURL:(NSString *)baseURL {
	NSString *trimmed = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([trimmed length] == 0) return nil;
	if ([trimmed hasPrefix:@"http://"] || [trimmed hasPrefix:@"https://"]) {
		return trimmed;
	}
	if ([baseURL length] > 0) {
		NSURL *base = [NSURL URLWithString:baseURL];
		NSURL *resolved = [NSURL URLWithString:trimmed relativeToURL:base];
		if (resolved) return [[resolved absoluteURL] absoluteString];
	}
	return nil;
}

+ (NSArray *)parseStationsFromPlaylist:(NSString *)content baseURL:(NSString *)baseURL {
	if (!content || [content length] == 0) return @[];
	if ([self isHLSPlaylistContent:content]) {
		// HLS media playlist is a stream itself, not a directory of stations.
		if ([baseURL length] > 0) {
			RRStation *s = [RRStation stationWithName:@"HLS Stream" url:baseURL];
			s.hls = YES;
			s.codec = @"HLS";
			return s ? @[s] : @[];
		}
		return @[];
	}

	NSMutableArray *result = [NSMutableArray array];
	NSString *lower = [content lowercaseString];
	BOOL isPLS = ([lower rangeOfString:@"[playlist]"].location != NSNotFound);

	NSArray *lines = [content componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	if (isPLS) {
		NSMutableDictionary *files = [NSMutableDictionary dictionary];
		NSMutableDictionary *titles = [NSMutableDictionary dictionary];
		for (NSString *rawLine in lines) {
			NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			NSRange eq = [line rangeOfString:@"="];
			if (eq.location == NSNotFound) continue;
			NSString *key = [[line substringToIndex:eq.location] lowercaseString];
			NSString *val = [[line substringFromIndex:eq.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			if ([key hasPrefix:@"file"]) {
				NSString *idx = [key substringFromIndex:4];
				NSString *resolved = [self resolveURL:val baseURL:baseURL];
				if (resolved) files[idx] = resolved;
			} else if ([key hasPrefix:@"title"]) {
				NSString *idx = [key substringFromIndex:5];
				if ([val length] > 0) titles[idx] = val;
			}
		}
		NSArray *sortedKeys = [[files allKeys] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
			NSInteger ia = [a integerValue], ib = [b integerValue];
			if (ia < ib) return NSOrderedAscending;
			if (ia > ib) return NSOrderedDescending;
			return NSOrderedSame;
		}];
		for (NSString *idx in sortedKeys) {
			NSString *url = files[idx];
			NSString *name = titles[idx] ?: url;
			RRStation *s = [RRStation stationWithName:name url:url];
			if (s) [result addObject:s];
		}
		return result;
	}

	NSString *pendingTitle = nil;
	NSString *pendingLogo = nil;
	for (NSString *rawLine in lines) {
		NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([line length] == 0) continue;
		if ([line hasPrefix:@"#EXTINF:"]) {
			NSRange comma = [line rangeOfString:@","];
			if (comma.location != NSNotFound) {
				pendingTitle = [[line substringFromIndex:comma.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			}
			NSRange logoRange = [line rangeOfString:@"tvg-logo=\""];
			if (logoRange.location != NSNotFound) {
				NSUInteger start = logoRange.location + logoRange.length;
				NSRange end = [line rangeOfString:@"\"" options:0 range:NSMakeRange(start, [line length] - start)];
				if (end.location != NSNotFound) {
					pendingLogo = [line substringWithRange:NSMakeRange(start, end.location - start)];
				}
			}
			continue;
		}
		if ([line hasPrefix:@"#"]) continue;
		NSString *resolved = [self resolveURL:line baseURL:baseURL];
		if (resolved) {
			RRStation *s = [RRStation stationWithName:pendingTitle ?: resolved url:resolved];
			if (s) {
				if ([pendingLogo length] > 0) s.faviconURL = pendingLogo;
				[result addObject:s];
			}
			pendingTitle = nil;
			pendingLogo = nil;
		}
	}
	return result;
}

+ (NSString *)firstStreamURLFromPlaylist:(NSString *)content baseURL:(NSString *)baseURL {
	NSArray *stations = [self parseStationsFromPlaylist:content baseURL:baseURL];
	if ([stations count] == 0) return nil;
	return ((RRStation *)[stations objectAtIndex:0]).streamURL;
}

@end
