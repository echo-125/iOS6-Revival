#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class LMTrack;

// Local library: MPMediaQuery scan (skips items without assetURL), local:<pid>
// global keys, a cached count, and a three-tier lyric lookup.
@interface LMLocalMusicService : NSObject

+ (instancetype)shared;

- (NSArray *)allLocalTracks;      // cached; triggers a scan on first use
- (NSUInteger)trackCount;
- (void)refresh;

// Three-tier lyric lookup: side-loaded /var/mobile/Media/LumoneLyrics/<pid>.lrc
// (UTF-8 BOM / UTF-8 / GB18030 / Latin1) -> cached local_lyrics/<pid>.json ->
// embedded MPMediaItemPropertyLyrics -> online NetEase search + cache.
- (NSArray *)lyricsForLocalTrack:(LMTrack *)track;
- (void)fetchLyricsForLocalTrack:(LMTrack *)track
					  completion:(void (^)(NSArray *lines, BOOL matchedOnline))completion;
- (void)clearLocalLyricsCache;
- (UIImage *)artworkForTrack:(LMTrack *)track size:(CGSize)size;
- (UIImage *)cachedArtworkForTrack:(LMTrack *)track size:(CGSize)size;

@end
