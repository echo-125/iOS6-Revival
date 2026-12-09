#import <Foundation/Foundation.h>

// Client-side LRC / yrc + tlyric parser, ported from gateway/app/lyrics.py.
@interface KMLyricParser : NSObject

// Parses a NetEase `/song/lyric` or `/song/lyric/v1` JSON dictionary into an
// ascending-time array of KMLyricLine objects (combining original + translation).
+ (NSArray *)linesFromLyricResponse:(NSDictionary *)json;

// Exposed for unit testing / direct parsing.
+ (NSArray *)parseLRCBody:(NSString *)body;

@end
