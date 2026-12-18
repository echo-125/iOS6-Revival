#import <UIKit/UIKit.h>
@class PPLiveRoomItem;

// Minimal read-only live room row: #F4F4F4 page, inset white card with a
// 1 physical pixel #E5E5E5 border, 16:9 cover, title, streamer and online count.
@interface PPLiveRoomCell : UITableViewCell
- (void)configureWithRoom:(PPLiveRoomItem *)room;
@end
