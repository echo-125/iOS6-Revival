#import "PPDynamicsViewController.h"
#import "PPAPIConstants.h"
#import "PPDynamicAPI.h"

@interface PPDynamicsViewController () <UITableViewDataSource, UITableViewDelegate> {
    UILabel *_statusLabel;
    UITableView *_tableView;
    UIButton *_loadMoreButton;
    NSMutableArray *_items;
    NSString *_nextOffset;
    BOOL _hasMore;
    BOOL _loading;
    BOOL _hasLoadedOnce;
}
- (void)refreshTapped;
- (void)loadMoreTapped;
- (void)loadFeedWithOffset:(NSString *)offset replace:(BOOL)replace;
@end

@implementation PPDynamicsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"动态";
    self.view.backgroundColor = [UIColor colorWithRed:0.96 green:0.97 blue:0.98 alpha:1.0];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新" style:UIBarButtonItemStyleBordered target:self action:@selector(refreshTapped)];
    CGRect bounds = self.view.bounds;
    _statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(8.0, 6.0, bounds.size.width - 16.0, 20.0)];
    _statusLabel.font = [UIFont systemFontOfSize:11.0];
    _statusLabel.textColor = [UIColor darkGrayColor];
    _statusLabel.text = @"尚未加载";
    _statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_statusLabel];
    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 28.0, bounds.size.width, bounds.size.height - 28.0) style:UITableViewStylePlain];
    _tableView.rowHeight = 82.0;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _items = [[NSMutableArray alloc] init];
    _loadMoreButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    _loadMoreButton.frame = CGRectMake(0.0, 0.0, bounds.size.width, 42.0);
    [_loadMoreButton setTitle:@"加载更多" forState:UIControlStateNormal];
    [_loadMoreButton addTarget:self action:@selector(loadMoreTapped) forControlEvents:UIControlEventTouchUpInside];
    _tableView.tableFooterView = _loadMoreButton;
    _loadMoreButton.hidden = YES;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_hasLoadedOnce) {
        _hasLoadedOnce = YES;
        [self refreshTapped];
    }
}

- (void)refreshTapped {
    [self loadFeedWithOffset:@"" replace:YES];
}

- (void)loadMoreTapped {
    if (!_hasMore || _loading) return;
    [self loadFeedWithOffset:_nextOffset replace:NO];
}

- (void)loadFeedWithOffset:(NSString *)offset replace:(BOOL)replace {
    if (_loading) return;
    _loading = YES;
    _statusLabel.text = @"加载动态中...";
    __weak PPDynamicsViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPDynamicFeedResult *result = [[PPDynamicAPI sharedAPI] fetchFeedWithOffset:offset error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPDynamicsViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_loading = NO;
                if (result.apiCode == 0) {
                    if (replace) [strongSelf->_items removeAllObjects];
                    [strongSelf->_items addObjectsFromArray:result.items];
                    strongSelf->_nextOffset = [result.offset copy];
                    strongSelf->_hasMore = result.hasMore;
                    strongSelf->_statusLabel.text = [NSString stringWithFormat:@"code=0 · 本项目 %ld 条 · 更多=%d", (long)[strongSelf->_items count], result.hasMore ? 1 : 0];
                } else {
                    strongSelf->_hasMore = NO;
                    strongSelf->_statusLabel.text = [NSString stringWithFormat:@"code=%ld · %@ · %@", (long)result.apiCode, result.message, result.apiCode == -101 ? @"需要登录 Cookie" : @"可点击刷新重试"];
                }
                strongSelf->_loadMoreButton.hidden = !strongSelf->_hasMore;
                [strongSelf->_tableView reloadData];
            });
        }
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_items count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPDynamicCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    PPDynamicItem *item = [_items objectAtIndex:indexPath.row];
    cell.textLabel.text = item.authorName;
    cell.textLabel.font = [UIFont boldSystemFontOfSize:13.0];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@\n赞%lld · 评%lld · 转%lld%@",
        item.text, item.likeCount, item.commentCount, item.forwardCount,
        [item.bvid length] > 0 ? [@" · 点击打开视频" stringByAppendingString:item.bvid] : @""];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:10.0];
    cell.detailTextLabel.numberOfLines = 3;
    cell.detailTextLabel.textColor = [UIColor grayColor];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PPDynamicItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] > 0) {
        [[NSNotificationCenter defaultCenter] postNotificationName:PPSelectVideoNotification
                                                            object:nil
                                                          userInfo:@{PPSelectVideoBVIDKey: item.bvid}];
    }
}
@end
