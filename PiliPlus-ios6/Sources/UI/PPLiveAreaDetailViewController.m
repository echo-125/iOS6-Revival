#import "PPLiveAreaDetailViewController.h"
#import "PPLivePlayerViewController.h"
#import "PPLiveRoomCell.h"
#import "PPLiveRoomGridCell.h"
#import "PPLiveAPI.h"
#import "PPLoadingOverlayView.h"
#import "PPImageCache.h"
#import "PPPreferences.h"
#import "PPStateFooterView.h"
#import "PPTheme.h"

static const CGFloat PPLiveDetailSingleRowHeight = 100.0;
static const CGFloat PPLiveDetailDoubleRowHeight = 168.0;
static const CGFloat PPLiveDetailSortBarHeight = 36.0;
static const CGFloat PPLiveDetailSortPillHeight = 26.0;

@implementation PPLiveAreaDetailViewController {
    UITableView *_tableView;
    UIRefreshControl *_refreshControl;
    UIView *_sortBar;
    UIScrollView *_sortScrollView;
    NSMutableArray *_sortButtons;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    UILabel *_emptyLabel;
    NSMutableArray *_rooms;
    NSArray *_sortTags;
    NSInteger _selectedSort;
    NSInteger _page;
    BOOL _hasMore;
    BOOL _loading;
    NSUInteger _loadToken;
    BOOL _doubleColumn;
}

- (instancetype)initWithParentAreaId:(NSInteger)parentAreaId
                              areaId:(NSInteger)areaId
                            areaName:(NSString *)areaName {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _parentAreaId = parentAreaId;
        _areaId = areaId;
        _areaName = [areaName copy] ?: @"";
        _rooms = [NSMutableArray array];
        _sortTags = @[];
        _sortButtons = [NSMutableArray array];
        _selectedSort = -1;
        _page = 1;
        _hasMore = YES;
        _doubleColumn = [PPPreferences sharedPreferences].liveDoubleColumn;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [_areaName length] > 0 ? _areaName : @"直播分类";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    CGFloat height = bounds.size.height > 0.0 ? bounds.size.height : 420.0;

    _sortBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, PPLiveDetailSortBarHeight)];
    _sortBar.backgroundColor = [UIColor whiteColor];
    _sortBar.hidden = YES;
    [self.view addSubview:_sortBar];
    _sortScrollView = [[UIScrollView alloc] initWithFrame:_sortBar.bounds];
    _sortScrollView.showsHorizontalScrollIndicator = NO;
    _sortScrollView.alwaysBounceHorizontal = YES;
    [_sortBar addSubview:_sortScrollView];
    UIView *sortLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPLiveDetailSortBarHeight - 0.5, width, 0.5)];
    sortLine.backgroundColor = [PPTheme separatorColor];
    [_sortBar addSubview:sortLine];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, height) style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];

    _refreshControl = [[UIRefreshControl alloc] init];
    _refreshControl.tintColor = [PPTheme pinkColor];
    [_refreshControl addTarget:self action:@selector(refreshTriggered:) forControlEvents:UIControlEventValueChanged];
    [_tableView addSubview:_refreshControl];

    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    __weak PPLiveAreaDetailViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPLiveAreaDetailViewController *ss = footerSelf;
        if (ss == nil) return;
        if ([ss->_rooms count] == 0) [ss reloadList];
        else [ss loadNextPage];
    };
    _tableView.tableFooterView = _stateFooter;

    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 120.0, width - 32.0, 44.0)
                                     font:[PPTheme fontOfSize:12.5]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];

    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
    [self applyLayoutPreference];
    [self reloadList];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:NO];
    [self updateBottomInset];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateBottomInset];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateBottomInset];
}

// v1.4.1 (review P1-03): keep the last live row fully visible above the tab bar.
- (void)updateBottomInset {
    UITabBar *bar = self.tabBarController.tabBar;
    CGFloat bottom = (bar != nil && !bar.hidden) ? bar.bounds.size.height : 0.0;
    UIEdgeInsets inset = UIEdgeInsetsMake(0.0, 0.0, bottom, 0.0);
    if (UIEdgeInsetsEqualToEdgeInsets(_tableView.contentInset, inset)) return;
    _tableView.contentInset = inset;
    _tableView.scrollIndicatorInsets = inset;
}

- (NSInteger)roomCount { return (NSInteger)[_rooms count]; }
- (NSInteger)sortTagCount { return (NSInteger)[_sortTags count]; }
- (BOOL)isDoubleColumn { return _doubleColumn; }

- (void)applyLayoutPreference {
    BOOL doubleColumn = [PPPreferences sharedPreferences].liveDoubleColumn;
    _doubleColumn = doubleColumn;
    CGFloat top = _sortBar.hidden ? 0.0 : PPLiveDetailSortBarHeight;
    _tableView.frame = CGRectMake(0.0, top, self.view.bounds.size.width, self.view.bounds.size.height - top);
    [_tableView reloadData];
}

- (void)reloadList {
    if (_loading) return;
    _loadToken += 1;
    NSUInteger token = _loadToken;
    _loading = YES;
    _page = 1;
    _hasMore = YES;
    _emptyLabel.hidden = YES;
    [_stateFooter setState:PPStateFooterIdle text:@""];
    if (!_refreshControl.isRefreshing) [_loadingOverlay showWithText:@"正在加载直播..." inView:self.view];
    NSString *sortType = nil;
    if (_selectedSort >= 0 && _selectedSort < (NSInteger)[_sortTags count]) {
        sortType = [(PPLiveSortTag *)[_sortTags objectAtIndex:_selectedSort] sortType];
    }
    __weak PPLiveAreaDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSError *error = nil;
            PPLiveSecondPage *page = [[PPLiveAPI sharedAPI] secondPageForParentArea:weakSelf.parentAreaId
                                                                              area:weakSelf.areaId
                                                                          sortType:sortType
                                                                              page:1
                                                                             error:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPLiveAreaDetailViewController *ss = weakSelf;
                if (ss == nil || token != ss->_loadToken) return;
                ss->_loading = NO;
                [ss->_refreshControl endRefreshing];
                [ss->_loadingOverlay hide];
                if (page == nil || [page.rooms count] == 0) {
                    if (page != nil && [page.sortTags count] > 0 && [ss->_sortTags count] == 0) {
                        ss->_sortTags = page.sortTags;
                        [ss rebuildSortButtons];
                    }
                    [ss->_rooms removeAllObjects];
                    [ss->_tableView reloadData];
                    if (error != nil) {
                        ss->_emptyLabel.text = @"分类直播加载失败\n下拉刷新重试";
                        [ss->_stateFooter setState:PPStateFooterFailed text:@"加载失败，点击重试"];
                    } else {
                        ss->_emptyLabel.text = @"该分类当前没有正在直播的房间";
                        [ss->_stateFooter setState:PPStateFooterNoMore text:@""];
                    }
                    ss->_emptyLabel.hidden = NO;
                    return;
                }
                if ([page.sortTags count] > 0 && [ss->_sortTags count] != [page.sortTags count]) {
                    ss->_sortTags = page.sortTags;
                    [ss rebuildSortButtons];
                } else if ([ss->_sortTags count] == 0 && [page.sortTags count] > 0) {
                    ss->_sortTags = page.sortTags;
                    [ss rebuildSortButtons];
                }
                [ss->_rooms setArray:page.rooms];
                ss->_page = 1;
                ss->_hasMore = page.hasMore;
                ss->_emptyLabel.hidden = YES;
                [ss->_tableView reloadData];
                [ss->_stateFooter setState:(ss->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                      text:(ss->_hasMore ? @"点击加载更多" : @"没有更多直播了")];
                [ss prefetchFromIndex:0 count:8];
            });
        }
    });
}

- (void)loadNextPage {
    if (_loading || !_hasMore) return;
    _loading = YES;
    NSUInteger token = _loadToken;
    NSInteger nextPage = _page + 1;
    [_stateFooter setState:PPStateFooterLoading text:@""];
    NSString *sortType = nil;
    if (_selectedSort >= 0 && _selectedSort < (NSInteger)[_sortTags count]) {
        sortType = [(PPLiveSortTag *)[_sortTags objectAtIndex:_selectedSort] sortType];
    }
    __weak PPLiveAreaDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSError *error = nil;
            PPLiveSecondPage *page = [[PPLiveAPI sharedAPI] secondPageForParentArea:weakSelf.parentAreaId
                                                                              area:weakSelf.areaId
                                                                          sortType:sortType
                                                                              page:nextPage
                                                                             error:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPLiveAreaDetailViewController *ss = weakSelf;
                if (ss == nil || token != ss->_loadToken) return;
                ss->_loading = NO;
                if (page == nil || [page.rooms count] == 0) {
                    ss->_hasMore = NO;
                    [ss->_stateFooter setState:PPStateFooterNoMore text:@"没有更多直播了"];
                    return;
                }
                NSMutableSet *seen = [NSMutableSet set];
                for (PPLiveRoomItem *room in ss->_rooms) [seen addObject:@(room.roomId)];
                for (PPLiveRoomItem *room in page.rooms) {
                    if ([seen containsObject:@(room.roomId)]) continue;
                    [seen addObject:@(room.roomId)];
                    [ss->_rooms addObject:room];
                }
                ss->_page = nextPage;
                ss->_hasMore = page.hasMore;
                [ss->_tableView reloadData];
                [ss->_stateFooter setState:(ss->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                      text:(ss->_hasMore ? @"点击加载更多" : @"没有更多直播了")];
            });
        }
    });
}

- (void)rebuildSortButtons {
    for (UIButton *button in _sortButtons) [button removeFromSuperview];
    [_sortButtons removeAllObjects];
    _sortBar.hidden = ([_sortTags count] == 0);
    UIImage *normal = [[UIImage imageNamed:@"live_tag_bg"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 13.0, 0.0, 13.0)];
    UIImage *selected = [[UIImage imageNamed:@"live_tag_bg_sel"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 13.0, 0.0, 13.0)];
    CGFloat x = 10.0;
    CGFloat pillY = floor((PPLiveDetailSortBarHeight - PPLiveDetailSortPillHeight) / 2.0);
    for (NSUInteger i = 0; i < [_sortTags count]; i++) {
        PPLiveSortTag *tag = [_sortTags objectAtIndex:i];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = (NSInteger)i;
        button.titleLabel.font = [PPTheme fontOfSize:12.0];
        [button setTitle:(tag.name ?: @"") forState:UIControlStateNormal];
        if (normal != nil) [button setBackgroundImage:normal forState:UIControlStateNormal];
        if (selected != nil) [button setBackgroundImage:selected forState:UIControlStateSelected];
        CGSize textSize = [(tag.name ?: @"") sizeWithFont:button.titleLabel.font];
        CGFloat pillWidth = MAX(44.0, ceil(textSize.width) + 24.0);
        button.frame = CGRectMake(x, pillY, pillWidth, PPLiveDetailSortPillHeight);
        [button addTarget:self action:@selector(sortTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_sortScrollView addSubview:button];
        [_sortButtons addObject:button];
        x += pillWidth + 8.0;
    }
    _sortScrollView.contentSize = CGSizeMake(x + 6.0, PPLiveDetailSortBarHeight);
    if (_selectedSort < 0 && [_sortTags count] > 0) _selectedSort = 0;
    [self updateSortSelection];
    CGFloat top = _sortBar.hidden ? 0.0 : PPLiveDetailSortBarHeight;
    _tableView.frame = CGRectMake(0.0, top, self.view.bounds.size.width, self.view.bounds.size.height - top);
}

- (void)updateSortSelection {
    for (NSUInteger i = 0; i < [_sortButtons count]; i++) {
        UIButton *button = [_sortButtons objectAtIndex:i];
        BOOL isSelected = ((NSInteger)i == _selectedSort);
        button.selected = isSelected;
        button.titleLabel.font = isSelected ? [PPTheme boldFontOfSize:12.0] : [PPTheme fontOfSize:12.0];
        [button setTitleColor:(isSelected ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateNormal];
        [button setTitleColor:(isSelected ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateSelected];
    }
}

- (void)sortTapped:(UIButton *)sender {
    if (sender.tag == _selectedSort) return;
    [self selectSortAtIndex:sender.tag];
}

- (void)selectSortAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_sortTags count]) return;
    if (index == _selectedSort) return;
    _selectedSort = index;
    [self updateSortSelection];
    [_loadingOverlay showWithText:@"正在切换排序..." inView:self.view];
    [self reloadList];
}

- (void)refreshTriggered:(UIRefreshControl *)sender {
    if (_loading) {
        [sender endRefreshing];
        return;
    }
    [self reloadList];
}

- (void)prefetchFromIndex:(NSInteger)start count:(NSInteger)count {
    NSInteger total = (NSInteger)[_rooms count];
    if (start < 0) start = 0;
    NSInteger end = MIN(total, start + count);
    for (NSInteger i = start; i < end; i++) {
        PPLiveRoomItem *room = [_rooms objectAtIndex:i];
        if ([room.cover length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:room.cover width:240 height:135];
    }
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_doubleColumn) return (NSInteger)(([_rooms count] + 1) / 2);
    return (NSInteger)[_rooms count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return _doubleColumn ? PPLiveDetailDoubleRowHeight : PPLiveDetailSingleRowHeight;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_doubleColumn) {
        static NSString *identifier = @"PPLiveAreaGridCell";
        PPLiveRoomGridCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (cell == nil) {
            cell = [[PPLiveRoomGridCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        }
        // Same v1.4.0 fix as the home list: never let a reused cell keep a tap
        // block bound to its previous row's indexPath.
        NSInteger row = indexPath.row;
        __weak PPLiveAreaDetailViewController *weakSelf = self;
        cell.onSelect = ^(NSInteger side) {
            PPLiveAreaDetailViewController *ss = weakSelf;
            if (ss == nil) return;
            [ss openRoomAtIndex:row * 2 + side];
        };
        NSInteger leftIndex = indexPath.row * 2;
        PPLiveRoomItem *left = leftIndex < (NSInteger)[_rooms count] ? [_rooms objectAtIndex:leftIndex] : nil;
        NSInteger rightIndex = leftIndex + 1;
        PPLiveRoomItem *right = rightIndex < (NSInteger)[_rooms count] ? [_rooms objectAtIndex:rightIndex] : nil;
        [cell configureWithLeftRoom:left rightRoom:right];
        return cell;
    }
    static NSString *identifier = @"PPLiveAreaRowCell";
    PPLiveRoomCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPLiveRoomCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    [cell configureWithRoom:[_rooms objectAtIndex:indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_doubleColumn) return;
    [self openRoomAtIndex:indexPath.row];
}

- (void)openRoomAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_rooms count]) return;
    PPLiveRoomItem *room = [_rooms objectAtIndex:index];
    PPLivePlayerViewController *player = [[PPLivePlayerViewController alloc] initWithRoom:room];
    [self.navigationController pushViewController:player animated:YES];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView) return;
    NSArray *visible = [_tableView indexPathsForVisibleRows];
    if ([visible count] > 0) {
        NSInteger firstRow = [(NSIndexPath *)[visible objectAtIndex:0] row];
        NSInteger lastRow = [(NSIndexPath *)[visible lastObject] row];
        NSInteger firstIndex = _doubleColumn ? firstRow * 2 : firstRow;
        [self prefetchFromIndex:firstIndex count:MAX(2, (lastRow - firstRow + 1) * (_doubleColumn ? 2 : 1) + 2)];
    }
    if (_loading || !_hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
        [self loadNextPage];
    }
}

@end
