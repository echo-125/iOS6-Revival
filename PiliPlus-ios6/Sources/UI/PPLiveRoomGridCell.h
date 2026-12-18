#import <UIKit/UIKit.h>
@class PPLiveRoomItem;

// v1.4.0: two 16:9 live cards side by side for the 直播 double-column layout.
// Pure frame layout, white card + 1 px border, pre-rendered 直播中 micro badge.
@interface PPLiveRoomGridCell : UITableViewCell
- (void)configureWithLeftRoom:(PPLiveRoomItem *)left rightRoom:(PPLiveRoomItem *)right;
@property (nonatomic, copy) void (^onSelect)(NSInteger side);
@end