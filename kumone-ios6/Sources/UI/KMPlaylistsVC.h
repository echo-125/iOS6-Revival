#import "KMTableViewController.h"

@interface KMPlaylistsVC : KMTableViewController

- (instancetype)initWithRadarMode;

@property (nonatomic, readonly) BOOL radarMode;

- (void)reload;

// Direct entry points for shortcuts (also callable by autotest).
- (void)openDaily;
- (void)startPersonalFM;
- (void)startHeartbeatMode;
- (void)openCloudDisk;
- (void)openRadarPlaylists;
- (void)openLocalMusic;

@end
