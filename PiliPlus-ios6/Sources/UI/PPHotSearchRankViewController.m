#import "PPHotSearchRankViewController.h"
#import "PPTheme.h"
#import "PPFeedAPI.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"

@implementation PPHotWordCell {
    UILabel *_rankLabel;
    UILabel *_wordLabel;
    UILabel *_tagLabel;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme pageBackground];
        self.selectionStyle = UITableViewCellSelectionStyleGray;
        _rankLabel = [PPTheme labelWithFrame:CGRectMake(8.0, 0.0, 36.0, 44.0)
                                        font:[PPTheme boldFontOfSize:14.0]
                                       color:[PPTheme weakTextColor]];
        _rankLabel.textAlignment = NSTextAlignmentCenter;
        [self.contentView addSubview:_rankLabel];
        _wordLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 0.0, 320.0 - 48.0 - 66.0, 44.0)
                                        font:[PPTheme fontOfSize:13.5]
                                       color:[PPTheme textColor]];
        _wordLabel.numberOfLines = 1;
        _wordLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_wordLabel];
        _tagLabel = [PPTheme labelWithFrame:CGRectMake(320.0 - 66.0, 0.0, 58.0, 44.0)
                                       font:[PPTheme fontOfSize:10.5]
                                      color:[PPTheme pinkColor]];
        _tagLabel.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_tagLabel];
    }
    return self;
}

- (void)configureWithHotWord:(id)word displayRank:(NSInteger)rank {
    NSString *tag = @"";
    NSString *showName = @"";
    BOOL isTop = NO;
    NSInteger shownRank = rank;
    if ([word isKindOfClass:[PPFeedHotWord class]]) {
        PPFeedHotWord *hot = (PPFeedHotWord *)word;
        showName = hot.showName.length > 0 ? hot.showName : hot.keyword;
        tag = hot.tagText ?: @"";
        isTop = hot.isTop;
        if (hot.rank > 0) shownRank = hot.rank;
    }
    if (isTop) {
        _rankLabel.text = @"置顶";
        _rankLabel.font = [PPTheme boldFontOfSize:11.0];
        _rankLabel.textColor = [PPTheme pinkColor];
    } else {
        _rankLabel.text = [NSString stringWithFormat:@"%ld", (long)shownRank];
        _rankLabel.font = [PPTheme boldFontOfSize:14.0];
        _rankLabel.textColor = shownRank <= 3 ? [PPTheme pinkColor] : [PPTheme weakTextColor];
    }
    _wordLabel.text = showName;
    _tagLabel.text = tag;
    _tagLabel.hidden = ([tag length] == 0);
}

@end

@implementation PPHotSearchRankViewController {
    UITableView *_tableView;
    UIRefreshControl *_refreshControl;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_footerView;
    NSMutableArray *_items;
    BOOL _loading;
    BOOL _loadedOnce;
    NSUInteger _loadToken;
    NSInteger _loadedItemCount;
}

- (NSInteger)loadedItemCount { return (NSInteger)[_items count]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"热搜榜单";
    self.view.backgroundColor = [PPTheme pageBackground];
    CGRect bounds = self.view.bounds;
    _items = [[NSMutableArray alloc] init];
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 44.0;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.alwaysBounceVertical = YES;
    [self.view addSubview:_tableView];
    _refreshControl = [[UIRefreshControl alloc] init];
    _refreshControl.tintColor = [PPTheme pinkColor];
    [_refreshControl addTarget:self action:@selector(refreshTriggered:) forControlEvents:UIControlEventValueChanged];
    [_tableView addSubview:_refreshControl];
    _footerView = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPHotSearchRankViewController *weakSelf = self;
    _footerView.onRetry = ^{ [weakSelf reloadHotRank]; };
    _tableView.tableFooterView = _footerView;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
    [self reloadHotRank];
}

- (void)refreshTriggered:(UIRefreshControl *)sender {
    (void)sender;
    if (_loading) { [_refreshControl endRefreshing]; return; }
    [self reloadHotRank];
}

- (void)reloadHotRank {
    if (_loading) return;
    _loading = YES;
    _loadToken += 1;
    NSUInteger token = _loadToken;
    if ([_items count] == 0) {
        [_loadingOverlay showWithText:@"正在加载热搜榜单..." inView:self.view];
    } else {
        [_footerView setState:PPStateFooterLoading text:@""];
    }
    __weak PPHotSearchRankViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSError *error = nil;
            NSArray *items = [[PPFeedAPI sharedAPI] hotSearchWordsWithLimit:50 includeTop:YES error:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPHotSearchRankViewController *ss = weakSelf;
                if (ss == nil || token != ss->_loadToken) return;
                ss->_loading = NO;
                ss->_loadedOnce = YES;
                [ss->_refreshControl endRefreshing];
                [ss->_loadingOverlay hide];
                BOOL ok = (error == nil && [items count] > 0);
                if (ok) {
                    [ss->_items setArray:items];
                    ss->_loadedItemCount = (NSInteger)[items count];
                }
                [ss->_tableView reloadData];
                if (ok) {
                    [ss->_footerView setState:PPStateFooterNoMore text:[NSString stringWithFormat:@"已显示全部 %lu 条热搜", (unsigned long)[ss->_items count]]];
                } else if ([ss->_items count] > 0) {
                    [ss->_footerView setState:PPStateFooterFailed text:@"刷新失败，点击重试"];
                } else {
                    [ss->_footerView setState:PPStateFooterFailed text:@"热搜榜单加载失败，点击重试"];
                }
            });
        }
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_items count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPHotWordCell";
    PPHotWordCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPHotWordCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    PPFeedHotWord *word = [_items objectAtIndex:indexPath.row];
    [cell configureWithHotWord:word displayRank:indexPath.row + 1];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)[_items count]) return;
    PPFeedHotWord *word = [_items objectAtIndex:indexPath.row];
    NSString *keyword = [word.keyword copy];
    void (^select)(NSString *) = self.onSelectKeyword;
    if (select != nil && [keyword length] > 0) select(keyword);
    [self.navigationController popViewControllerAnimated:YES];
}

@end
