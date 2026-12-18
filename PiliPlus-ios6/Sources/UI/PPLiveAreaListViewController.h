#import <UIKit/UIKit.h>
@class PPLiveTagItem;

// v1.4.0: "全部直播分类" page. Left rail lists every big category, the right
// pane shows that category's sub tags as a two-column pill grid. Pure frame
// layout, pre-rendered PNG pills, zero offscreen corner rendering.
@interface PPLiveAreaListViewController : UIViewController
@property (nonatomic, assign, readonly) NSInteger groupCount;
@property (nonatomic, assign, readonly) NSInteger subTagCount;
@property (nonatomic, copy, readonly) NSString *selectedGroupName;
- (void)selectGroupAtIndex:(NSInteger)index;
- (void)openTagAtIndex:(NSInteger)index;
@end