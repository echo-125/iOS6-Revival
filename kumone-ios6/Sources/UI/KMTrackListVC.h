#import "KMTableViewController.h"

@class KMPlaylist;

typedef NS_ENUM(NSInteger, KMTrackListSourceType) {
	KMTrackListSourcePlaylist = 0,
	KMTrackListSourceCloud,
	KMTrackListSourceArtist,
	KMTrackListSourceAlbum,
	KMTrackListSourceLocal,
};

// Reusable track list for playlists, daily recommendations, personal cloud disk,
// artist hot songs, album tracks, and local device library.
@interface KMTrackListVC : KMTableViewController

- (instancetype)initWithPlaylist:(KMPlaylist *)playlist;
- (instancetype)initWithCloud;
- (instancetype)initWithArtistId:(long long)artistId name:(NSString *)name;
- (instancetype)initWithAlbumId:(long long)albumId name:(NSString *)name;
- (instancetype)initWithLocalMusic;

@property (nonatomic, readonly) KMTrackListSourceType sourceType;
@property (nonatomic, readonly) BOOL cloudHasMore;
@property (nonatomic, readonly) NSInteger cloudTotalCount;

- (void)reload;
- (void)loadMoreCloudTracks;

@end
