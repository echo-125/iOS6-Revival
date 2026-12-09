#import "KMLyricLine.h"

@implementation KMLyricLine

+ (instancetype)lineWithArray:(NSArray *)array {
	if (![array isKindOfClass:[NSArray class]] || [array count] < 2) {
		return nil;
	}
	KMLyricLine *line = [[KMLyricLine alloc] init];

	id value = [array objectAtIndex:0];
	line.timeMs = [value isKindOfClass:[NSNumber class]] ? [value integerValue] : 0;

	value = [array objectAtIndex:1];
	line.text = [value isKindOfClass:[NSString class]] ? value : @"";

	if ([array count] > 2) {
		value = [array objectAtIndex:2];
		line.translation = [value isKindOfClass:[NSString class]] ? value : @"";
	} else {
		line.translation = @"";
	}

	return line;
}

- (NSString *)description {
	return [NSString stringWithFormat:@"<KMLyricLine %ld ms %@ | %@>",
		(long)self.timeMs, self.text, self.translation];
}

@end
