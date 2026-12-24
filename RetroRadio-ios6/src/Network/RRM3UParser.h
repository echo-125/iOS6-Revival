#import <Foundation/Foundation.h>

@interface RRM3UParser : NSObject

+ (BOOL)isPlaylistURL:(NSString *)urlString;
+ (BOOL)isHLSURL:(NSString *)urlString;
+ (BOOL)isHLSPlaylistContent:(NSString *)content;

// Extracts first playable stream URL from a .m3u / .pls playlist body.
+ (NSString *)firstStreamURLFromPlaylist:(NSString *)content baseURL:(NSString *)baseURL;

// Parses all entries in an .m3u or .pls file into RRStation objects.
+ (NSArray *)parseStationsFromPlaylist:(NSString *)content baseURL:(NSString *)baseURL;

@end
