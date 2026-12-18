#import "PPUserVideoListViewController.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPPersonalAPI.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPCookieStore.h"
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"

@implementation PPUserVideoListViewController {
    PPUserVideoListKind _kind;
    long long _folderID;
    NSString *_folderTitle;
    UITableView *_tableView;
    UIRefreshControl *_refreshControl;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_items;
    NSInteger _page;
    BOOL _hasMore;
    BOOL _loading;
    BOOL _didAppear;
    BOOL _pendingReload;
    NSUInteger _loadToken;
}

- (instancetype)initWithKind:(PPUserVideoListKind)kind folderID:(long long)folderID folderTitle:(NSString *)folderTitle {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _kind = kind;
        _folderID = folderID;
        _folderTitle = [folderTitle copy];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    if (_kind == PPUserVideoListKindHistory) self.title = @"观看历史";
    else if (_kind == PPUserVideoListKindToView) self.title = @"稍后再看";
    else self.title = _folderTitle.length > 0 ? _folderTitle : @"收藏夹";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 88.0;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // v1.2.1 (bug 4): an empty/short list must still be pullable so
    // UIRefreshControl works on the "暂无内容" and failure states too.
    _tableView.alwaysBounceVertical = YES;
    [self.view addSubview:_tableView];
    _refreshControl = [[UIRefreshControl alloc] init];
    _refreshControl.tintColor = [PPTheme pinkColor];
    [_refreshControl addTarget:self action:@selector(refreshTriggered:) forControlEvents:UIControlEventValueChanged];
    [_tableView addSubview:_refreshControl];
    _items = [[NSMutableArray alloc] init];
    _page = 1;
    _hasMore = YES;
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 70.0, bounds.size.width - 32.0, 44.0)
                                     font:[PPTheme fontOfSize:13.0]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.text = @"正在加载...";
    [self.view addSubview:_emptyLabel];
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPUserVideoListViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPUserVideoListViewController *ss = footerSelf;
        if (ss == nil) return;
        if ([ss->_items count] > 0) [ss loadNextPageIfNeeded]; else [ss reloadList];
    };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_didAppear) {
        _didAppear = YES;
        [self reloadList];
    }
}

- (void)refreshTriggered:(UIRefreshControl *)sender {
    (void)sender;
    if (_loading) {
        // v1.2.1: never leave the refresh spinner hanging if a load is in flight;
        // queue one real reload to run as soon as the current request finishes.
        [_refreshControl endRefreshing];
        _pendingReload = YES;
        return;
    }
    [self reloadList];
}

- (void)reloadList {
    if (_loading) return;
    _loading = YES;
    _loadToken += 1;
    NSUInteger token = _loadToken;
    _page = 1;
    _hasMore = NO;
    BOOL loggedIn = [[PPCookieStore sharedStore] isLoggedIn];
    if (!loggedIn) {
        _loading = NO;
        [_items removeAllObjects];
        _emptyLabel.text = @"请先登录账号后查看";
        _emptyLabel.hidden = NO;
        _refreshControl.hidden = YES;
        [_refreshControl endRefreshing];
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        [_tableView reloadData];
        return;
    }
    _refreshControl.hidden = NO;
    if ([_items count] == 0 && ![_refreshControl isRefreshing]) { _emptyLabel.hidden = YES; [_loadingOverlay showWithText:@"正在加载..." inView:self.view]; } else { [_loadingOverlay hide]; }
    __weak PPUserVideoListViewController *weakSelf = self;
    PPUserVideoListKind kind = _kind;
    long long folderID = _folderID;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *items = @[];
            BOOL hasMore = NO;
            NSError *error = nil;
            if (kind == PPUserVideoListKindHistory) {
                items = [[PPPersonalAPI sharedAPI] historyItemsWithError:&error];
            } else if (kind == PPUserVideoListKindToView) {
                items = [[PPPersonalAPI sharedAPI] toViewItemsWithPage:1 hasMore:&hasMore error:&error];
            } else {
                items = [[PPPersonalAPI sharedAPI] favResourcesInFolder:folderID page:1 hasMore:&hasMore error:&error];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPUserVideoListViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                [strongSelf->_refreshControl endRefreshing];
                [strongSelf->_loadingOverlay hide];
                [strongSelf->_items setArray:items ?: @[]];
                NSInteger upcount = MIN((NSInteger)[items count], 8);
                for (NSInteger pi = 0; pi < upcount; pi++) {
                    PPUserVideoItem *upitem = [items objectAtIndex:pi];
                    if ([upitem.cover length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:upitem.cover width:240 height:150];
                }
                strongSelf->_hasMore = (kind != PPUserVideoListKindHistory && hasMore);
                strongSelf->_page = 1;
                strongSelf->_emptyLabel.hidden = ([strongSelf->_items count] > 0);
                if ([strongSelf->_items count] == 0) {
                    if (error != nil) {
                        strongSelf->_emptyLabel.text = @"加载失败，请检查网络后下拉重试";
                    } else if (kind == PPUserVideoListKindToView) {
                        strongSelf->_emptyLabel.text = @"稍后再看里还没有视频\n可在视频详情或其他端添加到稍后再看";
                    } else if (kind == PPUserVideoListKindHistory) {
                        strongSelf->_emptyLabel.text = @"暂无观看历史";
                    } else {
                        strongSelf->_emptyLabel.text = @"暂无内容";
                    }
                    [strongSelf->_stateFooter setState:(error != nil ? PPStateFooterFailed : PPStateFooterNoMore) text:(error != nil ? @"加载失败，点击重试" : (kind == PPUserVideoListKindHistory ? @"暂无观看历史" : (kind == PPUserVideoListKindToView ? @"暂无稍后再看视频" : @"暂无内容")))];
                } else {
                    [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(strongSelf->_hasMore ? @"点击加载更多" : @"没有更多了")];
                }
                [strongSelf->_tableView reloadData];
                if (strongSelf->_pendingReload) {
                    strongSelf->_pendingReload = NO;
                    [strongSelf reloadList];
                }
            });
        }
    });
}

- (void)loadNextPageIfNeeded {
    if (_loading || !_hasMore || _kind == PPUserVideoListKindHistory) return;
    _loading = YES;
    [_stateFooter setState:PPStateFooterLoading text:@"正在加载更多..."];
    NSInteger nextPage = _page + 1;
    long long folderID = _folderID;
    PPUserVideoListKind kind = _kind;
    NSUInteger token = _loadToken;
    __weak PPUserVideoListViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            BOOL hasMore = NO;
            NSArray *items = @[];
            NSError *pageError = nil;
            if (kind == PPUserVideoListKindToView) {
                items = [[PPPersonalAPI sharedAPI] toViewItemsWithPage:nextPage hasMore:&hasMore error:&pageError];
            } else {
                items = [[PPPersonalAPI sharedAPI] favResourcesInFolder:folderID page:nextPage hasMore:&hasMore error:&pageError];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPUserVideoListViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                if (pageError != nil && [items count] == 0) {
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"加载失败，点击重试"];
                    return;
                }
                if ([items count] > 0) {
                    [strongSelf->_items addObjectsFromArray:items];
                    strongSelf->_page = nextPage;
                }
                strongSelf->_hasMore = hasMore;
                [strongSelf->_stateFooter setState:(hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(hasMore ? @"点击加载更多" : @"没有更多了")];
                [strongSelf->_tableView reloadData];
            });
        }
    });
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
        [self loadNextPageIfNeeded];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_items count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPUserVideoCell";
    PPVideoRowCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    PPUserVideoItem *item = [_items objectAtIndex:indexPath.row];
    [cell configureWithUserVideo:item];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PPUserVideoItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] == 0) return;
    PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid];
    if (item.progress >= 3.0 && (item.duration <= 0.0 || item.progress < item.duration - 3.0)) {
        detail.cloudProgress = item.progress;
    }
    [self.navigationController pushViewController:detail animated:YES];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
}

@end
