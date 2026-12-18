#import <UIKit/UIKit.h>

@interface PPHomeViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UIScrollViewDelegate>
@property (nonatomic, assign, readonly) NSInteger currentChannel;
@property (nonatomic, assign, readonly) BOOL isDoubleColumn;
@property (nonatomic, assign, readonly) NSInteger visibleItemCount;
@property (nonatomic, assign, readonly) NSInteger visibleRowCount;
@property (nonatomic, assign, readonly) BOOL isShowingLivePlaceholder;
// v1.3.2 live PoC: number of online rooms currently shown in the 直播 segment.
@property (nonatomic, assign, readonly) NSInteger liveRoomCount;
- (void)selectChannel:(NSInteger)channel;
- (void)reloadForLayoutChange;
- (void)syncLayoutFromPreferences;
- (BOOL)isDoubleColumnForChannel:(NSInteger)channel;
@end
