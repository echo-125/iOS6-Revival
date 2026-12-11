#import <UIKit/UIKit.h>

@class LMPlaylist;

// Fixed 68pt row: 52x52 pre-baked cover + name + track count.
@interface LMPlaylistRow : UITableViewCell
- (void)configureWithPlaylist:(LMPlaylist *)playlist;
@end
