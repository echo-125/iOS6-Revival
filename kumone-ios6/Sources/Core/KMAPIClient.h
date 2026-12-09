#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class KMTrack;
@class KMPlaylist;
@class KMLyricLine;

extern NSString *const kKMAPIErrorDomain;
extern NSString *const kKMLikedTracksDidChangeNotification;

typedef NS_ENUM(NSInteger, KMAudioQuality) {
	KMAudioQualityStandard = 0, // 128 kbps MP3/AAC (default)
	KMAudioQualityLowest   = 1, // 64 -> 96 -> 128 kbps fallback
};

typedef NS_ENUM(NSInteger, KMSearchType) {
	KMSearchTypeSong     = 1,
	KMSearchTypeAlbum    = 10,
	KMSearchTypeArtist   = 100,
	KMSearchTypePlaylist = 1000,
};

@interface KMAudioEntry : NSObject
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, copy) NSString *mime;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, assign) NSInteger bitrate;
@property (nonatomic, assign) BOOL isTrial;
@property (nonatomic, assign) NSTimeInterval expiresAt;
@end

typedef void (^KMAPIHealthCompletion)(BOOL ok, BOOL loggedIn, NSString *uid, NSError *error);
typedef void (^KMAPIQRCompletion)(NSString *key, UIImage *qrImage, NSError *error);
typedef void (^KMAPIQRCheckCompletion)(NSInteger code, NSString *nickname, NSError *error);
typedef void (^KMAPIEmptyCompletion)(NSError *error);
typedef void (^KMAPIPlaylistsCompletion)(NSArray *playlists, NSError *error);
typedef void (^KMAPIPlaylistsPageCompletion)(NSArray *playlists, BOOL hasMore, NSError *error);
typedef void (^KMAPITracksCompletion)(NSArray *tracks, NSError *error);
typedef void (^KMAPICloudPageCompletion)(NSArray *tracks, BOOL hasMore, NSInteger totalCount, NSError *error);
typedef void (^KMAPISearchCompletion)(NSArray *items, BOOL hasMore, NSError *error);
typedef void (^KMAPILyricCompletion)(NSArray *lines, NSError *error);
typedef void (^KMAPIAudioCompletion)(KMAudioEntry *entry, NSError *error);

// Standalone direct-connect client talking directly to NetEase eapi + CDN +
// unblock sources using NSURLConnection on a private NSOperationQueue.
// Every completion block is invoked on the main queue.
@interface KMAPIClient : NSObject

+ (instancetype)sharedClient;

// Persisted playback/lyric preferences (NSUserDefaults).
@property (nonatomic, assign) KMAudioQuality audioQuality;
@property (nonatomic, assign) BOOL showLyricTranslation;

// In-memory liked track IDs (NSNumber<long long>).
@property (nonatomic, readonly) NSSet *likedTrackIDs;
- (BOOL)isTrackLiked:(long long)trackId;

// ---- auth & connectivity ----
- (void)checkHealth:(KMAPIHealthCompletion)completion;
- (void)createQR:(KMAPIQRCompletion)completion;
- (void)checkQRWithKey:(NSString *)key completion:(KMAPIQRCheckCompletion)completion;
- (void)logout:(KMAPIEmptyCompletion)completion;

// ---- user library & playlists ----
- (void)fetchPlaylists:(KMAPIPlaylistsCompletion)completion;
- (void)fetchPlaylistsWithOffset:(NSInteger)offset
						   limit:(NSInteger)limit
					  completion:(KMAPIPlaylistsPageCompletion)completion;
- (NSString *)playlistsCacheFilePath;
- (NSArray *)loadCachedPlaylists;
- (void)saveCachedPlaylists:(NSArray *)playlists;
- (void)clearPlaylistsCache;
- (void)fetchPlaylistTracks:(NSString *)playlistId completion:(KMAPITracksCompletion)completion;
- (void)fetchRadarPlaylists:(KMAPIPlaylistsCompletion)completion;
- (void)fetchCloudTracksWithOffset:(NSInteger)offset
							 limit:(NSInteger)limit
						completion:(KMAPICloudPageCompletion)completion;
- (NSString *)cloudCacheFilePath;
- (NSArray *)loadCachedCloudTracks;
- (void)saveCachedCloudTracks:(NSArray *)tracks;
- (void)clearCloudCache;
- (void)fetchArtistHotTracks:(long long)artistId completion:(KMAPITracksCompletion)completion;
- (void)fetchAlbumTracks:(long long)albumId completion:(KMAPITracksCompletion)completion;

// ---- liked / FM / heartbeat ----
- (void)fetchLikedTrackIDs:(void (^)(NSSet *likedIds, NSError *error))completion;
- (void)setTrackId:(long long)trackId liked:(BOOL)liked completion:(KMAPIEmptyCompletion)completion;
- (void)fetchPersonalFM:(KMAPITracksCompletion)completion;
- (void)fmTrashTrackId:(long long)trackId completion:(KMAPIEmptyCompletion)completion;
- (void)fetchIntelligenceTracksWithSeedId:(long long)seedId
								 playlistId:(long long)playlistId
								 completion:(KMAPITracksCompletion)completion;

// ---- search & lyrics ----
- (void)searchWithKeywords:(NSString *)keywords
					  type:(KMSearchType)type
					 limit:(NSInteger)limit
					offset:(NSInteger)offset
				completion:(KMAPISearchCompletion)completion;
- (void)fetchLyricForTrackId:(long long)trackId completion:(KMAPILyricCompletion)completion;

// ---- audio URL resolution (10 min in-memory cache, zero disk caching) ----
- (void)resolveAudioForTrack:(KMTrack *)track completion:(KMAPIAudioCompletion)completion;
- (KMAudioEntry *)cachedAudioEntryForTrackId:(long long)trackId;
- (void)invalidateAudioCacheForTrackId:(long long)trackId;
- (void)clearAudioURLCache;

// ---- direct image CDN URL ----
- (NSURL *)coverURLForPath:(NSString *)path size:(NSInteger)size;

@end
