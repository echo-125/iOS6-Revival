#import "PPSpaceCollectionViewController.h"
#import "PPFeedAPI.h"
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"

@interface PPSpaceCollectionViewController () <UITableViewDataSource, UITableViewDelegate> {
    PPSpaceSeasonItem *_collection;
    UITableView *_tableView;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    UILabel *_emptyLabel;
    NSMutableArray *_items;
    NSInteger _page;
    BOOL _loading;
    BOOL _hasMore;
    NSUInteger _loadToken;
}
@end

@implementation PPSpaceCollectionViewController

- (instancetype)initWithCollection:(PPSpaceSeasonItem *)collection {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _collection = collection;
        _items = [[NSMutableArray alloc] init];
        _page = 1;
        _hasMore = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = [_collection.title length] > 0 ? _collection.title : (_collection.isSeason ? @"合集" : @"系列");
    self.view.backgroundColor = [PPTheme pageBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 88.0;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 80.0, bounds.size.width - 32.0, 44.0)
                                     font:[PPTheme fontOfSize:13.0]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPSpaceCollectionViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPSpaceCollectionViewController *ss = footerSelf;
        if (ss == nil) return;
        [ss loadPage:([ss->_items count] > 0 ? ss->_page + 1 : 1) replace:([ss->_items count] == 0)];
    };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
    [self loadPage:1 replace:YES];
}

- (void)loadPage:(NSInteger)page replace:(BOOL)replace {
    if (_loading || _collection == nil) return;
    _loading = YES;
    _loadToken += 1;
    NSUInteger token = _loadToken;
    if (replace) [_loadingOverlay showWithText:@"正在加载合集..." inView:self.view];
    else [_stateFooter setState:PPStateFooterLoading text:@""];
    long long mid = _collection.mid;
    long long itemId = _collection.itemId;
    BOOL isSeason = _collection.isSeason;
    __weak PPSpaceCollectionViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            BOOL hasMore = NO;
            PPFeedPageResult *result = [[PPFeedAPI sharedAPI] spaceCollectionVideosWithMid:mid
                                                                                    itemId:itemId
                                                                                  isSeason:isSeason
                                                                                      page:page
                                                                                   hasMore:&hasMore
                                                                                     error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceCollectionViewController *ss = weakSelf;
                if (ss == nil || token != ss->_loadToken) return;
                ss->_loading = NO;
                [ss->_loadingOverlay hide];
                if (result.apiCode == 0) {
                    if (replace) [ss->_items removeAllObjects];
                    [ss->_items addObjectsFromArray:result.items ?: @[]];
                    ss->_page = page;
                    ss->_hasMore = hasMore;
                    ss->_emptyLabel.hidden = ([ss->_items count] > 0);
                    ss->_emptyLabel.text = @"合集暂无视频";
                    [ss->_stateFooter setState:(ss->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                          text:(ss->_hasMore ? @"点击加载更多" : @"没有更多了")];
                } else {
                    if ([ss->_items count] == 0) {
                        ss->_emptyLabel.text = @"加载失败，请重试";
                        ss->_emptyLabel.hidden = NO;
                    }
                    [ss->_stateFooter setState:PPStateFooterFailed text:@"加载失败，点击重试"];
                }
                [ss->_tableView reloadData];
                NSInteger pcount = MIN((NSInteger)[ss->_items count], 8);
                for (NSInteger i = 0; i < pcount; i++) {
                    PPFeedVideoItem *item = [ss->_items objectAtIndex:i];
                    if ([item.pic length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:item.pic width:240 height:150];
                }
            });
        }
    });
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView || _loading || !_hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
        [self loadPage:_page + 1 replace:NO];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)[_items count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPSpaceCollectionVideoCell";
    PPVideoRowCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    [cell configureWithItem:[_items objectAtIndex:indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)[_items count]) return;
    PPFeedVideoItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] > 0) {
        [self.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid] animated:YES];
    }
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
}

@end
