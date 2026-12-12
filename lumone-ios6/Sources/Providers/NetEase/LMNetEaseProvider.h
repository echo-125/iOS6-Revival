#import <Foundation/Foundation.h>
#import "LMProviderProtocol.h"

@class LNKTask;
@class LMPlaylist;
@class LMTrack;
@class LMPlaybackResource;

extern NSString *const kLMLikedTracksDidChangeNotification;

typedef NS_ENUM(NSInteger, LMSearchType) {
	LMSearchTypeSong     = 1,
	LMSearchTypeAlbum    = 10,
	LMSearchTypeArtist   = 100,
	LMSearchTypePlaylist = 1000,
};

typedef void (^LMProviderJSONCompletion)(NSDictionary *json, NSError *error);
typedef void (^LMProviderTracksCompletion)(NSArray *tracks, NSError *error);
typedef void (^LMProviderPlaylistsPageCompletion)(NSArray *playlists, BOOL hasMore, NSError *error);
typedef void (^LMProviderCloudCompletion)(NSArray *tracks, BOOL hasMore, NSInteger totalCount, NSError *error);
typedef void (^LMProviderSearchCompletion)(NSArray *items, BOOL hasMore, NSError *error);
typedef void (^LMProviderResourceCompletion)(LMPlaybackResource *resource, NSError *error);

// NetEase eapi provider. All control traffic goes through a single LNK client
// (HTTPS only); there is no cleartext fallback anywhere.
@interface LMNetEaseProvider : NSObject <LMProviderProtocol>

+ (instancetype)shared;

// Low-level eapi request (path is relative to /api, e.g. @"/nuser/account/get").
- (LNKTask *)postEAPI:(NSString *)path
              payload:(NSDictionary *)payload
       absorbCookies:(BOOL)absorbCookies
              timeout:(NSTimeInterval)timeout
           completion:(LMProviderJSONCompletion)completion;

// Same, but lets specific biz codes pass through as success (e.g. QR 800/801/802).
- (LNKTask *)postEAPI:(NSString *)path
              payload:(NSDictionary *)payload
       absorbCookies:(BOOL)absorbCookies
     passthroughCodes:(NSSet *)passthroughCodes
              timeout:(NSTimeInterval)timeout
           completion:(LMProviderJSONCompletion)completion;

// ---- account ----
- (void)fetchAccountWithCompletion:(LMProviderJSONCompletion)completion;

// ---- library ----
- (void)fetchPlaylistsWithOffset:(NSInteger)offset
                           limit:(NSInteger)limit
                      completion:(LMProviderPlaylistsPageCompletion)completion;
- (void)fetchPlaylistTracks:(NSString *)playlistId completion:(LMProviderTracksCompletion)completion;
- (void)fetchDailyRecommendWithCompletion:(LMProviderTracksCompletion)completion;
- (void)fetchPersonalFMWithCompletion:(LMProviderTracksCompletion)completion;
- (void)fmTrashTrackId:(long long)trackId completion:(void (^)(NSError *error))completion;
- (void)fetchIntelligenceTracksWithSeedId:(long long)seedId
                                playlistId:(long long)playlistId
                                completion:(LMProviderTracksCompletion)completion;
- (void)fetchCloudTracksWithOffset:(NSInteger)offset
                             limit:(NSInteger)limit
                        completion:(LMProviderCloudCompletion)completion;
- (void)fetchArtistHotTracks:(long long)artistId completion:(LMProviderTracksCompletion)completion;
- (void)fetchAlbumTracks:(long long)albumId completion:(LMProviderTracksCompletion)completion;
- (void)fetchLikedTrackIDsWithCompletion:(void (^)(NSSet *likedIds, NSError *error))completion;
- (void)setTrackId:(long long)trackId liked:(BOOL)liked completion:(void (^)(NSError *error))completion;
- (NSSet *)likedTrackIDs;
- (BOOL)isTrackLiked:(long long)trackId;
- (void)refreshLikedTrackIDsIfNeeded;

// ---- search & lyrics ----
- (void)searchWithKeywords:(NSString *)keywords
                      type:(LMSearchType)type
                     limit:(NSInteger)limit
                    offset:(NSInteger)offset
                completion:(LMProviderSearchCompletion)completion;
- (void)fetchLyricJSONForTrackId:(long long)trackId completion:(LMProviderJSONCompletion)completion;

// ---- playback / images ----
- (void)resolvePlaybackResourceForTrack:(LMTrack *)track completion:(LMProviderResourceCompletion)completion;
- (NSURL *)coverURLForPath:(NSString *)path size:(NSInteger)size;

@end
