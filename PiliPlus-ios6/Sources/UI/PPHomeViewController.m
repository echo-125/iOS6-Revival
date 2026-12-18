#import "PPHomeViewController.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPFeedAPI.h"
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPPreferences.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPCookieStore.h"

static NSString *PPHomeChannelTitle(NSInteger channel) {
    switch (channel) {
        case 0: return @"推荐";
        case 1: return @"热门";
        case 2: return @"排行";
        case 3: return @"每周必看";
        case 4: return @"直播";
        default: return @"";
    }
}

@interface PPHomeViewController () {
    UIView *_channelBar;
    UIView *_indicator;
    NSArray *_channelButtons;
    UITableView *_tableView;
    UIRefreshControl *_refreshControl;
    UILabel *_placeholderLabel;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_items;
    NSInteger _channel;
    BOOL _doubleColumn;
    BOOL _loading;
    BOOL _hasMore;
    NSInteger _page;
    NSInteger _freshIdx;
    NSInteger _brush;
    NSUInteger _loadToken;
    BOOL _accountDirty;
    NSString *_accountKey;
}
@end

@implementation PPHomeViewController

- (NSInteger)currentChannel { return _channel; }
- (BOOL)isDoubleColumn { return _doubleColumn; }
- (BOOL)isDoubleColumnForChannel:(NSInteger)channel {
    if (channel < 0 || channel > 3) return NO;
    return [[PPPreferences sharedPreferences] isDoubleColumnForChannel:(PPLayoutChannel)channel];
}
- (NSInteger)visibleItemCount { return (NSInteger)[_items count]; }
- (NSInteger)visibleRowCount { return _doubleColumn ? (NSInteger)(([_items count] + 1) / 2) : (NSInteger)[_items count]; }
- (BOOL)isShowingLivePlaceholder { return !_placeholderLabel.hidden; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"首页";
    self.view.backgroundColor = [PPTheme pageBackground];
    // v1.2.0: edge-to-edge tab root (nav bar hidden). 38 pt channel bar sits at y=0.
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;
    _channelBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 38.0)];
    _channelBar.backgroundColor = [PPTheme pageBackground];
    [self.view addSubview:_channelBar];
    NSMutableArray *buttons = [NSMutableArray array];
    CGFloat buttonWidth = width / 5.0;
    for (NSInteger i = 0; i < 5; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(buttonWidth * i, 0.0, buttonWidth, 38.0);
        button.tag = i;
        button.titleLabel.font = [PPTheme fontOfSize:12.5];
        [button setTitle:PPHomeChannelTitle(i) forState:UIControlStateNormal];
        [button addTarget:self action:@selector(channelTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_channelBar addSubview:button];
        [buttons addObject:button];
    }
    _channelButtons = [buttons copy];
    _indicator = [[UIView alloc] initWithFrame:CGRectMake(0.0, 36.0, 26.0, 2.0)];
    _indicator.backgroundColor = [PPTheme pinkColor];
    [_channelBar addSubview:_indicator];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0.0, 37.0, width, 1.0)];
    line.backgroundColor = [PPTheme separatorColor];
    [_channelBar addSubview:line];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 38.0, width, bounds.size.height - 38.0) style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _refreshControl = [[UIRefreshControl alloc] init];
    [_refreshControl addTarget:self action:@selector(refreshTriggered:) forControlEvents:UIControlEventValueChanged];
    _refreshControl.tintColor = [PPTheme pinkColor];
    [_tableView addSubview:_refreshControl];
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 80.0, width - 32.0, 40.0)
                                     font:[PPTheme fontOfSize:13.0]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    __weak PPHomeViewController *footerSelf = self;
    _stateFooter.onRetry = ^{ [footerSelf loadMoreForCurrentChannel:NO]; };
    _tableView.tableFooterView = _stateFooter;
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
    _placeholderLabel = [PPTheme labelWithFrame:CGRectMake(24.0, 120.0, width - 48.0, 70.0)
                                           font:[PPTheme fontOfSize:14.0]
                                          color:[PPTheme weakTextColor]];
    _placeholderLabel.text = @"直播模块预留，当前版本专注点播流畅播放";
    _placeholderLabel.textAlignment = NSTextAlignmentCenter;
    _placeholderLabel.numberOfLines = 0;
    _placeholderLabel.hidden = YES;
    [self.view addSubview:_placeholderLabel];
    _items = [[NSMutableArray alloc] init];
    _channel = 0;
    _doubleColumn = [self isDoubleColumnForChannel:_channel];
    [self updateChannelHighlight];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_accountChanged:) name:PPAccountChangedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_layoutChanged:) name:@"PPLayoutPreferenceChangedNotification" object:nil];
    _accountKey = [[PPCookieStore sharedStore] activeAccountKey];
}

// v1.2.0: each home sub-page reads its own persisted layout switch. Called on
// channel switch and whenever the view re-appears (e.g. back from Settings).
- (void)syncLayoutFromPreferences {
    BOOL wantedDouble = [self isDoubleColumnForChannel:_channel];
    if (wantedDouble != _doubleColumn) {
        _doubleColumn = wantedDouble;
        [_tableView reloadData];
    }
}

- (void)pp_layoutChanged:(NSNotification *)note {
    (void)note;
    [self syncLayoutFromPreferences];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *key = [[PPCookieStore sharedStore] activeAccountKey];
    if (![key isEqualToString:_accountKey]) { _accountKey = key; _accountDirty = YES; }
    [self syncLayoutFromPreferences];
    if (_accountDirty) {
        _accountDirty = NO;
        [_items removeAllObjects];
        if (_channel != 4) [self reloadForLayoutChange];
        return;
    }
    if ([_items count] == 0 && !_loading && _channel != 4) {
        [self reloadForLayoutChange];
    }
}

- (void)openSettings {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center postNotificationName:@"PPOpenSettingsNotification" object:nil];
}

- (void)channelTapped:(UIButton *)sender {
    [self selectChannel:sender.tag];
}

- (void)selectChannel:(NSInteger)channel {
    if (channel < 0 || channel > 4) return;
    _channel = channel;
    // v1.2.0: apply the newly selected channel's own layout before loading.
    _doubleColumn = [self isDoubleColumnForChannel:_channel];
    [self updateChannelHighlight];
    BOOL live = (channel == 4);
    _placeholderLabel.hidden = !live;
    _tableView.hidden = live;
    if (live) {
        _emptyLabel.hidden = YES;
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        _loadToken += 1;
        _loading = NO;
        _hasMore = NO;
        [_items removeAllObjects];
        [_tableView reloadData];
        return;
    }
    [_tableView reloadData];
    [self reloadForLayoutChange];
}

- (void)updateChannelHighlight {
    CGFloat buttonWidth = _channelBar.bounds.size.width / 5.0;
    for (UIButton *button in _channelButtons) {
        BOOL selected = (button.tag == _channel);
        [button setTitleColor:(selected ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
    }
    _indicator.frame = CGRectMake(buttonWidth * _channel + (buttonWidth - 26.0) / 2.0, 36.0, 26.0, 2.0);
    self.navigationItem.title = [@"首页 · " stringByAppendingString:PPHomeChannelTitle(_channel)];
}

- (void)reloadForLayoutChange {
    if (_channel == 4) return;
    _loadToken += 1;
    _loading = NO;
    _items = [[NSMutableArray alloc] init];
    _page = 1;
    _freshIdx = 1;
    _brush = 0;
    _hasMore = YES;
    _emptyLabel.hidden = YES;
    if (!_refreshControl.isRefreshing) [_loadingOverlay showWithText:@"正在加载..." inView:self.view];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    [_tableView reloadData];
    [self loadMoreForCurrentChannel:YES];
}

- (void)refreshTriggered:(UIRefreshControl *)sender {
    if (_loading) {
        [sender endRefreshing];
        return;
    }
    _page = 1;
    _freshIdx = 1;
    _brush = 0;
    _hasMore = YES;
    _loadToken += 1;
    _emptyLabel.hidden = YES;
    [_loadingOverlay hide];
    [self loadMoreForCurrentChannel:YES];
}

- (void)loadMoreForCurrentChannel:(BOOL)replace {
    if (_loading || !_hasMore || _channel == 4) return;
    _loading = YES;
    NSInteger channel = _channel;
    NSInteger page = _page;
    NSInteger freshIdx = _freshIdx;
    NSInteger brush = _brush;
    NSUInteger token = _loadToken;
    __weak PPHomeViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPFeedPageResult *result = nil;
            if (channel == 0) {
                result = [[PPFeedAPI sharedAPI] recommendPageWithFreshIdx:freshIdx brush:brush error:NULL];
            } else if (channel == 1) {
                result = [[PPFeedAPI sharedAPI] hotPageWithIndex:page error:NULL];
            } else if (channel == 2) {
                result = [[PPFeedAPI sharedAPI] rankingWithError:NULL];
            } else if (channel == 3) {
                result = [[PPFeedAPI sharedAPI] weeklyWithError:NULL];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPHomeViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken || channel != strongSelf->_channel) return;
                strongSelf->_loading = NO;
                [strongSelf->_refreshControl endRefreshing];
                [strongSelf->_loadingOverlay hide];
                if (result == nil || result.apiCode != 0) {
                    strongSelf->_hasMore = NO;
                    if ([strongSelf->_items count] == 0) {
                        strongSelf->_emptyLabel.text = result != nil && [result.message length] > 0
                            ? [NSString stringWithFormat:@"加载失败（%ld）\n%@", (long)result.apiCode, result.message]
                            : @"加载失败，请下拉刷新重试";
                        strongSelf->_emptyLabel.hidden = NO;
                    }
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"加载失败，点击重试"];
                    return;
                }
                NSArray *items = result.items ?: @[];
                if (replace) [strongSelf->_items setArray:items];
                else [strongSelf->_items addObjectsFromArray:items];
                NSInteger count = (NSInteger)[items count];
                if (channel == 0) {
                    strongSelf->_freshIdx = freshIdx + 1;
                    strongSelf->_brush = brush + count;
                    strongSelf->_hasMore = (count > 0);
                } else if (channel == 1) {
                    strongSelf->_page = page + 1;
                    strongSelf->_hasMore = (count >= 20);
                } else {
                    strongSelf->_hasMore = NO;
                }
                strongSelf->_emptyLabel.hidden = ([strongSelf->_items count] > 0);
                if ([strongSelf->_items count] == 0) {
                    strongSelf->_emptyLabel.text = @"这个频道暂时没有内容";
                    strongSelf->_emptyLabel.hidden = NO;
                }
                strongSelf->_placeholderLabel.hidden = YES;
                [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                              text:(strongSelf->_hasMore ? @"点击加载更多" : @"没有更多了")];
                [strongSelf->_tableView reloadData];
                [strongSelf prefetchItemsFromIndex:0 count:8];
            });
        }
    });
}

- (void)prefetchItemsFromIndex:(NSInteger)start count:(NSInteger)count {
    NSInteger total = (NSInteger)[_items count];
    if (start < 0) start = 0;
    NSInteger end = MIN(total, start + count);
    NSInteger width = _doubleColumn ? 300 : 240;
    NSInteger height = _doubleColumn ? 188 : 150;
    for (NSInteger i = start; i < end; i++) {
        PPFeedVideoItem *item = [_items objectAtIndex:i];
        if ([item.pic length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:item.pic width:width height:height];
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView) return;
    NSArray *visible = [_tableView indexPathsForVisibleRows];
    if ([visible count] > 0) {
        NSInteger firstRow = [(NSIndexPath *)[visible objectAtIndex:0] row];
        NSInteger lastRow = [(NSIndexPath *)[visible lastObject] row];
        NSInteger startItem = _doubleColumn ? firstRow * 2 : firstRow;
        NSInteger endItem = _doubleColumn ? (lastRow + 3) * 2 + 1 : lastRow + 5;
        [self prefetchItemsFromIndex:startItem count:MAX(1, endItem - startItem)];
    }
    if (_loading || !_hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
        [self loadMoreForCurrentChannel:NO];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_doubleColumn) return (NSInteger)(([_items count] + 1) / 2);
    return (NSInteger)[_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return _doubleColumn ? 156.0 : 88.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_doubleColumn) {
        static NSString *identifier = @"PPHomeGridCell";
        PPVideoGridCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (cell == nil) cell = [[PPVideoGridCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        NSInteger leftIndex = indexPath.row * 2;
        PPFeedVideoItem *left = leftIndex < (NSInteger)[_items count] ? [_items objectAtIndex:leftIndex] : nil;
        PPFeedVideoItem *right = leftIndex + 1 < (NSInteger)[_items count] ? [_items objectAtIndex:leftIndex + 1] : nil;
        [cell configureWithLeftItem:left rightItem:right];
        __weak PPHomeViewController *weakSelf = self;
        cell.onSelectItem = ^(PPFeedVideoItem *item) {
            PPHomeViewController *strongSelf = weakSelf;
            if (strongSelf != nil && [item.bvid length] > 0) [strongSelf openVideoItem:item];
        };
        return cell;
    }
    static NSString *identifier = @"PPHomeRowCell";
    PPVideoRowCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    [cell configureWithItem:[_items objectAtIndex:indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_doubleColumn) return;
    PPFeedVideoItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] > 0) [self openVideoItem:item];
}

- (void)openVideoItem:(PPFeedVideoItem *)item {
    PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid];
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
}


- (void)pp_accountChanged:(NSNotification *)note {
    (void)note;
    _accountDirty = YES;
    _accountKey = [[PPCookieStore sharedStore] activeAccountKey];
    [_items removeAllObjects];
    [_tableView reloadData];
    if (self.view.window != nil && _channel != 4) {
        _accountDirty = NO;
        [self reloadForLayoutChange];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
