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
#import "PPSpaceViewController.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"

static const CGFloat PPDynFilterBarHeight = 36.0;
static const CGFloat PPDynMaxTextHeight = 68.0; // ~4 lines at 13 pt

@implementation PPDynamicViewCell {
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_timeLabel;
    UIButton *_authorButton;
    UILabel *_textLabel;
    PPImageView *_videoCover;
    UILabel *_durationLabel;
    UIButton *_videoButton;
    PPImageView *_imageViews[3];
    UIButton *_imageButtons[3];
    UILabel *_moreLabel;
    NSArray *_imageURLs;
    long long _authorMid;
}

+ (CGFloat)textHeightForItem:(PPDynamicItem *)item width:(CGFloat)width {
    if (item == nil || [item.text length] == 0) return 0.0;
    CGFloat contentWidth = MAX(120.0, width - 16.0);
    CGSize bound = [item.text sizeWithFont:[PPTheme fontOfSize:13.0]
                         constrainedToSize:CGSizeMake(contentWidth, PPDynMaxTextHeight)
                             lineBreakMode:NSLineBreakByTruncatingTail];
    CGFloat h = ceil(bound.height);
    if (h < 18.0) h = 18.0;
    if (h > PPDynMaxTextHeight) h = PPDynMaxTextHeight;
    return h;
}

+ (CGFloat)heightForItem:(PPDynamicItem *)item width:(CGFloat)width textHeight:(CGFloat)textHeight {
    (void)width;
    BOOL hasText = (textHeight > 0.0);
    CGFloat mediaY = hasText ? (44.0 + textHeight + 6.0) : 48.0;
    if (item.kind == 1) return mediaY + 171.0 + 10.0;
    if (item.kind == 2) return mediaY + 96.0 + 12.0;
    return hasText ? (44.0 + textHeight + 10.0) : 56.0;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme groupBackground];
        self.contentView.backgroundColor = [PPTheme pageBackground];
        self.contentView.layer.borderColor = [PPTheme cardBorderColor].CGColor;
        self.contentView.layer.borderWidth = 0.5;
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 8.0, 32.0, 32.0)];
        [self.contentView addSubview:_avatar];
        _nameLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 6.0, 220.0, 18.0)
                                        font:[PPTheme boldFontOfSize:13.0]
                                       color:[PPTheme textColor]];
        [self.contentView addSubview:_nameLabel];
        _timeLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 24.0, 220.0, 14.0)
                                        font:[PPTheme fontOfSize:10.0]
                                       color:[PPTheme weakTextColor]];
        [self.contentView addSubview:_timeLabel];

        // Transparent author hit area (>=44 pt height) for jumping to UP space.
        _authorButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _authorButton.frame = CGRectMake(0.0, 0.0, 260.0, 44.0);
        _authorButton.backgroundColor = [UIColor clearColor];
        [_authorButton addTarget:self action:@selector(authorTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_authorButton];

        _textLabel = [PPTheme labelWithFrame:CGRectMake(8.0, 44.0, 304.0, 34.0)
                                        font:[PPTheme fontOfSize:13.0]
                                       color:[PPTheme textColor]];
        _textLabel.numberOfLines = 4;
        _textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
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

- (void)configureWithItem:(PPDynamicItem *)item textHeight:(CGFloat)textHeight {
    _authorMid = item.authorMid;
    _authorButton.enabled = (_authorMid > 0);
    _nameLabel.text = item.authorName;
    _timeLabel.text = item.pubTimestamp > 0 ? [PPTheme relativeTimeStringForTimestamp:item.pubTimestamp] : item.pubTimeText;
    BOOL hasText = ([item.text length] > 0 && textHeight > 0.0);
    _textLabel.text = item.text;
    _textLabel.hidden = !hasText;
    if (hasText) {
        _textLabel.frame = CGRectMake(8.0, 44.0, 304.0, textHeight);
    }
    [_avatar setAvatarURLString:item.authorFace diameter:32.0];
    _imageURLs = [item.imageURLs copy] ?: @[];
    BOOL video = (item.kind == 1);
    BOOL images = (item.kind == 2);
    CGFloat mediaY = hasText ? (44.0 + textHeight + 6.0) : 48.0;
    _videoCover.hidden = !video;
    _videoButton.hidden = !video;
    _durationLabel.hidden = !video;
    if (video) {
        _videoCover.frame = CGRectMake(8.0, mediaY, 304.0, 171.0);
        _videoButton.frame = _videoCover.frame;
        [_videoCover setImageURLString:item.cover width:320 height:180];
        _durationLabel.text = [PPTheme durationString:item.duration];
        _durationLabel.frame = CGRectMake(8.0 + 304.0 - 52.0, mediaY + 171.0 - 18.0, 50.0, 16.0);
    }
    for (int i = 0; i < 3; i++) {
        BOOL show = images && i < (NSInteger)[_imageURLs count];
        _imageViews[i].hidden = !show;
        _imageButtons[i].hidden = !show;
        if (show) {
            _imageViews[i].frame = CGRectMake(8.0 + i * 104.0, mediaY, 96.0, 96.0);
            _imageButtons[i].frame = _imageViews[i].frame;
            [_imageViews[i] setImageURLString:[_imageURLs objectAtIndex:i] width:320 height:320];
        }
    }
    _moreLabel.frame = CGRectMake(8.0 + 2 * 104.0 + 52.0, mediaY + 38.0, 44.0, 20.0);
    BOOL more = images && [_imageURLs count] > 3;
    _moreLabel.hidden = !more;
    if (more) _moreLabel.text = [NSString stringWithFormat:@"+%lu", (unsigned long)([_imageURLs count] - 3)];
}

- (void)authorTapped {
    if (_authorMid > 0 && self.onOpenAuthor) self.onOpenAuthor(_authorMid);
}

- (void)videoTapped {
    if (self.onOpenVideo) self.onOpenVideo(nil);
}

- (void)imageTapped:(UIButton *)sender {
    if (self.onOpenImage) self.onOpenImage(sender.tag);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onOpenAuthor = nil;
    self.onOpenVideo = nil;
    self.onOpenImage = nil;
    _authorMid = 0;
    [_avatar cancelLoading];
    for (int i = 0; i < 3; i++) [_imageViews[i] cancelLoading];
    [_videoCover cancelLoading];
}

@end

@interface PPDynamicsViewController () <UITableViewDataSource, UITableViewDelegate>
@end

@implementation PPDynamicsViewController {
    UIView *_filterBar;
    UIView *_filterIndicator;
    NSArray *_filterButtons;
    NSInteger _filterIndex; // 0=全部 1=视频 2=图文
    UITableView *_tableView;
    UIView *_promptView;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_items;
    NSMutableArray *_textHeights;
    NSMutableArray *_rowHeights;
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
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;

    // 36 pt top filter bar (全部 / 视频 / 图文), pure frame layout.
    _filterBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, PPDynFilterBarHeight)];
    _filterBar.backgroundColor = [PPTheme pageBackground];
    _filterBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_filterBar];
    NSArray *titles = @[@"全部", @"视频", @"图文"];
    NSMutableArray *buttons = [NSMutableArray array];
    CGFloat btnW = width / 3.0;
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(btnW * i, 0.0, btnW, PPDynFilterBarHeight);
        btn.tag = i;
        btn.titleLabel.font = [PPTheme fontOfSize:13.0];
        [btn setTitle:[titles objectAtIndex:i] forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(filterTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_filterBar addSubview:btn];
        [buttons addObject:btn];
    }
    _filterButtons = [buttons copy];
    _filterIndicator = [[UIView alloc] initWithFrame:CGRectMake((btnW - 32.0) / 2.0, PPDynFilterBarHeight - 2.0, 32.0, 2.0)];
    _filterIndicator.backgroundColor = [PPTheme pinkColor];
    [_filterBar addSubview:_filterIndicator];
    UIView *filterLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPDynFilterBarHeight - 1.0, width, 1.0)];
    filterLine.backgroundColor = [PPTheme separatorColor];
    [_filterBar addSubview:filterLine];
    _filterIndex = 0;
    [self updateFilterHighlight];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, PPDynFilterBarHeight, width, bounds.size.height - PPDynFilterBarHeight) style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _items = [[NSMutableArray alloc] init];
    _textHeights = [[NSMutableArray alloc] init];
    _rowHeights = [[NSMutableArray alloc] init];
    _nextOffset = @"";
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 90.0, bounds.size.width - 32.0, 44.0)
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

- (void)updateFilterHighlight {
    CGFloat btnW = (_filterBar.bounds.size.width > 0.0 ? _filterBar.bounds.size.width : 320.0) / 3.0;
    for (UIButton *btn in _filterButtons) {
        BOOL sel = (btn.tag == _filterIndex);
        [btn setTitleColor:(sel ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
    }
    _filterIndicator.frame = CGRectMake(btnW * _filterIndex + (btnW - 32.0) / 2.0, PPDynFilterBarHeight - 2.0, 32.0, 2.0);
}

- (void)filterTapped:(UIButton *)sender {
    if (sender.tag == _filterIndex) return;
    _filterIndex = sender.tag;
    [self updateFilterHighlight];
    _loadToken += 1;
    _loading = NO;
    [_items removeAllObjects];
    [_textHeights removeAllObjects];
    [_rowHeights removeAllObjects];
    _nextOffset = @"";
    _hasMore = YES;
    _emptyLabel.hidden = YES;
    [_tableView reloadData];
    [_tableView setContentOffset:CGPointZero animated:NO];
    [self reloadFeedReplace:YES];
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
        [_textHeights removeAllObjects];
        [_rowHeights removeAllObjects];
        _nextOffset = @"";
        _hasMore = YES;
        [_tableView reloadData];
    }
    if (!loggedIn) {
        _loadToken += 1;
        _loading = NO;
        [_items removeAllObjects];
        [_textHeights removeAllObjects];
        [_rowHeights removeAllObjects];
        [_tableView reloadData];
        _promptView.hidden = NO;
        _filterBar.hidden = YES;
        _tableView.hidden = YES;
        _emptyLabel.hidden = YES;
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        return;
    }
    _promptView.hidden = YES;
    _filterBar.hidden = NO;
    _tableView.hidden = NO;
    if ([_items count] == 0 && !_loading) [self reloadFeedReplace:YES];
}

- (void)openLogin {
    [self.navigationController pushViewController:[[PPAccountManagerViewController alloc] init] animated:YES];
}

- (void)appendItemsWithCachedHeights:(NSArray *)newItems {
    CGFloat width = self.view.bounds.size.width > 0.0 ? self.view.bounds.size.width : 320.0;
    for (PPDynamicItem *item in newItems) {
        CGFloat th = [PPDynamicViewCell textHeightForItem:item width:width];
        CGFloat rh = [PPDynamicViewCell heightForItem:item width:width textHeight:th];
        [_items addObject:item];
        [_textHeights addObject:@(th)];
        [_rowHeights addObject:@(rh)];
    }
}

- (void)reloadFeedReplace:(BOOL)replace {
    if (_loading || ![[PPCookieStore sharedStore] isLoggedIn]) return;
    _loading = YES;
    if (replace && [_items count] == 0) [_loadingOverlay showWithText:@"正在加载动态..." inView:self.view];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    NSString *offset = replace ? @"" : (_nextOffset ?: @"");
    NSInteger filter = _filterIndex;
    NSString *apiType = (filter == 1) ? @"video" : @"all";
    NSUInteger token = _loadToken + 1;
    _loadToken = token;
    __weak PPDynamicsViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSMutableArray *collected = [NSMutableArray array];
            NSString *cursor = offset;
            BOOL hasMore = NO;
            NSInteger apiCode = 0;
            NSString *message = @"";
            NSInteger maxFetches = (filter == 2) ? 3 : 1; // cap extra fetches for image filter
            for (NSInteger round = 0; round < maxFetches; round++) {
                PPDynamicFeedResult *result = [[PPDynamicAPI sharedAPI] fetchFeedWithOffset:cursor type:apiType error:NULL];
                apiCode = result.apiCode;
                message = result.message ?: @"";
                if (result.apiCode != 0) {
                    hasMore = NO;
                    break;
                }
                cursor = result.offset ?: @"";
                hasMore = result.hasMore;
                for (PPDynamicItem *item in (result.items ?: @[])) {
                    if (filter == 2 && item.kind != 2) continue;
                    [collected addObject:item];
                }
                if (filter != 2 || [collected count] >= 6 || !hasMore) break;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPDynamicsViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_loadToken) return;
                strongSelf->_loading = NO;
                [strongSelf->_loadingOverlay hide];
                if (apiCode == 0) {
                    if (replace) {
                        [strongSelf->_items removeAllObjects];
                        [strongSelf->_textHeights removeAllObjects];
                        [strongSelf->_rowHeights removeAllObjects];
                    }
                    [strongSelf appendItemsWithCachedHeights:collected];
                    strongSelf->_nextOffset = cursor;
                    strongSelf->_hasMore = hasMore;
                } else {
                    strongSelf->_hasMore = NO;
                    if ([strongSelf->_items count] == 0) {
                        strongSelf->_emptyLabel.text = [NSString stringWithFormat:@"动态加载失败（%ld）\n%@", (long)apiCode, message.length > 0 ? message : @"请稍后重试"];
                        [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"动态加载失败，点击重试"];
                    }
                }
                strongSelf->_emptyLabel.hidden = ([strongSelf->_items count] > 0);
                if ([strongSelf->_items count] == 0 && apiCode == 0) {
                    strongSelf->_emptyLabel.text = (filter == 2) ? @"近期没有图文动态，下拉或上拉重试" : @"暂无关注动态";
                    strongSelf->_emptyLabel.hidden = NO;
                    [strongSelf->_stateFooter setState:(hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                                  text:(hasMore ? @"点击继续查找" : @"暂无关注动态")];
                } else if (apiCode == 0) {
                    [strongSelf->_stateFooter setState:(strongSelf->_hasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                                  text:(strongSelf->_hasMore ? @"点击加载更多" : @"没有更多了")];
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
    (void)tableView; (void)section;
    return (NSInteger)[_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    if (indexPath.row < (NSInteger)[_rowHeights count]) {
        return (CGFloat)[[self->_rowHeights objectAtIndex:indexPath.row] doubleValue];
    }
    return 84.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPDynamicViewCell";
    PPDynamicViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPDynamicViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    if (indexPath.row >= (NSInteger)[_items count]) return cell;
    PPDynamicItem *item = [_items objectAtIndex:indexPath.row];
    CGFloat th = (indexPath.row < (NSInteger)[_textHeights count]) ? (CGFloat)[[_textHeights objectAtIndex:indexPath.row] doubleValue] : 0.0;
    [cell configureWithItem:item textHeight:th];
    NSString *bvid = [item.bvid copy];
    long long aid = item.aid;
    long long cid = item.cid;
    __weak PPDynamicsViewController *weakSelf = self;
    cell.onOpenAuthor = ^(long long mid) {
        PPDynamicsViewController *strongSelf = weakSelf;
        if (strongSelf != nil && mid > 0) {
            [strongSelf.navigationController pushViewController:[[PPSpaceViewController alloc] initWithMid:mid] animated:YES];
        }
    };
    cell.onOpenVideo = ^(NSString *ignored) {
        (void)ignored;
        PPDynamicsViewController *strongSelf = weakSelf;
        if (strongSelf != nil && [bvid length] > 0) {
            [strongSelf.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:bvid aid:aid cid:cid] animated:YES];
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
    [_textHeights removeAllObjects];
    [_rowHeights removeAllObjects];
    _nextOffset = @"";
    _hasMore = YES;
    [_tableView reloadData];
    if (self.view.window != nil) {
        _accountDirty = NO;
        BOOL loggedIn = [[PPCookieStore sharedStore] isLoggedIn];
        if (loggedIn) {
            _promptView.hidden = YES;
            _filterBar.hidden = NO;
            _tableView.hidden = NO;
            [self reloadFeedReplace:YES];
        } else {
            _promptView.hidden = NO;
            _filterBar.hidden = YES;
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
