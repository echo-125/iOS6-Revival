#import <Foundation/Foundation.h>

// One lyric line. The gateway already parses LRC and sorts by time, so the
// client never runs a regex: it just holds the ordered array.
@interface KMLyricLine : NSObject

@property (nonatomic, assign) NSInteger timeMs;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *translation;

// Builds a line from the gateway's [ms, "original", "translation"] triple.
+ (instancetype)lineWithArray:(NSArray *)array;

@end
