#import "KMLyricIndex.h"
#import "KMLyricLine.h"

@interface KMLyricIndex () {
	// Declared explicitly: a custom setter means the synthesized ivar would
	// otherwise be flagged as unreferenced under -Werror.
	NSArray *_lines;
	BOOL _hasTranslations;
	BOOL _isUntimed;
}
@end

@implementation KMLyricIndex

- (instancetype)init {
	self = [super init];
	if (self) {
		_lines = @[];
	}
	return self;
}

- (NSUInteger)count {
	return [_lines count];
}

- (BOOL)hasTranslations {
	return _hasTranslations;
}

- (BOOL)isUntimed {
	return _isUntimed;
}

- (void)setLines:(NSArray *)lines {
	[self setLines:lines untimed:NO];
}

- (void)setLines:(NSArray *)lines untimed:(BOOL)untimed {
	_isUntimed = untimed;
	if (![lines isKindOfClass:[NSArray class]] || [lines count] == 0) {
		_lines = @[];
		_hasTranslations = NO;
		_isUntimed = NO;
		return;
	}
	BOOL foundTranslation = NO;
	BOOL sorted = YES;
	NSInteger previous = NSIntegerMin;
	NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
	for (KMLyricLine *line in lines) {
		if (!foundTranslation && [line.translation length] > 0 &&
			[[line.translation stringByTrimmingCharactersInSet:ws] length] > 0) {
			foundTranslation = YES;
		}
		if (!untimed && line.timeMs < previous) {
			sorted = NO;
		}
		previous = line.timeMs;
	}
	_hasTranslations = foundTranslation;
	if (sorted || untimed) {
		_lines = [lines copy];
		return;
	}
	_lines = [lines sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
		NSInteger left = [(KMLyricLine *)a timeMs];
		NSInteger right = [(KMLyricLine *)b timeMs];
		if (left < right) {
			return NSOrderedAscending;
		}
		if (left > right) {
			return NSOrderedDescending;
		}
		return NSOrderedSame;
	}];
}

- (void)clear {
	_lines = @[];
	_hasTranslations = NO;
	_isUntimed = NO;
}

- (KMLyricLine *)lineAtIndex:(NSUInteger)index {
	if (index >= [_lines count]) {
		return nil;
	}
	return [_lines objectAtIndex:index];
}

// Binary search for the last line whose time is <= timeMs.
- (NSUInteger)indexForTimeMs:(NSInteger)timeMs {
	if (_isUntimed) {
		return NSNotFound;
	}
	NSUInteger count = [_lines count];
	if (count == 0) {
		return NSNotFound;
	}
	if (timeMs < [(KMLyricLine *)[_lines objectAtIndex:0] timeMs]) {
		return NSNotFound;
	}

	NSUInteger low = 0;
	NSUInteger high = count - 1;
	NSUInteger answer = NSNotFound;
	while (low <= high) {
		NSUInteger middle = low + (high - low) / 2;
		NSInteger middleTime = [(KMLyricLine *)[_lines objectAtIndex:middle] timeMs];
		if (middleTime <= timeMs) {
			answer = middle;
			low = middle + 1;
		} else {
			if (middle == 0) {
				break;
			}
			high = middle - 1;
		}
	}
	return answer;
}

- (NSString *)currentTextForTimeMs:(NSInteger)timeMs {
	NSUInteger index = [self indexForTimeMs:timeMs];
	if (index == NSNotFound) {
		return nil;
	}
	return [(KMLyricLine *)[_lines objectAtIndex:index] text];
}

- (NSString *)currentTranslationForTimeMs:(NSInteger)timeMs {
	NSUInteger index = [self indexForTimeMs:timeMs];
	if (index == NSNotFound) {
		return nil;
	}
	return [(KMLyricLine *)[_lines objectAtIndex:index] translation];
}

- (NSString *)nextTextForTimeMs:(NSInteger)timeMs {
	NSUInteger index = [self indexForTimeMs:timeMs];
	NSUInteger next = (index == NSNotFound) ? 0 : index + 1;
	if (next >= [_lines count]) {
		return nil;
	}
	return [(KMLyricLine *)[_lines objectAtIndex:next] text];
}

@end
