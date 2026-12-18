#import <UIKit/UIKit.h>

@interface PPSpaceViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, assign, readonly) long long mid;
// v1.2.1:投稿排序 (order=pubdate 最新发布 / order=click 最多播放)
@property (nonatomic, copy, readonly) NSString *currentSortOrder;
@property (nonatomic, assign, readonly) NSInteger loadedItemCount;
@property (nonatomic, assign, readonly) NSInteger videoTotal;
- (instancetype)initWithMid:(long long)mid;
- (void)selectSortOrder:(NSString *)order;
@end
