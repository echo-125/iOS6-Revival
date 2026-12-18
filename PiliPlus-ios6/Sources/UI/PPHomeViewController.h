#import <UIKit/UIKit.h>

@interface PPHomeViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UIScrollViewDelegate>
@property (nonatomic, assign, readonly) NSInteger currentChannel;
@property (nonatomic, assign, readonly) BOOL isDoubleColumn;
@property (nonatomic, assign, readonly) NSInteger visibleItemCount;
@property (nonatomic, assign, readonly) NSInteger visibleRowCount;
@property (nonatomic, assign, readonly) BOOL isShowingLivePlaceholder;
// v1.3.2 live PoC: number of online rooms currently shown in the 直播 segment.
@property (nonatomic, assign, readonly) NSInteger liveRoomCount;
// v1.4.0: default category bar state for the 直播 channel.
@property (nonatomic, assign, readonly) NSInteger liveTagCount;
@property (nonatomic, assign, readonly) NSInteger selectedLiveTagIndex;
@property (nonatomic, copy, readonly) NSString *selectedLiveTagTitle;
@property (nonatomic, assign, readonly) BOOL isLiveTagBarVisible;
@property (nonatomic, assign, readonly) BOOL isLiveDoubleColumn;
- (void)selectLiveTagAtIndex:(NSInteger)index;
- (void)selectChannel:(NSInteger)channel;
- (void)reloadForLayoutChange;
- (void)syncLayoutFromPreferences;
- (BOOL)isDoubleColumnForChannel:(NSInteger)channel;
@end
