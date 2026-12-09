#import "KMTableViewController.h"
#import "KMAPIClient.h"

extern const NSInteger kKMSearchPageSize;

// Search tab: UISearchBar + 4-category UISegmentedControl (单曲 / 歌手 / 专辑 / 歌单)
// with paging footer. Tapping a song plays it; tapping an artist/album/playlist
// pushes KMTrackListVC directly.
@interface KMSearchVC : KMTableViewController

- (void)searchFor:(NSString *)keywords;
- (void)selectCategoryIndex:(NSInteger)index;
- (void)loadMore;

@property (nonatomic, readonly) UIButton *moreButton;
@property (nonatomic, readonly) UISegmentedControl *categoryControl;

@end
