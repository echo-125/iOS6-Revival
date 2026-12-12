#import "LMLyricParser.h"
#import "LMLyricLine.h"

@implementation LMLyricParser

+ (NSArray *)parseLRCBody:(NSString *)body {
	if (![body isKindOfClass:[NSString class]] || [body length] == 0) {
		return @[];
	}
	NSRegularExpression *regex = [NSRegularExpression
		regularExpressionWithPattern:@"\\[(\\d+):(\\d+)(?:[.:](\\d+))?\\]"
							 options:0
							   error:NULL];
	if (regex == nil) {
		return @[];
	}

	NSMutableArray *result = [NSMutableArray array];
	NSArray *lines = [body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];

	for (NSString *rawLine in lines) {
		NSString *line = [rawLine stringByTrimmingCharactersInSet:ws];
		if ([line length] == 0) {
			continue;
		}
		NSArray *matches = [regex matchesInString:line options:0 range:NSMakeRange(0, [line length])];
		if ([matches count] == 0) {
			continue;
		}
		NSTextCheckingResult *lastMatch = [matches lastObject];
		NSUInteger contentStart = lastMatch.range.location + lastMatch.range.length;
		NSString *content = (contentStart <= [line length])
			? [[line substringFromIndex:contentStart] stringByTrimmingCharactersInSet:ws]
			: @"";

		for (NSTextCheckingResult *match in matches) {
			NSInteger minutes = [[line substringWithRange:[match rangeAtIndex:1]] integerValue];
			NSInteger seconds = [[line substringWithRange:[match rangeAtIndex:2]] integerValue];
			double fraction = 0.0;
			NSRange fracRange = [match rangeAtIndex:3];
			if (fracRange.location != NSNotFound && fracRange.length > 0) {
				NSString *msText = [line substringWithRange:fracRange];
				double val = [msText doubleValue];
				double scale = 1.0;
				for (NSUInteger i = 0; i < fracRange.length; i++) {
					scale *= 10.0;
				}
				fraction = val / scale;
			}
			NSInteger timeMs = (NSInteger)llround(((double)(minutes * 60 + seconds) + fraction) * 1000.0);
			LMLyricLine *entry = [[LMLyricLine alloc] init];
			entry.timeMs = timeMs;
			entry.text = content;
			entry.translation = @"";
			[result addObject:entry];
		}
	}

	[result sortUsingComparator:^NSComparisonResult(LMLyricLine *a, LMLyricLine *b) {
		if (a.timeMs < b.timeMs) return NSOrderedAscending;
		if (a.timeMs > b.timeMs) return NSOrderedDescending;
		return NSOrderedSame;
	}];
	return result;
}

+ (NSArray *)parsePlainTextBody:(NSString *)body {
	if (![body isKindOfClass:[NSString class]] || [body length] == 0) {
		return @[];
	}
	NSArray *raw = [body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	NSMutableArray *result = [NSMutableArray array];
	for (NSString *rawLine in raw) {
		NSString *line = [rawLine stringByTrimmingCharactersInSet:ws];
		if ([line length] == 0) continue;
		LMLyricLine *entry = [[LMLyricLine alloc] init];
		entry.timeMs = 0;
		entry.text = line;
		entry.translation = @"";
		[result addObject:entry];
	}
	return result;
}

+ (NSArray *)parseYRCBody:(NSString *)body {
	if (![body isKindOfClass:[NSString class]] || [body length] == 0) {
		return @[];
	}
	NSRegularExpression *headRegex = [NSRegularExpression
		regularExpressionWithPattern:@"^\\[(\\d+),(\\d+)\\]"
							 options:0
							   error:NULL];
	NSRegularExpression *wordRegex = [NSRegularExpression
		regularExpressionWithPattern:@"\\((\\d+),(\\d+),\\d+\\)([^(]*)"
							 options:0
							   error:NULL];
	if (headRegex == nil || wordRegex == nil) {
		return @[];
	}

	NSMutableArray *result = [NSMutableArray array];
	NSArray *lines = [body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];

	for (NSString *rawLine in lines) {
		NSString *line = [rawLine stringByTrimmingCharactersInSet:ws];
		if ([line length] == 0) {
			continue;
		}
		NSTextCheckingResult *head = [headRegex firstMatchInString:line
														   options:0
															 range:NSMakeRange(0, [line length])];
		if (head == nil) {
			continue;
		}
		NSInteger startMs = [[line substringWithRange:[head rangeAtIndex:1]] integerValue];
		NSArray *words = [wordRegex matchesInString:line options:0 range:NSMakeRange(0, [line length])];
		NSMutableArray *pieces = [NSMutableArray arrayWithCapacity:[words count]];
		for (NSTextCheckingResult *word in words) {
			NSString *piece = [line substringWithRange:[word rangeAtIndex:3]];
			if ([[piece stringByTrimmingCharactersInSet:ws] length] == 0) {
				if ([pieces count] > 0) {
					NSUInteger last = [pieces count] - 1;
					[pieces replaceObjectAtIndex:last
									  withObject:[[pieces objectAtIndex:last] stringByAppendingString:piece]];
				}
				continue;
			}
			[pieces addObject:piece];
		}
		NSString *text = [[pieces componentsJoinedByString:@""] stringByTrimmingCharactersInSet:ws];
		LMLyricLine *entry = [[LMLyricLine alloc] init];
		entry.timeMs = startMs;
		entry.text = text;
		entry.translation = @"";
		[result addObject:entry];
	}

	[result sortUsingComparator:^NSComparisonResult(LMLyricLine *a, LMLyricLine *b) {
		if (a.timeMs < b.timeMs) return NSOrderedAscending;
		if (a.timeMs > b.timeMs) return NSOrderedDescending;
		return NSOrderedSame;
	}];
	return result;
}

+ (NSUInteger)nearestIndexForTimeMs:(NSInteger)timeMs inEntries:(NSArray *)entries {
	NSUInteger best = NSNotFound;
	NSInteger bestDiff = NSIntegerMax;
	NSUInteger count = [entries count];
	for (NSUInteger i = 0; i < count; i++) {
		LMLyricLine *cand = [entries objectAtIndex:i];
		NSInteger diff = labs((long)(cand.timeMs - timeMs));
		if (diff < bestDiff) {
			bestDiff = diff;
			best = i;
		}
	}
	if (best == NSNotFound || bestDiff >= 1500) {
		return NSNotFound;
	}
	return best;
}

+ (NSString *)lyricStringFromResponse:(NSDictionary *)json key:(NSString *)key {
	id section = [json objectForKey:key];
	if ([section isKindOfClass:[NSDictionary class]]) {
		id lyric = [section objectForKey:@"lyric"];
		if ([lyric isKindOfClass:[NSString class]]) {
			return lyric;
		}
	}
	return @"";
}

+ (NSArray *)linesFromLyricResponse:(NSDictionary *)json {
	if (![json isKindOfClass:[NSDictionary class]]) {
		return @[];
	}
	NSArray *original = [self parseLRCBody:[self lyricStringFromResponse:json key:@"lrc"]];
	NSArray *translation = [self parseLRCBody:[self lyricStringFromResponse:json key:@"tlyric"]];
	if ([original count] == 0) {
		original = [self parseYRCBody:[self lyricStringFromResponse:json key:@"yrc"]];
	}

	NSMutableArray *merged = [NSMutableArray arrayWithCapacity:[original count]];
	for (LMLyricLine *entry in original) {
		if ([entry.text length] == 0) {
			continue;
		}
		NSString *translated = @"";
		NSUInteger idx = [self nearestIndexForTimeMs:entry.timeMs inEntries:translation];
		if (idx != NSNotFound) {
			translated = [(LMLyricLine *)[translation objectAtIndex:idx] text] ?: @"";
		}
		LMLyricLine *line = [[LMLyricLine alloc] init];
		line.timeMs = entry.timeMs;
		line.text = entry.text;
		line.translation = translated;
		[merged addObject:line];
	}

	[merged sortUsingComparator:^NSComparisonResult(LMLyricLine *a, LMLyricLine *b) {
		if (a.timeMs < b.timeMs) return NSOrderedAscending;
		if (a.timeMs > b.timeMs) return NSOrderedDescending;
		return NSOrderedSame;
	}];
	return merged;
}

@end
