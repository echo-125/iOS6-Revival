#import <UIKit/UIKit.h>

// v1.2.1: one hot-search row: [rank] [keyword / show_name] [optional tag text].
@interface PPHotWordCell : UITableViewCell
- (void)configureWithHotWord:(id)word displayRank:(NSInteger)rank;
@end

// v1.2.1: full hot-search ranking page ("热搜榜单"), a secondary page pushed on
// the search navigation stack (standard pink nav bar is restored automatically
// by PPRootTabBarController). Fetches /x/v2/search/trending/ranking?limit=50
// with data.top_list merged in front, pull-to-refresh, unified loading overlay
// and tappable retry on failure. Selecting a row returns to the search page and
// immediately starts a search with that keyword.
@interface PPHotSearchRankViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, copy) void (^onSelectKeyword)(NSString *keyword);
@property (nonatomic, assign, readonly) NSInteger loadedItemCount;
- (void)reloadHotRank;
@end
