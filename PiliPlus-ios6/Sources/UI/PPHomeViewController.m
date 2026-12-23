#import "PPHomeViewController.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPFeedAPI.h"
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPPreferences.h"
#ifdef ENABLE_AUTOTEST
#import "PPAutotestLog.h"
#include <stdarg.h>
static void PPHomeLiveATLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    PPATLogAppend([NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message]);
}
#else
#define PPHomeLiveATLog(...) ((void)0)
#endif
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPCookieStore.h"
#import "PPLiveAPI.h"
#import "PPLiveRoomCell.h"
#import "PPLiveRoomGridCell.h"
#import "PPLiveTagBar.h"
#import "PPLiveAreaListViewController.h"
#import "PPLivePlayerViewController.h"
#import "PPWeeklyPickerViewController.h"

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

// Visual tab order matches original PiliPlus: 直播 | 推荐 | 热门 | 排行 | 每周必看.
// Internal channel IDs (0=推荐, 1=热门, 2=排行, 3=每周必看, 4=直播) stay unchanged.
static const NSInteger PPHomeChannelDisplayOrder[5] = {4, 0, 1, 2, 3};

static NSInteger PPHomeSlotForChannel(NSInteger channel) {
    for (NSInteger i = 0; i < 5; i++) {
        if (PPHomeChannelDisplayOrder[i] == channel) return i;
    }
    return 1; // 推荐
}

@interface PPHomeViewController () <PPLiveTagBarDelegate> {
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
    NSMutableArray *_liveItems;
    NSInteger _livePage;
    BOOL _liveHasMore;
    BOOL _liveLoading;
    NSUInteger _liveToken;
    PPLiveTagBar *_liveTagBar;
    NSArray *_liveTags;
    NSInteger _liveTagIndex;
    BOOL _liveDoubleColumn;
    UIView *_weeklyBar;
    UILabel *_weeklyLabel;
    UIButton *_weeklySwitchButton;
    NSArray *_weeklySeries;
    NSInteger _weeklyNumber;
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
- (NSInteger)liveRoomCount { return _channel == 4 ? (NSInteger)[_liveItems count] : 0; }
- (NSInteger)liveTagCount { return (NSInteger)[_liveTags count]; }
- (NSInteger)selectedLiveTagIndex { return _liveTagIndex; }
- (BOOL)isLiveTagBarVisible { return (_channel == 4 && _liveTagBar != nil && !_liveTagBar.hidden); }
- (BOOL)isLiveDoubleColumn { return _liveDoubleColumn; }
- (NSString *)selectedLiveTagTitle {
    NSArray *items = [self liveTagItemsIncludingRecommend];
    if (_liveTagIndex < 0 || _liveTagIndex >= (NSInteger)[items count]) return @"推荐";
    return [(PPLiveTagItem *)[items objectAtIndex:_liveTagIndex] title] ?: @"";
}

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
        NSInteger ch = PPHomeChannelDisplayOrder[i];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(buttonWidth * i, 0.0, buttonWidth, 38.0);
        button.tag = ch;
        button.titleLabel.font = [PPTheme fontOfSize:12.5];
        [button setTitle:PPHomeChannelTitle(ch) forState:UIControlStateNormal];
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
    _liveTags = @[];
    _liveTagIndex = 0;
    _liveDoubleColumn = [PPPreferences sharedPreferences].liveDoubleColumn;
    _liveTagBar = [[PPLiveTagBar alloc] initWithFrame:CGRectMake(0.0, 38.0, width, 39.0)];
    _liveTagBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _liveTagBar.delegate = self;
    _liveTagBar.hidden = YES;
    [self.view addSubview:_liveTagBar];

    // Weekly episode switcher bar (shown only on channel 3: 每周必看).
    _weeklySeries = @[];
    _weeklyNumber = 0;
    _weeklyBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 38.0, width, 34.0)];
    _weeklyBar.backgroundColor = [PPTheme pageBackground];
    _weeklyBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _weeklyBar.hidden = YES;
    UIView *weeklyLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, 33.0, width, 1.0)];
    weeklyLine.backgroundColor = [PPTheme separatorColor];
    weeklyLine.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_weeklyBar addSubview:weeklyLine];
    _weeklyLabel = [PPTheme labelWithFrame:CGRectMake(12.0, 7.0, width - 108.0, 20.0)
                                      font:[PPTheme fontOfSize:12.5]
                                     color:[PPTheme textColor]];
    _weeklyLabel.text = @"最新一期";
    _weeklyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [_weeklyBar addSubview:_weeklyLabel];
    _weeklySwitchButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _weeklySwitchButton.frame = CGRectMake(width - 96.0, -5.0, 88.0, 44.0);
    _weeklySwitchButton.backgroundColor = [UIColor clearColor];
    _weeklySwitchButton.titleLabel.font = [PPTheme boldFontOfSize:12.5];
    [_weeklySwitchButton setTitle:@"切换期数 ▾" forState:UIControlStateNormal];
    [_weeklySwitchButton setTitleColor:[PPTheme pinkColor] forState:UIControlStateNormal];
    _weeklySwitchButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [_weeklySwitchButton addTarget:self action:@selector(openWeeklyPicker) forControlEvents:UIControlEventTouchUpInside];
    [_weeklyBar addSubview:_weeklySwitchButton];
    [self.view addSubview:_weeklyBar];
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
    _stateFooter.onRetry = ^{
        PPHomeViewController *ss = footerSelf;
        if (ss == nil) return;
        if (ss->_channel == 4) {
            if ([ss->_liveItems count] == 0) [ss reloadLiveList];
            else [ss loadMoreLiveList];
        } else {
            [ss loadMoreForCurrentChannel:NO];
        }
    };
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
    _liveItems = [[NSMutableArray alloc] init];
    _livePage = 1;
    _liveHasMore = YES;
    _liveLoading = NO;
    _liveToken = 0;
    NSInteger initialChannel = 0;
#ifdef ENABLE_AUTOTEST
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/piliplus_autotest.trigger"] &&
        [PPPreferences sharedPreferences].rememberLastHomeChannel) {
        initialChannel = [PPPreferences sharedPreferences].lastHomeChannel;
    }
#else
    if ([PPPreferences sharedPreferences].rememberLastHomeChannel) {
        initialChannel = [PPPreferences sharedPreferences].lastHomeChannel;
    }
#endif
    if (initialChannel < 0 || initialChannel > 4) initialChannel = 0;
    _channel = initialChannel;
    _doubleColumn = [self isDoubleColumnForChannel:_channel];
    [self updateChannelHighlight];
    if (_channel == 3) [self layoutForWeeklyChannel:YES];
    else if (_channel == 4) [self layoutForLiveChannel:YES];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_accountChanged:) name:PPAccountChangedNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_layoutChanged:) name:@"PPLayoutPreferenceChangedNotification" object:nil];
    _accountKey = [[PPCookieStore sharedStore] activeAccountKey];
}

// v1.2.0: each home sub-page reads its own persisted layout switch. Called on
// channel switch and whenever the view re-appears (e.g. back from Settings).
- (void)syncLayoutFromPreferences {
    BOOL wantedLiveDouble = [PPPreferences sharedPreferences].liveDoubleColumn;
    if (wantedLiveDouble != _liveDoubleColumn) {
        _liveDoubleColumn = wantedLiveDouble;
        if (_channel == 4) [_tableView reloadData];
    }
    BOOL wantedDouble = [self isDoubleColumnForChannel:_channel];
    if (wantedDouble != _doubleColumn) {
        _doubleColumn = wantedDouble;
        [_tableView reloadData];
    }
    if (_channel == 4) [self layoutForLiveChannel:YES];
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
        [_liveItems removeAllObjects];
        [self reloadForLayoutChange];
        return;
    }
    if (_channel == 4) {
        if ([_liveItems count] == 0 && !_liveLoading) [self reloadLiveList];
    } else if ([_items count] == 0 && !_loading) {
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
    [PPPreferences sharedPreferences].lastHomeChannel = channel;
    // v1.2.0: apply the newly selected channel's own layout before loading.
    _doubleColumn = [self isDoubleColumnForChannel:_channel];
    [self updateChannelHighlight];
    BOOL live = (channel == 4);
    BOOL weekly = (channel == 3);
    _placeholderLabel.hidden = YES;
    _tableView.hidden = NO;
    if (live) {
        _liveDoubleColumn = [PPPreferences sharedPreferences].liveDoubleColumn;
        [self layoutForWeeklyChannel:NO];
        [self layoutForLiveChannel:YES];
        _emptyLabel.hidden = YES;
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        _loadToken += 1;
        _loading = NO;
        _hasMore = NO;
        [_items removeAllObjects];
        [_tableView reloadData];
        [self loadLiveTagsIfNeeded];
        return;
    }
    [self layoutForLiveChannel:NO];
    [self layoutForWeeklyChannel:weekly];
    _liveToken += 1;
    _liveLoading = NO;
    [_refreshControl endRefreshing];
    [_tableView reloadData];
    [self reloadForLayoutChange];
}

- (void)layoutForWeeklyChannel:(BOOL)weekly {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    _weeklyBar.hidden = !weekly;
    if (_channel != 4) {
        CGFloat top = 38.0 + (weekly ? 34.0 : 0.0);
        _tableView.frame = CGRectMake(0.0, top, width, height - top);
        _emptyLabel.frame = CGRectMake(16.0, top + 60.0, width - 32.0, 44.0);
    }
}

- (void)openWeeklyPicker {
    if ([_weeklySeries count] == 0) {
        [_loadingOverlay showWithText:@"正在获取期数列表..." inView:self.view];
        __weak PPHomeViewController *weakSelf = self;
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            @autoreleasepool {
                NSArray *series = [[PPFeedAPI sharedAPI] weeklySeriesListWithError:NULL];
                dispatch_async(dispatch_get_main_queue(), ^{
                    PPHomeViewController *ss = weakSelf;
                    if (ss == nil) return;
                    [ss->_loadingOverlay hide];
                    if ([series count] > 0) {
                        ss->_weeklySeries = series;
                        [ss presentWeeklyPickerWithList:series];
                    }
                });
            }
        });
        return;
    }
    [self presentWeeklyPickerWithList:_weeklySeries];
}

- (void)presentWeeklyPickerWithList:(NSArray *)series {
    PPWeeklyPickerViewController *picker = [[PPWeeklyPickerViewController alloc] initWithSeriesList:series selectedNumber:_weeklyNumber];
    __weak PPHomeViewController *weakSelf = self;
    picker.onSelectSeries = ^(PPWeeklySeriesItem *item) {
        PPHomeViewController *ss = weakSelf;
        if (ss == nil || item == nil) return;
        ss->_weeklyNumber = item.number;
        ss->_weeklyLabel.text = [item.subject length] > 0
            ? [NSString stringWithFormat:@"%@ · %@", item.name, item.subject]
            : (item.name ?: [NSString stringWithFormat:@"第%ld期", (long)item.number]);
        [ss reloadForLayoutChange];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.navigationBar.tintColor = [PPTheme pinkColor];
    [self presentViewController:nav animated:YES completion:nil];
}

// v1.4.0: the default-category bar only exists while the 直播 channel is
// selected; the table is pushed down by exactly its height.
- (void)layoutForLiveChannel:(BOOL)live {
    CGFloat width = self.view.bounds.size.width;
    CGFloat height = self.view.bounds.size.height;
    _liveTagBar.hidden = !live;
    CGFloat top = 38.0 + (live ? 39.0 : (_channel == 3 ? 34.0 : 0.0));
    _tableView.frame = CGRectMake(0.0, top, width, height - top);
    _emptyLabel.frame = CGRectMake(16.0, top + 60.0, width - 32.0, 44.0);
}

- (void)loadLiveTagsIfNeeded {
    if ([_liveTags count] > 0) {
        [_liveTagBar setTags:[self liveTagItemsIncludingRecommend] selectedIndex:_liveTagIndex];
        [self reloadLiveList];
        return;
    }
    __weak PPHomeViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSError *error = nil;
            NSArray *tags = [[PPLiveAPI sharedAPI] resolvedDefaultTagsWithError:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPHomeViewController *ss = weakSelf;
                if (ss == nil || ss->_channel != 4) return;
                ss->_liveTags = tags ?: @[];
                if (ss->_liveTagIndex > (NSInteger)[ss->_liveTags count]) ss->_liveTagIndex = 0;
                [ss->_liveTagBar setTags:[ss liveTagItemsIncludingRecommend] selectedIndex:ss->_liveTagIndex];
                [ss reloadLiveList];
            });
        }
    });
}

- (NSArray *)liveTagItemsIncludingRecommend {
    NSMutableArray *items = [NSMutableArray array];
    PPLiveTagItem *recommend = [[PPLiveTagItem alloc] init];
    recommend.title = @"推荐";
    recommend.areaId = -1;
    recommend.parentAreaId = -1;
    [items addObject:recommend];
    // Insert "关注" only while logged in so anonymous live_home indices stay unchanged.
    if ([[PPCookieStore sharedStore] isLoggedIn]) {
        PPLiveTagItem *following = [[PPLiveTagItem alloc] init];
        following.title = @"关注";
        following.areaId = -2;
        following.parentAreaId = -2;
        [items addObject:following];
    }
    for (id raw in (_liveTags ?: @[])) {
        if ([raw isKindOfClass:[PPLiveTagItem class]]) [items addObject:raw];
    }
    return items;
}

- (void)selectLiveTagAtIndex:(NSInteger)index {
    NSArray *displayTags = [self liveTagItemsIncludingRecommend];
    NSInteger count = (NSInteger)[displayTags count];
    if (index < 0 || index >= count) return;
    if (index == _liveTagIndex) return;
    _liveTagIndex = index;
    [_liveTagBar selectIndex:index];
    // Abandon any in-flight page for the previous category so its response
    // cannot overwrite the new list (and so the spinner is not skipped).
    _liveToken += 1;
    _liveLoading = NO;
    [self reloadLiveList];
}

#pragma mark - PPLiveTagBarDelegate

- (void)liveTagBar:(PPLiveTagBar *)bar didSelectIndex:(NSInteger)index {
    if (index == _liveTagIndex) return;
    _liveTagIndex = index;
    _liveToken += 1;
    _liveLoading = NO;
    [self reloadLiveList];
}

- (void)liveTagBarDidTapExpand:(PPLiveTagBar *)bar {
    PPLiveAreaListViewController *controller = [[PPLiveAreaListViewController alloc] initWithNibName:nil bundle:nil];
    [self.navigationController pushViewController:controller animated:YES];
}

- (void)updateChannelHighlight {
    CGFloat buttonWidth = _channelBar.bounds.size.width / 5.0;
    for (UIButton *button in _channelButtons) {
        BOOL selected = (button.tag == _channel);
        [button setTitleColor:(selected ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
    }
    NSInteger slot = PPHomeSlotForChannel(_channel);
    _indicator.frame = CGRectMake(buttonWidth * slot + (buttonWidth - 26.0) / 2.0, 36.0, 26.0, 2.0);
    self.navigationItem.title = [@"首页 · " stringByAppendingString:PPHomeChannelTitle(_channel)];
}

- (void)reloadForLayoutChange {
    if (_channel == 4) { [self reloadLiveList]; return; }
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
    if (_channel == 4) {
        if (_liveLoading) { [sender endRefreshing]; return; }
        [self reloadLiveList];
        return;
    }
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

- (void)reloadLiveList {
    if (_liveLoading) {
        [_refreshControl endRefreshing];
        return;
    }
    _liveToken += 1;
    NSUInteger token = _liveToken;
    _livePage = 1;
    _liveHasMore = YES;
    _liveLoading = YES;
    _emptyLabel.hidden = YES;
    [_stateFooter setState:PPStateFooterIdle text:@""];
    // A category switch must never show the previous category's rooms while the
    // new page is in flight.
    [_liveItems removeAllObjects];
    [_tableView reloadData];
    if (!_refreshControl.isRefreshing) [_loadingOverlay showWithText:@"正在加载直播..." inView:self.view];
    [self fetchLivePage:1 replace:YES token:token];
}

- (void)loadMoreLiveList {
    if (_liveLoading || !_liveHasMore || _channel != 4) return;
    _liveLoading = YES;
    [_stateFooter setState:PPStateFooterLoading text:@""];
    [self fetchLivePage:_livePage + 1 replace:NO token:_liveToken];
}

- (void)fetchLivePage:(NSInteger)page replace:(BOOL)replace token:(NSUInteger)token {
    NSInteger tagIndex = _liveTagIndex;
    NSArray *displayTags = [self liveTagItemsIncludingRecommend];
    PPLiveTagItem *tag = nil;
    if (tagIndex >= 0 && tagIndex < (NSInteger)[displayTags count]) {
        tag = [displayTags objectAtIndex:tagIndex];
    }
    BOOL isRecommend = (tag == nil || tag.areaId == -1);
    BOOL isFollowing = (tag != nil && tag.areaId == -2);
    NSInteger parentAreaId = tag != nil ? tag.parentAreaId : 0;
    NSInteger areaId = tag != nil ? tag.areaId : 0;
    __weak PPHomeViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            BOOL hasMore = NO;
            NSError *error = nil;
            NSArray *rooms = nil;
            if (isFollowing) {
                rooms = [[PPLiveAPI sharedAPI] followedLiveRoomsPage:page hasMore:&hasMore error:&error];
            } else if (isRecommend) {
                rooms = [[PPLiveAPI sharedAPI] liveFeedPage:page hasMore:&hasMore error:&error];
            } else {
                PPLiveSecondPage *second = [[PPLiveAPI sharedAPI] secondPageForParentArea:parentAreaId
                                                                                    area:areaId
                                                                                sortType:nil
                                                                                    page:page
                                                                                   error:&error];
                rooms = second.rooms;
                hasMore = second.hasMore;
            }
            PPHomeLiveATLog(@"LIVE_HOME_REQ tag=%@ parent=%ld area=%ld page=%ld rooms=%lu has_more=%d err=%@",
                            tag.title ?: @"推荐", (long)parentAreaId, (long)areaId, (long)page, (unsigned long)[rooms count],
                            hasMore ? 1 : 0, error != nil ? [error localizedDescription] : @"none");
            dispatch_async(dispatch_get_main_queue(), ^{
                PPHomeViewController *ss = weakSelf;
                if (ss == nil || token != ss->_liveToken || ss->_channel != 4 || tagIndex != ss->_liveTagIndex) return;
                ss->_liveLoading = NO;
                [ss->_refreshControl endRefreshing];
                [ss->_loadingOverlay hide];
                if (error != nil && [rooms count] == 0) {
                    if ([ss->_liveItems count] == 0) {
                        ss->_emptyLabel.text = isFollowing ? @"关注直播加载失败\n下拉刷新重试" : @"直播列表加载失败\n下拉刷新重试";
                        ss->_emptyLabel.hidden = NO;
                    }
                    [ss->_stateFooter setState:PPStateFooterFailed text:@"加载失败，点击重试"];
                    return;
                }
                if (replace) {
                    [ss->_liveItems setArray:rooms];
                } else {
                    NSMutableSet *seen = [NSMutableSet set];
                    for (PPLiveRoomItem *room in ss->_liveItems) [seen addObject:@(room.roomId)];
                    for (PPLiveRoomItem *room in rooms) {
                        if ([seen containsObject:@(room.roomId)]) continue;
                        [seen addObject:@(room.roomId)];
                        [ss->_liveItems addObject:room];
                    }
                }
                ss->_livePage = page;
                ss->_liveHasMore = (hasMore && [rooms count] > 0);
                if ([ss->_liveItems count] == 0) {
                    ss->_emptyLabel.text = isFollowing ? @"当前没有关注的主播在直播" : (isRecommend ? @"暂无在线直播" : @"该分类当前没有正在直播的房间");
                    ss->_emptyLabel.hidden = NO;
                } else {
                    ss->_emptyLabel.hidden = YES;
                }
                [ss->_tableView reloadData];
                [ss->_stateFooter setState:(ss->_liveHasMore ? PPStateFooterIdle : PPStateFooterNoMore)
                                      text:(ss->_liveHasMore ? @"点击加载更多" : @"没有更多直播了")];
                [ss prefetchLiveFromIndex:0 count:8];
            });
        }
    });
}

- (void)layoutForLiveDoubleColumn {
    _liveDoubleColumn = [PPPreferences sharedPreferences].liveDoubleColumn;
    [_tableView reloadData];
}

- (void)prefetchLiveFromIndex:(NSInteger)start count:(NSInteger)count {
    NSInteger total = (NSInteger)[_liveItems count];
    if (start < 0) start = 0;
    NSInteger end = MIN(total, start + count);
    for (NSInteger i = start; i < end; i++) {
        PPLiveRoomItem *room = [_liveItems objectAtIndex:i];
        if ([room.cover length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:room.cover
                                                                                  width:240
                                                                                 height:150];
    }
}

- (void)loadMoreForCurrentChannel:(BOOL)replace {
    if (_loading || !_hasMore || _channel == 4) return;
    _loading = YES;
    NSInteger channel = _channel;
    NSInteger page = _page;
    NSInteger freshIdx = _freshIdx;
    NSInteger brush = _brush;
    NSInteger strongWeeklyNumber = _weeklyNumber;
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
                NSArray *series = [[PPFeedAPI sharedAPI] weeklySeriesListWithError:NULL];
                NSInteger useNum = strongWeeklyNumber;
                if (useNum <= 0 && [series count] > 0) {
                    useNum = [(PPWeeklySeriesItem *)[series objectAtIndex:0] number];
                }
                PPWeeklySeriesItem *matched = nil;
                for (PPWeeklySeriesItem *s in series) {
                    if (s.number == useNum) { matched = s; break; }
                }
                result = (useNum > 0)
                    ? [[PPFeedAPI sharedAPI] weeklyEpisodeWithNumber:useNum error:NULL]
                    : [[PPFeedAPI sharedAPI] weeklyWithError:NULL];
                dispatch_async(dispatch_get_main_queue(), ^{
                    PPHomeViewController *ss = weakSelf;
                    if (ss == nil || ss->_channel != 3) return;
                    if ([series count] > 0) ss->_weeklySeries = series;
                    if (matched != nil) {
                        ss->_weeklyNumber = matched.number;
                        ss->_weeklyLabel.text = [matched.subject length] > 0
                            ? [NSString stringWithFormat:@"%@ · %@", matched.name, matched.subject]
                            : matched.name;
                    }
                });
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
    if (_channel == 4) {
        NSArray *visible = [_tableView indexPathsForVisibleRows];
        if ([visible count] > 0) {
            NSInteger firstRow = [(NSIndexPath *)[visible objectAtIndex:0] row];
            NSInteger lastRow = [(NSIndexPath *)[visible lastObject] row];
            NSInteger firstIndex = _liveDoubleColumn ? firstRow * 2 : firstRow;
            NSInteger span = _liveDoubleColumn ? (lastRow - firstRow + 1) * 2 + 2 : (lastRow - firstRow + 4);
            [self prefetchLiveFromIndex:firstIndex count:MAX(1, span)];
        }
        if (_liveLoading || !_liveHasMore) return;
        if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
            [self loadMoreLiveList];
        }
        return;
    }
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
    if (_channel == 4) {
        if (_liveDoubleColumn) return (NSInteger)(([_liveItems count] + 1) / 2);
        return (NSInteger)[_liveItems count];
    }
    if (_doubleColumn) return (NSInteger)(([_items count] + 1) / 2);
    return (NSInteger)[_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_channel == 4) return _liveDoubleColumn ? 168.0 : 100.0;
    return _doubleColumn ? 156.0 : 88.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_channel == 4) {
        if (_liveDoubleColumn) {
            static NSString *gridIdentifier = @"PPLiveRoomGridCell";
            PPLiveRoomGridCell *cell = [tableView dequeueReusableCellWithIdentifier:gridIdentifier];
            if (cell == nil) {
                cell = [[PPLiveRoomGridCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:gridIdentifier];
            }
            // ROOT CAUSE FIX (v1.4.0): the tap block used to capture the
            // cell-creation indexPath. Reused cells kept the OLD row, so tapping
            // a card opened the room that used to live in that slot. Rebind the
            // block on every configuration with the CURRENT row.
            NSInteger row = indexPath.row;
            __weak PPHomeViewController *weakSelf = self;
            cell.onSelect = ^(NSInteger side) {
                PPHomeViewController *ss = weakSelf;
                if (ss == nil) return;
                [ss openLiveRoomAtIndex:row * 2 + side];
            };
            NSInteger leftIndex = indexPath.row * 2;
            PPLiveRoomItem *left = leftIndex < (NSInteger)[_liveItems count] ? [_liveItems objectAtIndex:leftIndex] : nil;
            NSInteger rightIndex = leftIndex + 1;
            PPLiveRoomItem *right = rightIndex < (NSInteger)[_liveItems count] ? [_liveItems objectAtIndex:rightIndex] : nil;
            [cell configureWithLeftRoom:left rightRoom:right];
            return cell;
        }
        static NSString *liveIdentifier = @"PPLiveRoomCell";
        PPLiveRoomCell *cell = [tableView dequeueReusableCellWithIdentifier:liveIdentifier];
        if (cell == nil) cell = [[PPLiveRoomCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:liveIdentifier];
        [cell configureWithRoom:[_liveItems objectAtIndex:indexPath.row]];
        return cell;
    }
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
    if (_channel == 4) {
        if (_liveDoubleColumn) return;
        [self openLiveRoomAtIndex:indexPath.row];
        return;
    }
    if (_doubleColumn) return;
    PPFeedVideoItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] > 0) [self openVideoItem:item];
}

- (void)openLiveRoomAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_liveItems count]) return;
    PPLiveRoomItem *room = [_liveItems objectAtIndex:index];
    PPLivePlayerViewController *player = [[PPLivePlayerViewController alloc] initWithRoom:room];
    [self.navigationController pushViewController:player animated:YES];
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
    _liveTagIndex = 0;
    [_items removeAllObjects];
    [_liveItems removeAllObjects];
    if ([_liveTags count] > 0) {
        [_liveTagBar setTags:[self liveTagItemsIncludingRecommend] selectedIndex:0];
    }
    [_tableView reloadData];
    if (self.view.window != nil) {
        _accountDirty = NO;
        [self reloadForLayoutChange];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
