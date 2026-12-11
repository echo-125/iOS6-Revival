#import <Foundation/Foundation.h>
#import "LMNetEaseProvider.h"

typedef void (^LMLibraryPlaylistsCompletion)(NSArray *playlists, BOOL hasMore, NSError *error);
typedef void (^LMLibraryTracksCompletion)(NSArray *tracks, NSError *error);
typedef void (^LMLibraryCloudCompletion)(NSArray *tracks, BOOL hasMore, NSInteger totalCount, NSError *error);
typedef void (^LMLibrarySearchCompletion)(NSArray *items, BOOL hasMore, NSError *error);

// Library facade over LMNetEaseProvider with TTL disk caching (playlists 10 min,
// cloud 24 h) and uniform 301 -> NeedsLogin surfacing.
@interface LMLibraryService : NSObject

+ (instancetype)shared;

- (void)fetchPlaylistsWithOffset:(NSInteger)offset limit:(NSInteger)limit
                      completion:(LMLibraryPlaylistsCompletion)completion;
- (void)fetchPlaylistTracks:(NSString *)playlistId completion:(LMLibraryTracksCompletion)completion;
- (void)fetchDailyRecommendWithCompletion:(LMLibraryTracksCompletion)completion;
- (void)fetchPersonalFMWithCompletion:(LMLibraryTracksCompletion)completion;
- (void)fetchCloudTracksWithOffset:(NSInteger)offset limit:(NSInteger)limit
                        completion:(LMLibraryCloudCompletion)completion;
- (void)fetchArtistHotTracks:(long long)artistId completion:(LMLibraryTracksCompletion)completion;
- (void)fetchAlbumTracks:(long long)albumId completion:(LMLibraryTracksCompletion)completion;
- (void)searchWithKeywords:(NSString *)keywords type:(LMSearchType)type
                     limit:(NSInteger)limit offset:(NSInteger)offset
                completion:(LMLibrarySearchCompletion)completion;

- (void)clearAllCaches;

@end
