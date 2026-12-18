#import "PPSpaceViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPFeedAPI.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPImageView.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"

// v1.2.1: compact single-line sort header between the UP card and the archive
// list. Visual bar height 32 pt (matches the compact comment header); the two
// sort buttons are real 44 pt tall controls laid over the bar's centre line so
// their touch target is >= 44x44 pt.
static const CGFloat PPSpaceHeaderHeight = 108.0;
static const CGFloat PPSpaceSortBarHeight = 32.0;

@implementation PPSpaceViewController {
    long long _mid;
    UIView *_header;
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_signLabel;
    UILabel *_statsLabel;
    UIView *_sortBar;
    UILabel *_countLabel;
    UIButton *_newestButton;
    UIButton *_clickButton;
    NSTimer *_sortDebounce;
    NSString *_order;
    NSInteger _videoTotal;
    UITableView *_tableView;
    PPStateFooterView *_stateFooter;
    PPLoadingOverlayView *_loadingOverlay;
    NSMutableArray *_items;
    NSDictionary *_card;
    NSInteger _page;
    BOOL _loading;
    BOOL _hasMore;
    NSUInteger _loadToken;
}

- (instancetype)initWithMid:(long long)mid {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _mid = mid;
        _order = @"pubdate";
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
    _header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, PPSpaceHeaderHeight)];
    _header.backgroundColor = [PPTheme pageBackground];
    [self.view addSubview:_header];
    _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(12.0, 12.0, 56.0, 56.0)];
    // v1.2.0 (P2-4): circular avatar is a pre-clipped bitmap; no layer cornerRadius/masksToBounds.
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
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0.0, 107.0, width, 1.0)];
    line.backgroundColor = [PPTheme separatorColor];
    [_header addSubview:line];
    _nameLabel.text = @"加载中...";
    if (_mid <= 0) _nameLabel.text = @"无效 UID";

    // --- v1.2.1 sort header (visual bar 32 pt) ---
    CGFloat sortY = PPSpaceHeaderHeight;
    _sortBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, sortY, width, PPSpaceSortBarHeight)];
    _sortBar.backgroundColor = [PPTheme pageBackground];
    _sortBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_sortBar];
    _countLabel = [PPTheme labelWithFrame:CGRectMake(8.0, 4.0, 150.0, 24.0)
                                     font:[PPTheme fontOfSize:11.5]
                                    color:[PPTheme weakTextColor]];
    _countLabel.text = @"投稿";
    [_sortBar addSubview:_countLabel];
    UIView *sortLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPSpaceSortBarHeight - 0.5, width, 0.5)];
    sortLine.backgroundColor = [PPTheme separatorColor];
    sortLine.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_sortBar addSubview:sortLine];

    CGFloat tableY = sortY + PPSpaceSortBarHeight;
    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, tableY, width, bounds.size.height - tableY)
                                              style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 88.0;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _items = [[NSMutableArray alloc] init];
    _page = 1;
    _hasMore = YES;

    // The two sort buttons live directly on self.view (siblings above the
    // table) so their 44 pt tall frames may extend 6 pt above/below the 32 pt
    // visual bar and still receive touches.
    CGFloat buttonH = 44.0;
    CGFloat buttonY = sortY + (PPSpaceSortBarHeight - buttonH) / 2.0;
    _newestButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _newestButton.frame = CGRectMake(width - 186.0, buttonY, 88.0, buttonH);
    _newestButton.backgroundColor = [UIColor clearColor];
    _newestButton.titleLabel.font = [PPTheme fontOfSize:12.5];
    [_newestButton setTitle:@"最新发布" forState:UIControlStateNormal];
    [_newestButton addTarget:self action:@selector(sortNewestTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_newestButton setTitleColor:[PPTheme secondaryTextColor] forState:UIControlStateNormal];
    _newestButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [self.view addSubview:_newestButton];
    _clickButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _clickButton.frame = CGRectMake(width - 98.0, buttonY, 88.0, buttonH);
    _clickButton.backgroundColor = [UIColor clearColor];
    _clickButton.titleLabel.font = [PPTheme fontOfSize:12.5];
    [_clickButton setTitle:@"最多播放" forState:UIControlStateNormal];
    [_clickButton addTarget:self action:@selector(sortClickTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_clickButton setTitleColor:[PPTheme secondaryTextColor] forState:UIControlStateNormal];
    _clickButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [self.view addSubview:_clickButton];
    [self updateSortButtons];

    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    __weak PPSpaceViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPSpaceViewController *ss = footerSelf;
        if (ss == nil) return;
        if ([ss->_items count] > 0) [ss loadMore]; else [ss loadCardAndFirstPage];
    };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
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

// v1.2.1: switch 最新发布 (pubdate) / 最多播放 (click): clear the old list, reset
// the paging cursor, debounce 0.35 s and show the unified loading overlay.
- (void)selectSortOrder:(NSString *)order {
    NSString *wanted = [order isEqualToString:@"click"] ? @"click" : @"pubdate";
    if ([wanted isEqualToString:_order]) return;
    _order = [wanted copy];
    [self updateSortButtons];
    if (_sortDebounce != nil) { [_sortDebounce invalidate]; _sortDebounce = nil; }
    // Invalidate any in-flight request for the previous sort order.
    _loadToken += 1;
    _loading = NO;
    _hasMore = YES;
    _page = 1;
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
    if ([_items count] == 0 && _mid > 0 && !_loading) [self loadCardAndFirstPage];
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
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSDictionary *card = [[PPFeedAPI sharedAPI] cardDictionaryForMid:mid error:NULL];
            PPFeedPageResult *page = [[PPFeedAPI sharedAPI] spaceVideosWithMid:mid page:1 order:order error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                [strongSelf->_loadingOverlay hide];
                if (card != nil) [strongSelf applyCard:card];
                if (page.apiCode == 0) {
                    [strongSelf->_items setArray:page.items];
                    NSInteger spcount = MIN((NSInteger)[page.items count], 8);
                    for (NSInteger pi = 0; pi < spcount; pi++) {
                        PPFeedVideoItem *spitem = [page.items objectAtIndex:pi];
                        if ([spitem.pic length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:spitem.pic width:240 height:150];
                    }
                    strongSelf->_page = 1;
                    strongSelf->_hasMore = ([page.items count] >= 30);
                    if ([page.items count] == 0) strongSelf->_signLabel.text = page.message.length > 0 ? page.message : @"该 UP 主暂无视频投稿";
                } else {
                    strongSelf->_hasMore = NO;
                    strongSelf->_nameLabel.text = [NSString stringWithFormat:@"加载失败（%ld）", (long)page.apiCode];
                    strongSelf->_signLabel.text = @"请检查网络后返回重试";
                }
                if (page.apiCode == 0) [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(strongSelf->_hasMore ? @"点击加载更多投稿" : @"没有更多了")];
                else [strongSelf->_stateFooter setState:PPStateFooterFailed text:[NSString stringWithFormat:@"加载失败(%ld)，点击重试", (long)page.apiCode]];
                [strongSelf->_tableView reloadData];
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
    long long fans = 0;
    long long likes = 0;
    long long videos = 0;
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
    NSUInteger token = _loadToken;
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPFeedPageResult *result = [[PPFeedAPI sharedAPI] spaceVideosWithMid:mid page:page order:order error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                if (result.apiCode == 0) {
                    [strongSelf->_items addObjectsFromArray:result.items];
                    strongSelf->_page = page;
                    strongSelf->_hasMore = ([result.items count] >= 30);
                    [strongSelf->_tableView reloadData];
                }
                if (result.apiCode != 0) {
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:[NSString stringWithFormat:@"加载失败(%ld)，点击重试", (long)result.apiCode]];
                } else {
                    [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(strongSelf->_hasMore ? @"点击加载更多投稿" : @"没有更多了")];
                }
            });
        }
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_items count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPSpaceVideoCell";
    PPVideoRowCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    [cell configureWithItem:[_items objectAtIndex:indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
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

@end
