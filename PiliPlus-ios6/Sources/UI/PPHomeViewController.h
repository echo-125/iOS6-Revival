#import <UIKit/UIKit.h>

@interface PPHomeViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UIScrollViewDelegate>
@property (nonatomic, assign, readonly) NSInteger currentChannel;
@property (nonatomic, assign, readonly) BOOL isDoubleColumn;
@property (nonatomic, assign, readonly) NSInteger visibleItemCount;
@property (nonatomic, assign, readonly) NSInteger visibleRowCount;
@property (nonatomic, assign, readonly) BOOL isShowingLivePlaceholder;
- (void)selectChannel:(NSInteger)channel;
- (void)reloadForLayoutChange;
- (void)syncLayoutFromPreferences;
- (BOOL)isDoubleColumnForChannel:(NSInteger)channel;
@end
