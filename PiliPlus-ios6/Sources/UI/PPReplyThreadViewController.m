#import "PPReplyThreadViewController.h"
#import "PPReplyAPI.h"
#import "PPVideoCell.h"
#import "PPTheme.h"
#import "PPStateFooterView.h"

@implementation PPReplyThreadViewController {
    long long _aid;
    long long _rootRpid;
    UITableView *_tableView;
    NSMutableArray *_items;
    NSMutableArray *_heights;
    PPStateFooterView *_footerView;
    NSInteger _page;
    BOOL _loading;
    BOOL _hasMore;
}

- (instancetype)initWithAid:(long long)aid rootRpid:(long long)rootRpid {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _aid = aid;
        _rootRpid = rootRpid;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"楼中楼回复";
    self.view.backgroundColor = [PPTheme pageBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _items = [[NSMutableArray alloc] init];
    _heights = [[NSMutableArray alloc] init];
    _page = 0;
    _hasMore = YES;
    _footerView = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPReplyThreadViewController *footerSelf = self;
    _footerView.onRetry = ^{ [footerSelf loadMore]; };
    _tableView.tableFooterView = _footerView;
    [_footerView setState:PPStateFooterIdle text:@"点击加载更多回复"];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (_page == 0 && !_loading) [self loadMore];
}

- (void)loadMore {
    if (_loading || !_hasMore) return;
    _loading = YES;
    NSInteger page = _page + 1;
    long long aid = _aid;
    long long rootRpid = _rootRpid;
    __weak PPReplyThreadViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPReplyResult *result = [[PPReplyAPI sharedAPI] repliesWithAid:aid root:rootRpid page:page size:20 error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPReplyThreadViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_loading = NO;
                if (result.apiCode == 0) {
                    strongSelf->_page = page;
                    for (PPReplyItem *item in result.items) {
                        [strongSelf->_items addObject:item];
                        [strongSelf->_heights addObject:@([[PPCommentCell class] heightForReply:item width:264.0])];
                    }
                    strongSelf->_hasMore = ([result.items count] >= 20);
                } else {
                    strongSelf->_hasMore = NO;
                }
                [strongSelf->_tableView reloadData];
                if (result.apiCode != 0 || [strongSelf->_items count] == 0) {
                    [strongSelf->_footerView setState:PPStateFooterFailed text:@"暂无回复或加载失败，点击重试"];
                } else if (strongSelf->_hasMore) {
                    [strongSelf->_footerView setState:PPStateFooterIdle text:@"点击加载更多回复"];
                } else {
                    [strongSelf->_footerView setState:PPStateFooterNoMore text:@"没有更多回复了"];
                }
            });
        }
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row < (NSInteger)[_heights count]) return [[_heights objectAtIndex:indexPath.row] doubleValue];
    return 70.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPReplyThreadCell";
    PPCommentCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPCommentCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    [cell configureWithReply:[_items objectAtIndex:indexPath.row]];
    return cell;
}

@end
