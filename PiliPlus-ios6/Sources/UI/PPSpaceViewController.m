#import "PPSpaceViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPFeedAPI.h"
#import "PPImageView.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"

@implementation PPSpaceViewController {
    long long _mid;
    UIView *_header;
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_signLabel;
    UILabel *_statsLabel;
    UITableView *_tableView;
    PPStateFooterView *_stateFooter;
    PPLoadingOverlayView *_loadingOverlay;
    NSMutableArray *_items;
    NSDictionary *_card;
    NSInteger _page;
    BOOL _loading;
    BOOL _hasMore;
}

- (instancetype)initWithMid:(long long)mid {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _mid = mid;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"UP主空间";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 108.0)];
    _header.backgroundColor = [PPTheme pageBackground];
    [self.view addSubview:_header];
    _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(12.0, 12.0, 56.0, 56.0)];
    // v1.2.0 (P2-4): circular avatar is a pre-clipped bitmap; no layer cornerRadius/masksToBounds.
    [_header addSubview:_avatar];
    _nameLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 10.0, bounds.size.width - 86.0, 22.0)
                                   font:[PPTheme boldFontOfSize:16.0]
                                  color:[PPTheme textColor]];
    [_header addSubview:_nameLabel];
    _signLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 33.0, bounds.size.width - 86.0, 32.0)
                                   font:[PPTheme fontOfSize:11.5]
                                  color:[PPTheme secondaryTextColor]];
    _signLabel.numberOfLines = 2;
    [_header addSubview:_signLabel];
    _statsLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 69.0, bounds.size.width - 86.0, 16.0)
                                     font:[PPTheme fontOfSize:11.0]
                                    color:[PPTheme weakTextColor]];
    [_header addSubview:_statsLabel];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0.0, 107.0, bounds.size.width, 1.0)];
    line.backgroundColor = [PPTheme separatorColor];
    [_header addSubview:line];
    _nameLabel.text = @"加载中...";
    if (_mid <= 0) _nameLabel.text = @"无效 UID";

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 108.0, bounds.size.width, bounds.size.height - 108.0)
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
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPSpaceViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPSpaceViewController *ss = footerSelf;
        if (ss == nil) return;
        if ([ss->_items count] > 0) [ss loadMore]; else [ss loadCardAndFirstPage];
    };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if ([_items count] == 0 && _mid > 0 && !_loading) [self loadCardAndFirstPage];
}

- (void)loadCardAndFirstPage {
    if (_loading) return;
    _loading = YES;
    if ([_items count] == 0) [_loadingOverlay showWithText:@"正在加载 UP 主空间..." inView:self.view];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    long long mid = _mid;
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSDictionary *card = [[PPFeedAPI sharedAPI] cardDictionaryForMid:mid error:NULL];
            PPFeedPageResult *page = [[PPFeedAPI sharedAPI] spaceVideosWithMid:mid page:1 error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_loading = NO;
                [strongSelf->_loadingOverlay hide];
                if (card != nil) [strongSelf applyCard:card];
                if (page.apiCode == 0) {
                    [strongSelf->_items setArray:page.items];
                    strongSelf->_page = 1;
                    strongSelf->_hasMore = ([page.items count] >= 30);
                    if ([page.items count] == 0) strongSelf->_signLabel.text = page.message.length > 0 ? page.message : @"该 UP 主暂无视频投稿";
                } else {
                    strongSelf->_hasMore = NO;
                    strongSelf->_nameLabel.text = [NSString stringWithFormat:@"加载失败（%ld）", (long)page.apiCode];
                    strongSelf->_signLabel.text = @"请检查网络后返回重试";
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:[NSString stringWithFormat:@"加载失败(%.0ld)，点击重试", (long)page.apiCode]];
                }
                if (page.apiCode == 0) [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(strongSelf->_hasMore ? @"点击加载更多投稿" : @"没有更多了")];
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
    _statsLabel.text = [NSString stringWithFormat:@"粉丝 %@ · 获赞 %@ · 投稿 %@ · UID %lld",
                        [PPTheme countString:fans], [PPTheme countString:likes], [PPTheme countString:videos], _mid];
}

- (void)loadMore {
    if (_loading || !_hasMore) return;
    _loading = YES;
    [_stateFooter setState:PPStateFooterLoading text:@"正在加载更多..."];
    long long mid = _mid;
    NSInteger page = _page + 1;
    __weak PPSpaceViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPFeedPageResult *result = [[PPFeedAPI sharedAPI] spaceVideosWithMid:mid page:page error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSpaceViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_loading = NO;
                if (result.apiCode == 0) {
                    [strongSelf->_items addObjectsFromArray:result.items];
                    strongSelf->_page = page;
                    strongSelf->_hasMore = ([result.items count] >= 30);
                    [strongSelf->_tableView reloadData];
                }
                if (result.apiCode != 0) {
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:[NSString stringWithFormat:@"加载失败(%.0ld)，点击重试", (long)result.apiCode]];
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
    PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:item.bvid];
    [self.navigationController pushViewController:detail animated:YES];
}

@end
