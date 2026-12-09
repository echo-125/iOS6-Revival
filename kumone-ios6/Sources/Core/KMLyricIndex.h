#import <Foundation/Foundation.h>

@class KMLyricLine;

// Holds the gateway's already-sorted lyric lines and answers "what is playing
// now" in O(log N). The client never parses LRC itself.
@interface KMLyricIndex : NSObject

// Replaces the whole index. `lines` must be sorted by timeMs ascending; the
// gateway guarantees that, and the index sorts defensively if it is not.
- (void)setLines:(NSArray *)lines;
- (void)setLines:(NSArray *)lines untimed:(BOOL)untimed;
- (void)clear;

@property (nonatomic, readonly) NSUInteger count;
@property (nonatomic, readonly) BOOL hasTranslations;
@property (nonatomic, readonly) BOOL isUntimed;

// Index of the line active at `timeMs`, or NSNotFound before the first line.
- (NSUInteger)indexForTimeMs:(NSInteger)timeMs;

// Text of the active line, or nil when nothing is active yet.
- (NSString *)currentTextForTimeMs:(NSInteger)timeMs;
- (NSString *)currentTranslationForTimeMs:(NSInteger)timeMs;

// Text of the line after the active one, for the second row on the player page.
- (NSString *)nextTextForTimeMs:(NSInteger)timeMs;

// The line object at an index, or nil when out of range.
- (KMLyricLine *)lineAtIndex:(NSUInteger)index;

@end
