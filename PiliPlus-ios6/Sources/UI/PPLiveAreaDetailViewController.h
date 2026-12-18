#import <UIKit/UIKit.h>

// v1.4.0: one sub-category live list (标准次级页, pink nav bar). Sort tabs come
// from the server's new_tags, the list honours the app-wide 直播双列显示 switch,
// supports pull-to-refresh / paging / retry, and opens the live player.
@interface PPLiveAreaDetailViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, assign, readonly) NSInteger parentAreaId;
@property (nonatomic, assign, readonly) NSInteger areaId;
@property (nonatomic, copy, readonly) NSString *areaName;
@property (nonatomic, assign, readonly) NSInteger roomCount;
@property (nonatomic, assign, readonly) NSInteger sortTagCount;
@property (nonatomic, assign, readonly) BOOL isDoubleColumn;

- (instancetype)initWithParentAreaId:(NSInteger)parentAreaId
                              areaId:(NSInteger)areaId
                            areaName:(NSString *)areaName;
- (void)selectSortAtIndex:(NSInteger)index;
- (void)reloadList;
- (void)applyLayoutPreference;
- (void)openRoomAtIndex:(NSInteger)index;
@end
