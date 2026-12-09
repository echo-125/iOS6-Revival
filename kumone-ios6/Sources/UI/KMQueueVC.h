#import <UIKit/UIKit.h>

// The playback queue, pushed from the player page.
// Fixed 50pt custom cells, top 28pt status bar, auto-scroll to active track.
@interface KMQueueVC : UIViewController

@property (nonatomic, readonly) UITableView *tableView;

// Reloads from the player's current queue.
- (void)reload;
- (void)scrollToCurrentTrackAnimated:(BOOL)animated;

@end
