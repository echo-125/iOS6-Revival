#import <Foundation/Foundation.h>

// Client-side LRC / yrc + tlyric parser (migrated from KMLyricParser).
@interface LMLyricParser : NSObject

// Parses a NetEase /song/lyric/v1 (or /song/lyric) JSON into ascending-time
// LMLyricLine objects with original + translation merged.
+ (NSArray *)linesFromLyricResponse:(NSDictionary *)json;

// Exposed for unit tests / direct parsing.
+ (NSArray *)parseLRCBody:(NSString *)body;
+ (NSArray *)parsePlainTextBody:(NSString *)body;

@end
