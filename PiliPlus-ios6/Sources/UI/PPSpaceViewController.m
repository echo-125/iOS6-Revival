#import "PPSpaceViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPFeedAPI.h"
#import "PPDynamicAPI.h"
#import "PPDynamicsViewController.h"
#import "PPImageViewerViewController.h"
#import "PPSpaceCollectionViewController.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPImageView.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"

static const CGFloat PPSpaceHeaderHeight = 108.0;
static const CGFloat PPSpaceTabBarHeight = 34.0;
static const CGFloat PPSpaceSortBarHeight = 32.0;
static const CGFloat PPSpaceSearchBarHeight = 40.0;

@interface PPSpaceViewController () <UISearchBarDelegate>
@end

@implementation PPSpaceViewController {
    long long _mid;
    UIView *_header;
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_signLabel;
    UILabel *_statsLabel;

    UIView *_tabBar;
    UIView *_tabIndicator;
    NSArray *_tabButtons;
    NSInteger _selectedTab; // 0=投稿 1=合集 2=动态

    UIView *_sortBar;
    UILabel *_countLabel;
    UIButton *_searchToggleButton;
    UIButton *_newestButton;
    UIButton *_clickButton;
    UISearchBar *_searchBar;
    BOOL _searchVisible;
    NSString *_searchKeyword;
    NSTimer *_sortDebounce;
    NSString *_order;
    NSInteger _videoTotal;

    UITableView *_tableView;
    PPStateFooterView *_stateFooter;
    PPLoadingOverlayView *_loadingOverlay;

    NSMutableArray *_items;
    PPFeedVideoItem *_topVideo;
    NSDictionary *_card;
    NSInteger _page;
    BOOL _loading;
    BOOL _hasMore;
    NSUInteger _loadToken;

    NSMutableArray *_collections;
    NSInteger _collectionPage;
    BOOL _collectionHasMore;
    BOOL _collectionLoading;
    BOOL _collectionLoaded;

    NSMutableArray *_dynItems;
    NSMutableArray *_dynTextHeights;
    NSMutableArray *_dynRowHeights;
    NSString *_dynOffset;
    BOOL _dynHasMore;
    BOOL _dynLoading;
    BOOL _dynLoaded;
}

- (instancetype)initWithMid:(long long)mid {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _mid = mid;
        _order = @"pubdate";
        _searchKeyword = @"";
        _dynOffset = @"";
    }
    return self;
}

- (long long)mid { return _mid; }
- (NSString *)currentSortOrder { return _order ?: @"pubdate"; }
- (NSInteger)loadedItemCount { return (NSInteger)[_items count]; }
- (NSInteger)videoTotal { return _videoTotal; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"UP主空间";
    self.view.backgroundColor = [PPTheme groupBackground];
    NSString *savedOrder = _order;
    _order = @"pubdate";
    if ([savedOrder isEqualToString:@"click"]) _order = @"click";
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;

    // --- Header (108 pt) ---
    _header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, PPSpaceHeaderHeight)];
    _header.backgroundColor = [PPTheme pageBackground];
    [self.view addSubview:_header];
    _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(12.0, 12.0, 56.0, 56.0)];
    [_header addSubview:_avatar];
    _nameLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 10.0, width - 86.0, 22.0)
                                   font:[PPTheme boldFontOfSize:16.0]
                                  color:[PPTheme textColor]];
    [_header addSubview:_nameLabel];
    _signLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 33.0, width - 86.0, 32.0)
                                   font:[PPTheme fontOfSize:11.5]
                                  color:[PPTheme secondaryTextColor]];
    _signLabel.numberOfLines = 2;
    [_header addSubview:_signLabel];
    _statsLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 69.0, width - 86.0, 16.0)
                                     font:[PPTheme fontOfSize:11.0]
                                    color:[PPTheme weakTextColor]];
    [_header addSubview:_statsLabel];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPSpaceHeaderHeight - 1.0, width, 1.0)];
    line.backgroundColor = [PPTheme separatorColor];
    [_header addSubview:line];
    _nameLabel.text = @"加载中...";
    if (_mid <= 0) _nameLabel.text = @"无效 UID";

    // --- 3-Tab Bar (34 pt): 投稿 / 合集 / 动态 ---
    CGFloat tabY = PPSpaceHeaderHeight;
    _tabBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, tabY, width, PPSpaceTabBarHeight)];
    _tabBar.backgroundColor = [PPTheme pageBackground];
    _tabBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_tabBar];
    NSArray *tabTitles = @[@"投稿", @"合集", @"动态"];
    NSMutableArray *tbtns = [NSMutableArray array];
    CGFloat tw = width / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(tw * i, 0.0, tw, PPSpaceTabBarHeight);
        b.tag = i;
        b.titleLabel.font = [PPTheme fontOfSize:13.0];
        [b setTitle:[tabTitles objectAtIndex:i] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(spaceTabTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_tabBar addSubview:b];
        [tbtns addObject:b];
    }
    _tabButtons = [tbtns copy];
    _tabIndicator = [[UIView alloc] initWithFrame:CGRectMake((tw - 30.0) / 2.0, PPSpaceTabBarHeight - 2.0, 30.0, 2.0)];
    _tabIndicator.backgroundColor = [PPTheme pinkColor];
    [_tabBar addSubview:_tabIndicator];
    UIView *tabLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPSpaceTabBarHeight - 0.5, width, 0.5)];
    tabLine.backgroundColor = [PPTheme separatorColor];
    tabLine.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_tabBar addSubview:tabLine];
    _selectedTab = 0;
    [self updateSpaceTabHighlight];

    // --- Sort bar (32 pt, visible only on 投稿 tab) ---
    CGFloat sortY = tabY + PPSpaceTabBarHeight;
    _sortBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, sortY, width, PPSpaceSortBarHeight)];
    _sortBar.backgroundColor = [PPTheme pageBackground];
    _sortBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_sortBar];
    _countLabel = [PPTheme labelWithFrame:CGRectMake(8.0, 4.0, 96.0, 24.0)
                                     font:[PPTheme fontOfSize:11.5]
                                    color:[PPTheme weakTextColor]];
    _countLabel.text = @"投稿";
    [_sortBar addSubview:_countLabel];
    UIView *sortLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPSpaceSortBarHeight - 0.5, width, 0.5)];
    sortLine.backgroundColor = [PPTheme separatorColor];
    sortLine.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_sortBar addSubview:sortLine];

    // Collapsible inline search bar for 投稿 tab.
    _searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0.0, sortY + PPSpaceSortBarHeight, width, PPSpaceSearchBarHeight)];
    _searchBar.placeholder = @"搜索 Ta 的投稿…";
    _searchBar.delegate = self;
    _searchBar.showsCancelButton = YES;
    _searchBar.tintColor = [PPTheme groupBackground];
    _searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _searchBar.hidden = YES;
    [self.view addSubview:_searchBar];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];

    // Sort & search buttons sit directly on self.view so 44 pt hit targets stay active.
    CGFloat buttonH = 44.0;
    CGFloat buttonY = sortY + (PPSpaceSortBarHeight - buttonH) / 2.0;
    _searchToggleButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _searchToggleButton.frame = CGRectMake(width - 216.0, buttonY, 44.0, buttonH);
    _searchToggleButton.backgroundColor = [UIColor clearColor];
    _searchToggleButton.titleLabel.font = [PPTheme fontOfSize:12.0];
    [_searchToggleButton setTitle:@"搜索" forState:UIControlStateNormal];
    [_searchToggleButton setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
    [_searchToggleButton addTarget:self action:@selector(searchToggleTapped) forControlEvents:UIControlEventTouchUpInside];
    _searchToggleButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [self.view addSubview:_searchToggleButton];

    _newestButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _newestButton.frame = CGRectMake(width - 172.0, buttonY, 82.0, buttonH);
    _newestButton.backgroundColor = [UIColor clearColor];
    _newestButton.titleLabel.font = [PPTheme fontOfSize:12.5];
    [_newestButton setTitle:@"最新发布" forState:UIControlStateNormal];
    [_newestButton addTarget:self action:@selector(sortNewestTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_newestButton setTitleColor:[PPTheme secondaryTextColor] forState:UIControlStateNormal];
    _newestButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [self.view addSubview:_newestButton];

    _clickButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _clickButton.frame = CGRectMake(width - 90.0, buttonY, 82.0, buttonH);
    _clickButton.backgroundColor = [UIColor clearColor];
    _clickButton.titleLabel.font = [PPTheme fontOfSize:12.5];
    [_clickButton setTitle:@"最多播放" forState:UIControlStateNormal];
    [_clickButton addTarget:self action:@selector(sortClickTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_clickButton setTitleColor:[PPTheme secondaryTextColor] forState:UIControlStateNormal];
    _clickButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [self.view addSubview:_clickButton];
    [self updateSortButtons];

    _items = [[NSMutableArray alloc] init];
    _collections = [[NSMutableArray alloc] init];
    _dynItems = [[NSMutableArray alloc] init];
    _dynTextHeights = [[NSMutableArray alloc] init];
    _dynRowHeights = [[NSMutableArray alloc] init];
    _page = 1;
    _collectionPage = 1;
    _hasMore = YES;
    _collectionHasMore = YES;
    _dynHasMore = YES;

    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    __weak PPSpaceViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPSpaceViewController *ss = footerSelf;
        if (ss == nil) return;
        if (ss->_selectedTab == 0) {
            if ([ss->_items count] > 0) [ss loadMore]; else [ss loadCardAndFirstPage];
        } else if (ss->_selectedTab == 1) {
            [ss loadCollectionsPage:([ss->_collections count] > 0 ? ss->_collectionPage + 1 : 1) replace:([ss->_collections count] == 0)];
        } else {
            [ss loadDynamicsReplace:([ss->_dynItems count] == 0)];
        }
    };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
    [self layoutContentForSelectedTab];
}

- (void)layoutContentForSelectedTab {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    BOOL showVideos = (_selectedTab == 0);
    _sortBar.hidden = !showVideos;
    _searchToggleButton.hidden = !showVideos;
    _newestButton.hidden = !showVideos;
    _clickButton.hidden = !showVideos;
    _searchBar.hidden = !(showVideos && _searchVisible);
    CGFloat top = PPSpaceHeaderHeight + PPSpaceTabBarHeight;
    if (showVideos) {
        top += PPSpaceSortBarHeight;
        if (_searchVisible) top += PPSpaceSearchBarHeight;
    }
    _tableView.frame = CGRectMake(0.0, top, width, height - top);
    _tableView.separatorStyle = (_selectedTab == 2) ? UITableViewCellSeparatorStyleNone : UITableViewCellSeparatorStyleSingleLine;
    _tableView.backgroundColor = (_selectedTab == 2) ? [PPTheme groupBackground] : [PPTheme pageBackground];
}

- (void)updateSpaceTabHighlight {
    CGFloat tw = (_tabBar.bounds.size.width > 0.0 ? _tabBar.bounds.size.width : 320.0) / 3.0;
    for (UIButton *btn in _tabButtons) {
        BOOL sel = (btn.tag == _selectedTab);
        [btn setTitleColor:(sel ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
    }
    _tabIndicator.frame = CGRectMake(tw * _selectedTab + (tw - 30.0) / 2.0, PPSpaceTabBarHeight - 2.0, 30.0, 2.0);
}

- (void)spaceTabTapped:(UIButton *)sender {
    if (sender.tag == _selectedTab) return;
    if (_searchVisible) [_searchBar resignFirstResponder];
    _selectedTab = sender.tag;
    [self updateSpaceTabHighlight];
    [self layoutContentForSelectedTab];
    [_tableView reloadData];
    [_tableView setContentOffset:CGPointZero animated:NO];
    if (_selectedTab == 0) {
        [_stateFooter setState:(_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(_hasMore ? @"点击加载更多投稿" : @"没有更多了")];
    } else if (_selectedTab == 1) {
        if (!_collectionLoaded && !_collectionLoading) [self loadCollectionsPage:1 replace:YES];
        else [_stateFooter setState:(_collectionHasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:([_collections count] == 0 ? @"暂无合集或系列" : (_collectionHasMore ? @"点击加载更多" : @"没有更多了"))];
    } else {
        if (!_dynLoaded && !_dynLoading) [self loadDynamicsReplace:YES];
        else [_stateFooter setState:(_dynHasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:([_dynItems count] == 0 ? @"暂无动态" : (_dynHasMore ? @"点击加载更多" : @"没有更多了"))];
    }
}

- (void)searchToggleTapped {
    _searchVisible = !_searchVisible;
    [self layoutContentForSelectedTab];
    if (_searchVisible) {
        [_searchBar becomeFirstResponder];
    } else {
        [_searchBar resignFirstResponder];
        if ([_searchKeyword length] > 0) {
            _searchKeyword = @"";
            _searchBar.text = @"";
            [_items removeAllObjects];
            [_tableView reloadData];
            [self loadCardAndFirstPage];
        }
    }
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    _searchKeyword = [searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    _loadToken += 1;
    _loading = NO;
    _topVideo = nil;
    [_items removeAllObjects];
    [_tableView reloadData];
    [self loadCardAndFirstPage];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    _searchVisible = NO;
    [self layoutContentForSelectedTab];
    if ([_searchKeyword length] > 0) {
        _searchKeyword = @"";
        searchBar.text = @"";
        _loadToken += 1;
        _loading = NO;
        [_items removeAllObjects];
        [_tableView reloadData];
        [self loadCardAndFirstPage];
    }
}

- (void)updateSortButtons {
    BOOL click = [_order isEqualToString:@"click"];
    [_newestButton setTitleColor:(click ? [PPTheme secondaryTextColor] : [PPTheme pinkColor]) forState:UIControlStateNormal];
    [_clickButton setTitleColor:(click ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
    _newestButton.userInteractionEnabled = YES;
    _clickButton.userInteractionEnabled = YES;
}

- (void)sortNewestTapped:(id)sender { (void)sender; [self selectSortOrder:@"pubdate"]; }
- (void)sortClickTapped:(id)sender { (void)sender; [self selectSortOrder:@"click"]; }

- (void)selectSortOrder:(NSString *)order {
    NSString *wanted = [order isEqualToString:@"click"] ? @"click" : @"pubdate";
    if ([wanted isEqualToString:_order]) return;
    _order = [wanted copy];
    [self updateSortButtons];
    if (_sortDebounce != nil) { [_sortDebounce invalidate]; _sortDebounce = nil; }
    _loadToken += 1;
    _loading = NO;
    _hasMore = YES;
    _page = 1;
    _topVideo = nil;
    [_items removeAllObjects];
    [_tableView reloadData];
    [_tableView setContentOffset:CGPointZero animated:NO];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    [_loadingOverlay showWithText:@"正在加载..." inView:self.view];
    __weak PPSpaceViewController *weakSelf = self;
    _sortDebounce = [NSTimer scheduledTimerWithTimeInterval:0.35 target:weakSelf selector:@selector(sortDebounceFired:) userInfo:nil repeats:NO];
}

- (void)sortDebounceFired:(NSTimer *)timer {
    (void)timer;
    _sortDebounce = nil;
    [self loadCardAndFirstPage];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if ([_items count] == 0 && _mid > 0 && !_loading && _selectedTab == 0) [self loadCardAndFirstPage];
}

- (void)applyVideoTotal:(long long)total {
    if (total < 0) total = 0;
    _videoTotal = (NSInteger)total;
    _countLabel.text = [NSString stringWithFormat:@"投稿 %@", [PPTheme countString:(long long)_videoTotal]];
}

- (void)loadCardAndFirstPage {
    if (_loading) return;
    _loading = YES;
    _loadToken += 1;
    NSUInteger token = _loadToken;
    if ([_items count] == 0) [_loadingOverlay showWithText:@"正在加载 UP 主空间..." inView:self.view];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    long long mid = _mid;
    NSString *order = [self.currentSortOrder copy];
    NSString *keyword = [_searchKeyword copy] ?: @"";
    BOOL needCard = (_card == nil);
    BOOL needTop = ([order isEqualToString:@"pubdate"] && [keyword length] == 0);
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSDictionary *card = needCard ? [[PPFeedAPI sharedAPI] cardDictionaryForMid:mid error:NULL] : nil;
            PPFeedVideoItem *topVideo = needTop ? [[PPFeedAPI sharedAPI] topVideoForMid:mid error:NULL] : nil;
            PPFeedPageResult *page = [[PPFeedAPI sharedAPI] spaceVideosWithMid:mid page:1 order:order keyword:keyword error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                [strongSelf->_loadingOverlay hide];
                if (card != nil) [strongSelf applyCard:card];
                if (page.apiCode == 0) {
                    NSMutableArray *merged = [NSMutableArray array];
                    strongSelf->_topVideo = topVideo;
                    if (topVideo != nil && [topVideo.bvid length] > 0) {
                        [merged addObject:topVideo];
                    }
                    for (PPFeedVideoItem *v in (page.items ?: @[])) {
                        if (topVideo != nil && [v.bvid isEqualToString:topVideo.bvid]) continue;
                        [merged addObject:v];
                    }
                    [strongSelf->_items setArray:merged];
                    NSInteger spcount = MIN((NSInteger)[merged count], 8);
                    for (NSInteger pi = 0; pi < spcount; pi++) {
                        PPFeedVideoItem *spitem = [merged objectAtIndex:pi];
                        if ([spitem.pic length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:spitem.pic width:240 height:150];
                    }
                    strongSelf->_page = 1;
                    strongSelf->_hasMore = ([page.items count] >= 30);
                } else {
                    strongSelf->_hasMore = NO;
                    if (strongSelf->_card == nil) {
                        strongSelf->_nameLabel.text = [NSString stringWithFormat:@"加载失败（%ld）", (long)page.apiCode];
                        strongSelf->_signLabel.text = @"请检查网络后返回重试";
                    }
                }
                if (strongSelf->_selectedTab == 0) {
                    if (page.apiCode == 0) {
                        NSString *emptyMsg = ([keyword length] > 0) ? @"未找到匹配投稿" : @"没有更多了";
                        [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                                      text:(strongSelf->_hasMore ? @"点击加载更多投稿" : ([mergedCountString(strongSelf->_items) length] > 0 ? emptyMsg : emptyMsg))];
                    } else {
                        [strongSelf->_stateFooter setState:PPStateFooterFailed text:[NSString stringWithFormat:@"加载失败(%ld)，点击重试", (long)page.apiCode]];
                    }
                    [strongSelf->_tableView reloadData];
                }
            });
        }
    });
}

static NSString *mergedCountString(NSArray *arr) {
    return [arr count] > 0 ? @"ok" : @"";
}

- (void)loadCollectionsPage:(NSInteger)page replace:(BOOL)replace {
    if (_collectionLoading || _mid <= 0) return;
    _collectionLoading = YES;
    if (replace && [_collections count] == 0) [_loadingOverlay showWithText:@"正在加载合集..." inView:self.view];
    else [_stateFooter setState:PPStateFooterLoading text:@""];
    long long mid = _mid;
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            BOOL hasMore = NO;
            NSError *err = nil;
            NSArray *list = [[PPFeedAPI sharedAPI] spaceSeasonsSeriesWithMid:mid page:page hasMore:&hasMore error:&err];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *ss = weakSelf;
                if (ss == nil) return;
                ss->_collectionLoading = NO;
                ss->_collectionLoaded = YES;
                [ss->_loadingOverlay hide];
                if (replace) [ss->_collections setArray:list ?: @[]];
                else [ss->_collections addObjectsFromArray:list ?: @[]];
                ss->_collectionPage = page;
                ss->_collectionHasMore = hasMore;
                if (ss->_selectedTab == 1) {
                    [ss->_stateFooter setState:(err != nil && [ss->_collections count] == 0 ? PPStateFooterFailed : (hasMore ? PPStateFooterIdle : PPStateFooterNoMore))
                                          text:([ss->_collections count] == 0 ? @"暂无合集或系列" : (hasMore ? @"点击加载更多" : @"没有更多了"))];
                    [ss->_tableView reloadData];
                }
            });
        }
    });
}

- (void)loadDynamicsReplace:(BOOL)replace {
    if (_dynLoading || _mid <= 0) return;
    _dynLoading = YES;
    if (replace && [_dynItems count] == 0) [_loadingOverlay showWithText:@"正在加载动态..." inView:self.view];
    else [_stateFooter setState:PPStateFooterLoading text:@""];
    long long mid = _mid;
    NSString *offset = replace ? @"" : (_dynOffset ?: @"");
    CGFloat width = self.view.bounds.size.width > 0.0 ? self.view.bounds.size.width : 320.0;
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPDynamicFeedResult *res = [[PPDynamicAPI sharedAPI] fetchSpaceFeedWithMid:mid offset:offset error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *ss = weakSelf;
                if (ss == nil) return;
                ss->_dynLoading = NO;
                ss->_dynLoaded = YES;
                [ss->_loadingOverlay hide];
                if (res.apiCode == 0) {
                    if (replace) {
                        [ss->_dynItems removeAllObjects];
                        [ss->_dynTextHeights removeAllObjects];
                        [ss->_dynRowHeights removeAllObjects];
                    }
                    for (PPDynamicItem *item in (res.items ?: @[])) {
                        CGFloat th = [PPDynamicViewCell textHeightForItem:item width:width];
                        CGFloat rh = [PPDynamicViewCell heightForItem:item width:width textHeight:th];
                        [ss->_dynItems addObject:item];
                        [ss->_dynTextHeights addObject:@(th)];
                        [ss->_dynRowHeights addObject:@(rh)];
                    }
                    ss->_dynOffset = res.offset ?: @"";
                    ss->_dynHasMore = res.hasMore;
                }
                if (ss->_selectedTab == 2) {
                    if (res.apiCode != 0) {
                        [ss->_stateFooter setState:PPStateFooterFailed text:@"动态加载失败，点击重试"];
                    } else {
                        [ss->_stateFooter setState:(ss->_dynHasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                              text:([ss->_dynItems count] == 0 ? @"暂无动态" : (ss->_dynHasMore ? @"点击加载更多" : @"没有更多了"))];
                    }
                    [ss->_tableView reloadData];
                }
            });
        }
    });
}

- (void)applyCard:(NSDictionary *)card {
    _card = [card copy];
    NSString *name = [card objectForKey:@"name"];
    NSString *face = [card objectForKey:@"face"];
    NSString *sign = [card objectForKey:@"sign"];
    if (![name isKindOfClass:[NSString class]]) name = @"";
    if (![face isKindOfClass:[NSString class]]) face = @"";
    if (![sign isKindOfClass:[NSString class]]) sign = @"";
    _nameLabel.text = [name length] > 0 ? name : [NSString stringWithFormat:@"UID %lld", _mid];
    _signLabel.text = [sign length] > 0 ? sign : @"这个人很懒，什么都没有写";
    [_avatar setAvatarURLString:face diameter:56.0];
    long long fans = 0, likes = 0, videos = 0;
    for (NSString *key in card) {
        id value = [card objectForKey:key];
        long long number = [value respondsToSelector:@selector(longLongValue)] ? [value longLongValue] : 0;
        if ([key isEqualToString:@"fans"] || [key isEqualToString:@"follower"]) fans = number;
        else if ([key isEqualToString:@"like_num"] || [key isEqualToString:@"likes"]) likes = number;
        else if ([key isEqualToString:@"archive_count"] || [key isEqualToString:@"videos"]) videos = number;
    }
    [self applyVideoTotal:videos];
    _statsLabel.text = [NSString stringWithFormat:@"粉丝 %@ · 获赞 %@ · 投稿 %@ · UID %lld",
                        [PPTheme countString:fans], [PPTheme countString:likes], [PPTheme countString:videos], _mid];
}

- (void)loadMore {
    if (_loading || !_hasMore) return;
    _loading = YES;
    [_stateFooter setState:PPStateFooterLoading text:@"正在加载更多..."];
    long long mid = _mid;
    NSInteger page = _page + 1;
    NSString *order = [self.currentSortOrder copy];
    NSString *keyword = [_searchKeyword copy] ?: @"";
    NSUInteger token = _loadToken;
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPFeedPageResult *result = [[PPFeedAPI sharedAPI] spaceVideosWithMid:mid page:page order:order keyword:keyword error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                if (result.apiCode == 0) {
                    for (PPFeedVideoItem *v in (result.items ?: @[])) {
                        if (strongSelf->_topVideo != nil && [v.bvid isEqualToString:strongSelf->_topVideo.bvid]) continue;
                        [strongSelf->_items addObject:v];
                    }
                    strongSelf->_page = page;
                    strongSelf->_hasMore = ([result.items count] >= 30);
                    if (strongSelf->_selectedTab == 0) [strongSelf->_tableView reloadData];
                }
                if (strongSelf->_selectedTab == 0) {
                    if (result.apiCode != 0) {
                        [strongSelf->_stateFooter setState:PPStateFooterFailed text:[NSString stringWithFormat:@"加载失败(%ld)，点击重试", (long)result.apiCode]];
                    } else {
                        [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(strongSelf->_hasMore ? @"点击加载更多投稿" : @"没有更多了")];
                    }
                }
            });
        }
    });
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
        if (_selectedTab == 0) [self loadMore];
        else if (_selectedTab == 1 && _collectionHasMore && !_collectionLoading) [self loadCollectionsPage:_collectionPage + 1 replace:NO];
        else if (_selectedTab == 2 && _dynHasMore && !_dynLoading) [self loadDynamicsReplace:NO];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    if (_selectedTab == 1) return (NSInteger)[_collections count];
    if (_selectedTab == 2) return (NSInteger)[_dynItems count];
    return (NSInteger)[_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    if (_selectedTab == 1) return 72.0;
    if (_selectedTab == 2) {
        if (indexPath.row < (NSInteger)[_dynRowHeights count]) {
            return (CGFloat)[[_dynRowHeights objectAtIndex:indexPath.row] doubleValue];
        }
        return 84.0;
    }
    return 88.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_selectedTab == 1) {
        static NSString *cid = @"PPSpaceCollectionCell";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (cell == nil) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            PPImageView *cover = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 6.0, 96.0, 60.0)];
            cover.tag = 101;
            [cell.contentView addSubview:cover];
            UILabel *title = [PPTheme labelWithFrame:CGRectMake(112.0, 10.0, 180.0, 34.0)
                                                font:[PPTheme fontOfSize:13.0]
                                               color:[PPTheme textColor]];
            title.numberOfLines = 2;
            title.tag = 102;
            [cell.contentView addSubview:title];
            UILabel *meta = [PPTheme labelWithFrame:CGRectMake(112.0, 46.0, 180.0, 16.0)
                                               font:[PPTheme fontOfSize:11.0]
                                              color:[PPTheme weakTextColor]];
            meta.tag = 103;
            [cell.contentView addSubview:meta];
        }
        PPSpaceSeasonItem *item = [_collections objectAtIndex:indexPath.row];
        PPImageView *cover = (PPImageView *)[cell.contentView viewWithTag:101];
        UILabel *title = (UILabel *)[cell.contentView viewWithTag:102];
        UILabel *meta = (UILabel *)[cell.contentView viewWithTag:103];
        [cover setImageURLString:item.cover width:240 height:150];
        title.text = item.title;
        meta.text = [NSString stringWithFormat:@"%@ · %ld 个视频", item.isSeason ? @"合集" : @"系列", (long)item.total];
        return cell;
    }
    if (_selectedTab == 2) {
        static NSString *did = @"PPSpaceDynamicCell";
        PPDynamicViewCell *cell = [tableView dequeueReusableCellWithIdentifier:did];
        if (cell == nil) cell = [[PPDynamicViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:did];
        if (indexPath.row >= (NSInteger)[_dynItems count]) return cell;
        PPDynamicItem *item = [_dynItems objectAtIndex:indexPath.row];
        CGFloat th = (indexPath.row < (NSInteger)[_dynTextHeights count]) ? (CGFloat)[[_dynTextHeights objectAtIndex:indexPath.row] doubleValue] : 0.0;
        [cell configureWithItem:item textHeight:th];
        NSString *bvid = [item.bvid copy];
        long long aid = item.aid;
        long long cid = item.cid;
        __weak PPSpaceViewController *weakSelf = self;
        cell.onOpenVideo = ^(NSString *ignored) {
            (void)ignored;
            PPSpaceViewController *ss = weakSelf;
            if (ss != nil && [bvid length] > 0) {
                [ss.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:bvid aid:aid cid:cid] animated:YES];
            }
        };
        NSArray *images = [item.imageURLs copy] ?: @[];
        cell.onOpenImage = ^(NSInteger index) {
            PPSpaceViewController *ss = weakSelf;
            if (ss != nil && [images count] > 0) {
                [ss.navigationController pushViewController:[[PPImageViewerViewController alloc] initWithImageURLStrings:images startIndex:index] animated:YES];
            }
        };
        return cell;
    }
    static NSString *identifier = @"PPSpaceVideoCell";
    PPVideoRowCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    PPFeedVideoItem *item = [_items objectAtIndex:indexPath.row];
    [cell configureWithItem:item];
    BOOL isPinned = (_topVideo != nil && indexPath.row == 0 && [item.bvid isEqualToString:_topVideo.bvid]);
    UILabel *pinBadge = (UILabel *)[cell.contentView viewWithTag:909];
    if (isPinned) {
        if (pinBadge == nil) {
            pinBadge = [PPTheme labelWithFrame:CGRectMake(8.0, 8.0, 32.0, 15.0)
                                          font:[PPTheme boldFontOfSize:9.5]
                                         color:[UIColor whiteColor]];
            pinBadge.backgroundColor = [PPTheme pinkColor];
            pinBadge.textAlignment = NSTextAlignmentCenter;
            pinBadge.text = @"置顶";
            pinBadge.tag = 909;
            [cell.contentView addSubview:pinBadge];
        }
        pinBadge.hidden = NO;
    } else if (pinBadge != nil) {
        pinBadge.hidden = YES;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_selectedTab == 1) {
        if (indexPath.row >= (NSInteger)[_collections count]) return;
        PPSpaceSeasonItem *item = [_collections objectAtIndex:indexPath.row];
        [self.navigationController pushViewController:[[PPSpaceCollectionViewController alloc] initWithCollection:item] animated:YES];
        return;
    }
    if (_selectedTab == 2) return;
    if (indexPath.row >= (NSInteger)[_items count]) return;
    PPFeedVideoItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] == 0) return;
    PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
}

- (void)dealloc {
    if (_sortDebounce != nil) {
        [_sortDebounce invalidate];
        _sortDebounce = nil;
    }
}

@end
