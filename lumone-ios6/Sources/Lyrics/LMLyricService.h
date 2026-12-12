#import <Foundation/Foundation.h>

typedef void (^LMLyricCompletion)(NSArray *lines, NSError *error);

// Lyric service: external /var/mobile/Media/LumoneLyrics/<id>.lrc (UTF-8 or
// GB18030) first, then NetEase /song/lyric/v1 (with legacy downgrade), with a
// 7-day disk cache on Library/Caches/lumone/lyrics.
@interface LMLyricService : NSObject

+ (instancetype)shared;

- (void)linesForTrackId:(long long)trackId completion:(LMLyricCompletion)completion;

// Path examined for a side-loaded lyric (returns the .lrc path even if absent).
- (NSString *)externalLyricPathForTrackId:(long long)trackId;

// Wipes the lyrics disk cache and recreates the directory, so subsequent
// fetches still persist (a bare removeItemAtPath: kills disk caching for the
// rest of the process because the parent directory never comes back).
- (void)clearCache;

@end
