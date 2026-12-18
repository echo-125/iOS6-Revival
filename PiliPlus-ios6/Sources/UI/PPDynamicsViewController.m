#import "PPDynamicsViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPDynamicAPI.h"
#import "PPImageView.h"
#import "PPCookieStore.h"
#import "PPVideoDetailViewController.h"
#import "PPImageViewerViewController.h"
#import "PPAccountManagerViewController.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"

@interface PPDynamicViewCell : UITableViewCell
@property (nonatomic, copy) void (^onOpenVideo)(NSString *bvid);
@property (nonatomic, copy) void (^onOpenImage)(NSInteger index);
- (void)configureWithItem:(PPDynamicItem *)item;
@end

@implementation PPDynamicViewCell {
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_timeLabel;
    UILabel *_textLabel;
    PPImageView *_videoCover;
    UILabel *_durationLabel;
    UIButton *_videoButton;
    PPImageView *_imageViews[3];
    UIButton *_imageButtons[3];
    UILabel *_moreLabel;
    NSArray *_imageURLs;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        // v1.2.0: #F4F4F4 page + white card with a 1 px #E5E5E5 border (no corner radius).
        self.backgroundColor = [PPTheme groupBackground];
        self.contentView.backgroundColor = [PPTheme pageBackground];
        self.contentView.layer.borderColor = [PPTheme cardBorderColor].CGColor;
        self.contentView.layer.borderWidth = 0.5;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 8.0, 32.0, 32.0)];
        // v1.2.0 (P2-4): circular avatar is a pre-clipped bitmap; no layer cornerRadius/masksToBounds.
        [self.contentView addSubview:_avatar];
        _nameLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 6.0, 180.0, 18.0)
                                        font:[PPTheme boldFontOfSize:13.0]
                                       color:[PPTheme textColor]];
        [self.contentView addSubview:_nameLabel];
        _timeLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 24.0, 180.0, 14.0)
                                        font:[PPTheme fontOfSize:10.0]
                                       color:[PPTheme weakTextColor]];
        [self.contentView addSubview:_timeLabel];
        _textLabel = [PPTheme labelWithFrame:CGRectMake(8.0, 44.0, 304.0, 34.0)
                                        font:[PPTheme fontOfSize:13.0]
                                       color:[PPTheme textColor]];
        _textLabel.numberOfLines = 2;
        [self.contentView addSubview:_textLabel];
        _videoCover = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 82.0, 304.0, 171.0)];
        [self.contentView addSubview:_videoCover];
        _durationLabel = [PPTheme labelWithFrame:CGRectMake(8.0 + 304.0 - 52.0, 82.0 + 171.0 - 18.0, 50.0, 16.0)
                                           font:[PPTheme fontOfSize:10.5]
                                          color:[UIColor whiteColor]];
        _durationLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
        _durationLabel.textAlignment = NSTextAlignmentCenter;
        [self.contentView addSubview:_durationLabel];
        _videoButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _videoButton.frame = _videoCover.frame;
        _videoButton.backgroundColor = [UIColor clearColor];
        [_videoButton addTarget:self action:@selector(videoTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_videoButton];

        for (int i = 0; i < 3; i++) {
            _imageViews[i] = [[PPImageView alloc] initWithFrame:CGRectMake(8.0 + i * 104.0, 80.0, 96.0, 96.0)];
            [self.contentView addSubview:_imageViews[i]];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
            button.frame = _imageViews[i].frame;
            button.backgroundColor = [UIColor clearColor];
            button.tag = i;
            [button addTarget:self action:@selector(imageTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self.contentView addSubview:button];
            _imageButtons[i] = button;
        }
        _moreLabel = [PPTheme labelWithFrame:CGRectMake(8.0 + 2 * 104.0 + 52.0, 120.0, 44.0, 20.0)
                                       font:[PPTheme boldFontOfSize:14.0]
                                      color:[UIColor whiteColor]];
        _moreLabel.textAlignment = NSTextAlignmentCenter;
        _moreLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.6];
        [self.contentView addSubview:_moreLabel];
    }
    return self;
}

- (void)configureWithItem:(PPDynamicItem *)item {
    _nameLabel.text = item.authorName;
    _timeLabel.text = item.pubTimestamp > 0 ? [PPTheme relativeTimeStringForTimestamp:item.pubTimestamp] : item.pubTimeText;
    BOOL hasText = ([item.text length] > 0);
    _textLabel.text = item.text;
    _textLabel.hidden = !hasText;
    [_avatar setAvatarURLString:item.authorFace diameter:32.0];
    _imageURLs = [item.imageURLs copy] ?: @[];
    BOOL video = (item.kind == 1);
    BOOL images = (item.kind == 2);
    _videoCover.hidden = !video;
    _videoButton.hidden = !video;
    _durationLabel.hidden = !video;
    if (video) {
        _videoCover.frame = CGRectMake(8.0, 82.0, 304.0, 171.0);
        [_videoCover setImageURLString:item.cover width:320 height:180];
        _durationLabel.text = [PPTheme durationString:item.duration];
        _durationLabel.frame = CGRectMake(8.0 + 304.0 - 52.0, 82.0 + 171.0 - 18.0, 50.0, 16.0);
    }
    // v1.2.0: pure-image dynamics pull the image grid up under the header row.
    CGFloat imageY = hasText ? 80.0 : 48.0;
    for (int i = 0; i < 3; i++) {
        BOOL show = images && i < (NSInteger)[_imageURLs count];
        _imageViews[i].hidden = !show;
        _imageButtons[i].hidden = !show;
        if (show) {
            _imageViews[i].frame = CGRectMake(8.0 + i * 104.0, imageY, 96.0, 96.0);
            _imageButtons[i].frame = _imageViews[i].frame;
            [_imageViews[i] setImageURLString:[_imageURLs objectAtIndex:i] width:320 height:320];
        }
    }
    _moreLabel.frame = CGRectMake(8.0 + 2 * 104.0 + 52.0, imageY + 38.0, 44.0, 20.0);
    BOOL more = images && [_imageURLs count] > 3;
    _moreLabel.hidden = !more;
    if (more) _moreLabel.text = [NSString stringWithFormat:@"+%lu", (unsigned long)([_imageURLs count] - 3)];
}

- (void)videoTapped {
    // The item's bvid is stored by the owning controller through the block.
    if (self.onOpenVideo) self.onOpenVideo(nil);
}

- (void)imageTapped:(UIButton *)sender {
    if (self.onOpenImage) self.onOpenImage(sender.tag);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onOpenVideo = nil;
    self.onOpenImage = nil;
    [_avatar cancelLoading];
    for (int i = 0; i < 3; i++) [_imageViews[i] cancelLoading];
    [_videoCover cancelLoading];
}

@end

@interface PPDynamicsViewController () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation PPDynamicsViewController {
    UITableView *_tableView;
    UIView *_promptView;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_items;
    NSString *_nextOffset;
    BOOL _hasMore;
    BOOL _loading;
    BOOL _wasLoggedIn;
    NSUInteger _loadToken;
    BOOL _accountDirty;
    NSString *_accountKey;
}

- (BOOL)showsLoginPrompt { return !_promptView.hidden; }
- (NSInteger)visibleItemCount { return (NSInteger)[_items count]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"动态";
    // v1.2.0: edge-to-edge tab root (nav bar hidden); #F4F4F4 page + white cards.
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _items = [[NSMutableArray alloc] init];
    _nextOffset = @"";
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 70.0, bounds.size.width - 32.0, 44.0)
                                     font:[PPTheme fontOfSize:13.0]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPDynamicsViewController *footerSelf = self;
    _stateFooter.onRetry = ^{ [footerSelf reloadFeedReplace:YES]; };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];

    _promptView = [[UIView alloc] initWithFrame:bounds];
    _promptView.backgroundColor = [PPTheme pageBackground];
    _promptView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_promptView];
    UILabel *prompt = [PPTheme labelWithFrame:CGRectMake(20.0, 140.0, bounds.size.width - 40.0, 24.0)
                                          font:[PPTheme fontOfSize:14.0]
                                         color:[PPTheme secondaryTextColor]];
    prompt.text = @"登录账号后查看关注动态";
    prompt.textAlignment = NSTextAlignmentCenter;
    [_promptView addSubview:prompt];
    UIButton *loginButton = [UIButton buttonWithType:UIButtonTypeCustom];
    loginButton.frame = CGRectMake((bounds.size.width - 140.0) / 2.0, 176.0, 140.0, 44.0);
    loginButton.backgroundColor = [PPTheme pinkColor];
    loginButton.layer.cornerRadius = 6.0;
    loginButton.titleLabel.font = [PPTheme fontOfSize:14.0];
    [loginButton setTitle:@"去登录" forState:UIControlStateNormal];
    [loginButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [loginButton addTarget:self action:@selector(openLogin) forControlEvents:UIControlEventTouchUpInside];
    [_promptView addSubview:loginButton];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_accountChanged:) name:PPAccountChangedNotification object:nil];
    _accountKey = [[PPCookieStore sharedStore] activeAccountKey];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *key = [[PPCookieStore sharedStore] activeAccountKey];
    if (![key isEqualToString:_accountKey]) { _accountKey = key; _accountDirty = YES; }
    BOOL loggedIn = [[PPCookieStore sharedStore] isLoggedIn];
    _wasLoggedIn = loggedIn;
    if (_accountDirty) {
        _accountDirty = NO;
        _loadToken += 1;
        _loading = NO;
        [_items removeAllObjects];
        _nextOffset = @"";
        _hasMore = YES;
        [_tableView reloadData];
    }
    if (!loggedIn) {
        _loadToken += 1;
        _loading = NO;
        [_items removeAllObjects];
        [_tableView reloadData];
        _promptView.hidden = NO;
        _tableView.hidden = YES;
        _emptyLabel.hidden = YES;
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        return;
    }
    _promptView.hidden = YES;
    _tableView.hidden = NO;
    if ([_items count] == 0 && !_loading) [self reloadFeedReplace:YES];
}

- (void)openLogin {
    [self.navigationController pushViewController:[[PPAccountManagerViewController alloc] init] animated:YES];
}

- (void)reloadFeedReplace:(BOOL)replace {
    if (_loading || ![[PPCookieStore sharedStore] isLoggedIn]) return;
    _loading = YES;
    if (replace && [_items count] == 0) [_loadingOverlay showWithText:@"正在加载动态..." inView:self.view];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    NSString *offset = replace ? @"" : (_nextOffset ?: @"");
    NSUInteger token = _loadToken + 1;
    _loadToken = token;
    __weak PPDynamicsViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPDynamicFeedResult *result = [[PPDynamicAPI sharedAPI] fetchFeedWithOffset:offset error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPDynamicsViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                [strongSelf->_loadingOverlay hide];
                if (result.apiCode == 0) {
                    if (replace) [strongSelf->_items removeAllObjects];
                    [strongSelf->_items addObjectsFromArray:result.items ?: @[]];
                    strongSelf->_nextOffset = result.offset ?: @"";
                    strongSelf->_hasMore = result.hasMore;
                } else {
                    strongSelf->_hasMore = NO;
                    if ([strongSelf->_items count] == 0) {
                        strongSelf->_emptyLabel.text = [NSString stringWithFormat:@"动态加载失败（%ld）\n%@", (long)result.apiCode, result.message ?: @"请稍后重试"];
                        [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"动态加载失败，点击重试"];
                    }
                }
                strongSelf->_emptyLabel.hidden = ([strongSelf->_items count] > 0);
                if ([strongSelf->_items count] == 0 && result.apiCode == 0) {
                    strongSelf->_emptyLabel.text = @"暂无关注动态";
                    strongSelf->_emptyLabel.hidden = NO;
                    [strongSelf->_stateFooter setState:PPStateFooterNoMore text:@"暂无关注动态"];
                } else if (result.apiCode == 0) {
                    [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore) text:(strongSelf->_hasMore ? @"点击加载更多" : @"没有更多了")];
                }
                [strongSelf->_tableView reloadData];
                NSInteger pcount = MIN((NSInteger)[strongSelf->_items count], 8);
                for (NSInteger pi = 0; pi < pcount; pi++) {
                    PPDynamicItem *pitem = [strongSelf->_items objectAtIndex:pi];
                    if ([pitem.authorFace length] > 0) [[PPImageCache sharedCache] prefetchAvatarURLString:pitem.authorFace diameter:32.0];
                    if (pitem.kind == 1 && [pitem.cover length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:pitem.cover width:320 height:180];
                }
            });
        }
    });
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView || _loading || !_hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 240.0) {
        [self reloadFeedReplace:NO];
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    PPDynamicItem *item = [_items objectAtIndex:indexPath.row];
    if (item.kind == 1) return ([item.text length] > 0) ? 261.0 : 228.0;
    if (item.kind == 2) return ([item.text length] > 0) ? 188.0 : 156.0;
    return ([item.text length] > 0) ? 84.0 : 56.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPDynamicViewCell";
    PPDynamicViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPDynamicViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    PPDynamicItem *item = [_items objectAtIndex:indexPath.row];
    [cell configureWithItem:item];
    NSString *bvid = [item.bvid copy];
    __weak PPDynamicsViewController *weakSelf = self;
    cell.onOpenVideo = ^(NSString *ignored) {
        (void)ignored;
        PPDynamicsViewController *strongSelf = weakSelf;
        if (strongSelf != nil && [bvid length] > 0) {
            [strongSelf.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:bvid aid:item.aid cid:item.cid] animated:YES];
        }
    };
    NSArray *images = [item.imageURLs copy] ?: @[];
    cell.onOpenImage = ^(NSInteger index) {
        PPDynamicsViewController *strongSelf = weakSelf;
        if (strongSelf != nil && [images count] > 0) {
            [strongSelf.navigationController pushViewController:[[PPImageViewerViewController alloc] initWithImageURLStrings:images startIndex:index] animated:YES];
        }
    };
    return cell;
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
    _loadToken += 1;
    _loading = NO;
    [_items removeAllObjects];
    _nextOffset = @"";
    _hasMore = YES;
    [_tableView reloadData];
    if (self.view.window != nil) {
        _accountDirty = NO;
        BOOL loggedIn = [[PPCookieStore sharedStore] isLoggedIn];
        if (loggedIn) {
            _promptView.hidden = YES;
            _tableView.hidden = NO;
            [self reloadFeedReplace:YES];
        } else {
            _promptView.hidden = NO;
            _tableView.hidden = YES;
            _emptyLabel.hidden = YES;
            [_loadingOverlay hide];
            [_stateFooter setState:PPStateFooterIdle text:@""];
        }
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
