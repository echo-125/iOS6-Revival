#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, PPHotWordStyle) {
    PPHotWordStyleRank = 0,     // full-width v1.2.1 style (kept as fallback)
    PPHotWordStyleRankCard = 1, // v1.3.2 ranking page: inset white card rows, arrow on the right
    PPHotWordStyleLanding = 2   // v1.3.2 search landing: inset card rows, compact 40 pt height
};

// v1.3.2: one hot-search row with the unified rank palette:
//   1 = #FB7299 (bold), 2 = #FF6B00 (bold), 3 = #F5A623 (bold), 4-50 = #999999;
//   pinned rows use a pink "置顶" micro badge; a solid 热/新 micro badge and a
//   light chevron sit at the right. `_rankLabel` / `_wordLabel` remain the
//   public KVC entry points used by the v1.2.1 autotest contract.
@interface PPHotWordCell : UITableViewCell
- (void)configureWithHotWord:(id)word displayRank:(NSInteger)rank;
- (void)configureWithHotWord:(id)word displayRank:(NSInteger)rank style:(PPHotWordStyle)style topEdge:(BOOL)topEdge bottomEdge:(BOOL)bottomEdge;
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
