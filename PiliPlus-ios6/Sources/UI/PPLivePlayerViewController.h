#import <UIKit/UIKit.h>
@class PPLiveRoomItem;

// v1.3.2 live PoC: minimal read-only live player. Top 16:9 AVPlayer surface with
// gradient scrims and back / pause / reconnect / quality-cycle / fullscreen
// controls; below it only streamer avatar, room title, category and live state.
// No danmaku, no chat room, no gifts and no write interactions.
@interface PPLivePlayerViewController : UIViewController
@property (nonatomic, assign, readonly) BOOL isFullscreenMode;
@property (nonatomic, assign, readonly) NSInteger selectedQN;
@property (nonatomic, copy, readonly) NSString *displayedQualityLabel;
@property (nonatomic, copy, readonly) NSString *activeRoomTitle;
- (instancetype)initWithRoom:(PPLiveRoomItem *)room;
- (instancetype)initWithRoomId:(long long)roomId;
@end
