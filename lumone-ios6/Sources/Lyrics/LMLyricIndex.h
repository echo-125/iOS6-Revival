#import <Foundation/Foundation.h>

@class LMLyricLine;

// Holds already-sorted lyric lines and answers "what is playing now" in O(log N).
@interface LMLyricIndex : NSObject

- (void)setLines:(NSArray *)lines;
- (void)setLines:(NSArray *)lines untimed:(BOOL)untimed;
- (void)clear;

@property (nonatomic, readonly) NSUInteger count;
@property (nonatomic, readonly) BOOL hasTranslations;
@property (nonatomic, readonly) BOOL isUntimed;

- (NSUInteger)indexForTimeMs:(NSInteger)timeMs;
- (NSString *)currentTextForTimeMs:(NSInteger)timeMs;
- (NSString *)currentTranslationForTimeMs:(NSInteger)timeMs;
- (NSString *)nextTextForTimeMs:(NSInteger)timeMs;
- (LMLyricLine *)lineAtIndex:(NSUInteger)index;

@end
