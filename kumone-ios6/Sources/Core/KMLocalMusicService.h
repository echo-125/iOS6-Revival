#import <Foundation/Foundation.h>

@class KMTrack;

extern NSString *const kKMLocalMusicCacheDidUpdateNotification;

@interface KMLocalLyricResult : NSObject
@property (nonatomic, copy) NSArray *lines;
@property (nonatomic, assign) BOOL untimed;
@property (nonatomic, copy) NSString *sourceLabel;
@property (nonatomic, assign) NSInteger tier; // 0=none, 1=cache/external, 2=embedded, 3=online match
@end

// Reads playable local audio tracks from the device's native iPod/Music library
// via MPMediaQuery without decoding or retaining artwork bitmaps in memory,
// and resolves 3-tier lyrics (external LRC/cache -> embedded -> online match).
@interface KMLocalMusicService : NSObject

+ (instancetype)shared;

- (NSArray *)scanLocalTracksSync;
- (void)scanAndCacheLocalTracksWithCompletion:(void (^)(NSArray *tracks, NSError *error))completion;
- (void)fetchLocalTracksWithCompletion:(void (^)(NSArray *tracks, NSError *error))completion;
- (void)fetchLocalTrackCountWithCompletion:(void (^)(NSUInteger count))completion;

- (NSString *)localMusicCacheFilePath;
- (BOOL)hasLocalMusicCache;
- (NSUInteger)cachedLocalTrackCount;
- (NSArray *)loadCachedLocalTracks;
- (void)clearLocalMusicCache;

- (NSString *)localLyricsCacheDirectory;
- (NSString *)externalLyricsDirectory;
- (void)clearLocalLyricsCache;
- (void)fetchLyricsForLocalTrack:(KMTrack *)track
					  completion:(void (^)(KMLocalLyricResult *result))completion;

@end
