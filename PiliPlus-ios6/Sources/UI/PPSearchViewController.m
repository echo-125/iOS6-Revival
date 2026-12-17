#import "PPSearchViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPFeedAPI.h"
#import "PPVideoCell.h"
#import "PPVideoDetailViewController.h"
#import "PPSpaceViewController.h"
#import "PPImageCache.h"
#import "PPImageView.h"
#import "PPPreferences.h"

static NSString * const PPSearchHistoryKey = @"PPSearchHistory";
static const NSInteger PPSearchMaxHistory = 20;

typedef NS_ENUM(NSInteger, PPSearchState) {
    PPSearchStateIdle = 0,
    PPSearchStateSuggestions = 1,
    PPSearchStateResults = 2
};

@interface PPSearchUserCell : UITableViewCell
- (void)configureWithUser:(PPSearchUserItem *)user;
@end

@implementation PPSearchUserCell {
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_summaryLabel;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme pageBackground];
        _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 10.0, 44.0, 44.0)];
        // v1.2.0 (P2-4): circular avatar is a pre-clipped bitmap; no layer cornerRadius/masksToBounds.
        [self.contentView addSubview:_avatar];
        _nameLabel = [PPTheme labelWithFrame:CGRectMake(60.0, 8.0, 252.0, 20.0)
                                         font:[PPTheme boldFontOfSize:13.5]
                                        color:[PPTheme textColor]];
        [self.contentView addSubview:_nameLabel];
        _summaryLabel = [PPTheme labelWithFrame:CGRectMake(60.0, 29.0, 252.0, 27.0)
                                            font:[PPTheme fontOfSize:11.0]
                                           color:[PPTheme weakTextColor]];
        _summaryLabel.numberOfLines = 2;
        [self.contentView addSubview:_summaryLabel];
    }
    return self;
}

- (void)configureWithUser:(PPSearchUserItem *)user {
    _nameLabel.text = [NSString stringWithFormat:@"%@  L%ld", user.name, (long)user.level];
    _summaryLabel.text = [NSString stringWithFormat:@"粉丝 %@ · 投稿 %@ · %@", [PPTheme countString:user.fans], [PPTheme countString:user.videoCount], user.sign.length > 0 ? user.sign : @"暂无签名"];
    [_avatar setAvatarURLString:user.face diameter:44.0];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [_avatar cancelLoading];
}
@end

@interface PPSearchViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate, UIScrollViewDelegate> {
    UISearchBar *_searchBar;
    UIView *_controls;
    UISegmentedControl *_modeControl;
    UIButton *_durationButton;
    UITableView *_tableView;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_items;
    NSArray *_suggestions;
    NSArray *_hotWords;
    NSMutableArray *_history;
    PPSearchState _state;
    NSInteger _mode;
    NSString *_activeKeyword;
    NSString *_defaultKeyword;
    NSTimer *_suggestTimer;
    BOOL _searching;
    BOOL _hasMore;
    NSInteger _page;
    NSInteger _sortIndex;
    NSInteger _durationIndex;
    NSUInteger _searchToken;
    NSUInteger _suggestToken;
    BOOL _doubleColumn;
}
@end

@implementation PPSearchViewController

- (NSInteger)resultCount { return _state == PPSearchStateResults ? (NSInteger)[_items count] : 0; }
- (NSString *)activeKeyword { return _activeKeyword; }

- (NSArray *)loadHistoryArray {
    id stored = [[NSUserDefaults standardUserDefaults] objectForKey:PPSearchHistoryKey];
    NSMutableArray *result = [NSMutableArray array];
    if ([stored isKindOfClass:[NSArray class]]) {
        for (id item in stored) {
            if ([item isKindOfClass:[NSString class]] && [(NSString *)item length] > 0 && ![result containsObject:item]) [result addObject:item];
        }
    }
    return result;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"搜索";
    self.view.backgroundColor = [PPTheme pageBackground];
    // v1.2.0: edge-to-edge tab root (nav bar hidden); "清空" now lives in the
    // search-history section header instead of a permanent nav button.
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width;
    _items = [[NSMutableArray alloc] init];
    _suggestions = @[];
    _hotWords = @[];
    _history = [[self loadHistoryArray] mutableCopy];
    _state = PPSearchStateIdle;
    _mode = 0;
    _hasMore = NO;
    _doubleColumn = [[PPPreferences sharedPreferences] isDoubleColumnForChannel:PPLayoutChannelSearch];

    _searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    _searchBar.delegate = self;
    _searchBar.placeholder = @"搜索视频 / UP主 / UID";
    _searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_searchBar];

    _controls = [[UIView alloc] initWithFrame:CGRectMake(0.0, 44.0, width, 42.0)];
    _controls.backgroundColor = [PPTheme pageBackground];
    _controls.hidden = YES;
    [self.view addSubview:_controls];
    // v1.2.0: no more two cramped segmented controls on one row. Left: compact
    // [视频 | 用户]; right: two clear capsule buttons (综合 ▾ / 时长：全部 ▾).
    _modeControl = [[UISegmentedControl alloc] initWithItems:@[@"视频", @"用户"]];
    _modeControl.frame = CGRectMake(8.0, 5.0, 92.0, 32.0);
    _modeControl.selectedSegmentIndex = 0;
    _modeControl.tintColor = [PPTheme pinkColor];
    [_modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [_controls addSubview:_modeControl];
    // v1.2.0: the legacy segmented sort control is retired; the capsule button
    // below replaces it. Keep the ivar nil so nothing can re-show a zero-frame control.
    _durationButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _durationButton.frame = CGRectMake(width - 108.0, 5.0, 100.0, 32.0);
    _durationButton.titleLabel.font = [PPTheme fontOfSize:11.5];
    _durationButton.backgroundColor = [PPTheme groupBackground];
    _durationButton.layer.cornerRadius = 16.0;
    [_durationButton setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
    [_durationButton addTarget:self action:@selector(durationTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controls addSubview:_durationButton];
    UIButton *sortButton = [UIButton buttonWithType:UIButtonTypeCustom];
    sortButton.tag = 1001;
    sortButton.frame = CGRectMake(width - 108.0 - 62.0, 5.0, 58.0, 32.0);
    [sortButton setTitle:@"综合 ▾" forState:UIControlStateNormal];
    sortButton.titleLabel.font = [PPTheme fontOfSize:11.5];
    sortButton.backgroundColor = [PPTheme groupBackground];
    sortButton.layer.cornerRadius = 16.0;
    [sortButton setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
    [sortButton addTarget:self action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_controls addSubview:sortButton];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 44.0, width, bounds.size.height - 44.0) style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 100.0, width - 32.0, 44.0)
                                     font:[PPTheme fontOfSize:13.0]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.hidden = YES;
    [self.view addSubview:_emptyLabel];
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    __weak PPSearchViewController *footerSelf = self;
    _stateFooter.onRetry = ^{
        PPSearchViewController *ss = footerSelf;
        if (ss == nil) return;
        ss->_searchToken += 1;
        NSUInteger token = ss->_searchToken;
        BOOL hasItems = ([ss->_items count] > 0);
        [ss fetchResultsForPage:(hasItems ? ss->_page + 1 : 1) replace:!hasItems token:token];
    };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];

    [self updateDurationTitle];
    _searchBar.showsCancelButton = NO;
    [self loadDiscoveryWords];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    BOOL wantedDouble = [[PPPreferences sharedPreferences] isDoubleColumnForChannel:PPLayoutChannelSearch];
    if (wantedDouble != _doubleColumn) {
        _doubleColumn = wantedDouble;
        [_tableView reloadData];
    }
    [self updateLayoutForState];
    if (_state == PPSearchStateIdle) [self reloadData];
}

- (void)dealloc {
    if (_suggestTimer != nil) [_suggestTimer invalidate];
}

- (void)loadDiscoveryWords {
    __weak PPSearchViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *hot = [[PPFeedAPI sharedAPI] hotWordsWithError:NULL];
            NSString *defaultKeyword = [[PPFeedAPI sharedAPI] defaultSearchKeywordWithError:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSearchViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_hotWords = hot ?: @[];
                strongSelf->_defaultKeyword = [defaultKeyword copy];
                if ([strongSelf->_defaultKeyword length] > 0) {
                    strongSelf->_searchBar.placeholder = [NSString stringWithFormat:@"大家都在搜：%@", strongSelf->_defaultKeyword];
                }
                if (strongSelf->_state == PPSearchStateIdle) [strongSelf reloadData];
            });
        }
    });
}

- (void)loadMoreSuggestionsForKeyword:(NSString *)keyword token:(NSUInteger)token {
    __weak PPSearchViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *suggestions = [[PPFeedAPI sharedAPI] suggestionsForKeyword:keyword error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSearchViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_suggestToken) return;
                if (![[strongSelf->_searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] isEqualToString:keyword]) return;
                strongSelf->_suggestions = suggestions ?: @[];
                strongSelf->_state = PPSearchStateSuggestions;
                [strongSelf updateLayoutForState];
                [strongSelf reloadData];
            });
        }
    });
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    (void)searchBar;
    if (_suggestTimer != nil) { [_suggestTimer invalidate]; _suggestTimer = nil; }
    NSString *keyword = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    _suggestToken += 1;
    if ([keyword length] == 0) {
        _state = PPSearchStateIdle;
        _suggestions = @[];
        _activeKeyword = nil;
        [self updateLayoutForState];
        [self reloadData];
        return;
    }
    _suggestTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 target:self selector:@selector(suggestionTimerFired:) userInfo:nil repeats:NO];
}

- (void)suggestionTimerFired:(NSTimer *)timer {
    (void)timer;
    _suggestTimer = nil;
    NSString *keyword = [_searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([keyword length] == 0) return;
    NSUInteger token = _suggestToken;
    [self loadMoreSuggestionsForKeyword:keyword token:token];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    NSString *keyword = [searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([keyword length] == 0) return;
    [self searchWithKeyword:keyword];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    searchBar.text = @"";
    _state = PPSearchStateIdle;
    _activeKeyword = nil;
    _items = [[NSMutableArray alloc] init];
    [self updateLayoutForState];
    [self reloadData];
}

- (void)searchWithKeyword:(NSString *)keyword {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed length] == 0) return;
    _searchBar.text = trimmed;
    if (_suggestTimer != nil) { [_suggestTimer invalidate]; _suggestTimer = nil; }
    [self recordHistory:trimmed];
    BOOL allDigits = ([trimmed length] > 0);
    for (NSUInteger i = 0; i < [trimmed length]; i++) {
        unichar c = [trimmed characterAtIndex:i];
        if (c < '0' || c > '9') { allDigits = NO; break; }
    }
    if (allDigits) {
        long long mid = [trimmed longLongValue];
        if (mid > 0) {
            PPSpaceViewController *space = [[PPSpaceViewController alloc] initWithMid:mid];
            [self.navigationController pushViewController:space animated:YES];
            return;
        }
    }
    _activeKeyword = [trimmed copy];
    _page = 1;
    _hasMore = YES;
    _items = [[NSMutableArray alloc] init];
    _state = PPSearchStateResults;
    [self updateLayoutForState];
    [self reloadData];
    _searchToken += 1;
    [self fetchResultsForPage:1 replace:YES token:_searchToken];
}

- (void)recordHistory:(NSString *)keyword {
    [_history removeObject:keyword];
    [_history insertObject:keyword atIndex:0];
    while ([_history count] > (NSUInteger)PPSearchMaxHistory) [_history removeLastObject];
    [[NSUserDefaults standardUserDefaults] setObject:[_history copy] forKey:PPSearchHistoryKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)clearHistoryTapped {
    [_history removeAllObjects];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:PPSearchHistoryKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    if (_state == PPSearchStateIdle) [self reloadData];
    else [self searchForIdleState];
}

- (void)searchForIdleState {
    _state = PPSearchStateIdle;
    _activeKeyword = nil;
    _items = [[NSMutableArray alloc] init];
    _searchBar.text = @"";
    [self updateLayoutForState];
    [self reloadData];
}

- (void)fetchResultsForPage:(NSInteger)page replace:(BOOL)replace token:(NSUInteger)token {
    if (!replace && _searching) return;
    NSString *keyword = [_activeKeyword copy] ?: @"";
    NSInteger mode = _mode;
    NSInteger sortIndex = _sortIndex;
    NSInteger durationIndex = _durationIndex;
    _searching = YES;
    if (replace && [_items count] == 0) [_loadingOverlay showWithText:@"正在搜索..." inView:self.view]; else [_loadingOverlay hide];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    __weak PPSearchViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPSearchResult *result = nil;
            if (mode == 0) {
                NSString *order = sortIndex == 1 ? @"click" : (sortIndex == 2 ? @"pubdate" : @"");
                NSInteger duration = durationIndex; // 0 all, 1 <10m, 2 10-30m, 3 30-60m, 4 >60m
                result = [[PPFeedAPI sharedAPI] searchVideosWithKeyword:keyword page:page order:order duration:duration error:NULL];
            } else {
                result = [[PPFeedAPI sharedAPI] searchUsersWithKeyword:keyword page:page error:NULL];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSearchViewController *strongSelf = weakSelf;
                if (strongSelf == nil || token != strongSelf->_searchToken) return;
                strongSelf->_searching = NO;
                [strongSelf->_loadingOverlay hide];
                if (result.apiCode == 0) {
                    if (replace) [strongSelf->_items setArray:result.items ?: @[]];
                    else [strongSelf->_items addObjectsFromArray:result.items ?: @[]];
                    strongSelf->_page = page;
                    strongSelf->_hasMore = ([result.items count] >= 20);
                } else {
                    if (replace) [strongSelf->_items removeAllObjects];
                    strongSelf->_hasMore = NO;
                }
                [strongSelf reloadData];
                if (result.apiCode != 0) {
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"搜索失败，点击重试"];
                } else if (strongSelf->_hasMore) {
                    [strongSelf->_stateFooter setState:PPStateFooterIdle text:@"点击加载更多"];
                } else {
                    [strongSelf->_stateFooter setState:PPStateFooterNoMore text:@"没有更多结果"];
                }
            });
        }
    });
}

- (void)modeChanged:(UISegmentedControl *)sender {
    _mode = sender.selectedSegmentIndex;
    _durationButton.hidden = (_mode != 0);
    UIButton *sortBtn = (UIButton *)[_controls viewWithTag:1001];
    sortBtn.hidden = (_mode != 0);
    if (_state == PPSearchStateResults && [_activeKeyword length] > 0) {
        _page = 1;
        _hasMore = YES;
        _items = [[NSMutableArray alloc] init];
        _searchToken += 1;
        [self reloadData];
        [self fetchResultsForPage:1 replace:YES token:_searchToken];
    }
}

- (void)sortButtonTapped:(id)sender {
    (void)sender;
    // Cycle 综合 -> 最多播放 -> 最新 and re-query.
    _sortIndex = (_sortIndex + 1) % 3;
    UIButton *b = (UIButton *)sender;
    [b setTitle:(_sortIndex == 0 ? @"综合 ▾" : (_sortIndex == 1 ? @"最多播放 ▾" : @"最新 ▾")) forState:UIControlStateNormal];
    if (_state == PPSearchStateResults && _mode == 0 && [_activeKeyword length] > 0) {
        _page = 1;
        _hasMore = YES;
        _items = [[NSMutableArray alloc] init];
        _searchToken += 1;
        [self reloadData];
        [self fetchResultsForPage:1 replace:YES token:_searchToken];
    }
}

- (void)sortChanged:(UISegmentedControl *)sender {
    _sortIndex = sender.selectedSegmentIndex;
    if (_state == PPSearchStateResults && _mode == 0 && [_activeKeyword length] > 0) {
        _page = 1;
        _hasMore = YES;
        _items = [[NSMutableArray alloc] init];
        _searchToken += 1;
        [self reloadData];
        [self fetchResultsForPage:1 replace:YES token:_searchToken];
    }
}

- (void)updateDurationTitle {
    NSArray *titles = @[@"时长：全部 ▾", @"时长：10分内 ▾", @"时长：10-30分 ▾", @"时长：30-60分 ▾", @"时长：60分+ ▾"];
    NSInteger index = MAX(0, MIN(_durationIndex, (NSInteger)[titles count] - 1));
    [_durationButton setTitle:[titles objectAtIndex:index] forState:UIControlStateNormal];
}

- (void)durationTapped {
    _durationIndex = (_durationIndex + 1) % 5;
    [self updateDurationTitle];
    if (_state == PPSearchStateResults && _mode == 0 && [_activeKeyword length] > 0) {
        _page = 1;
        _hasMore = YES;
        _items = [[NSMutableArray alloc] init];
        _searchToken += 1;
        [self reloadData];
        [self fetchResultsForPage:1 replace:YES token:_searchToken];
    }
}

- (void)updateLayoutForState {
    BOOL results = (_state == PPSearchStateResults);
    _controls.hidden = !results;
    CGRect bounds = self.view.bounds;
    _tableView.frame = CGRectMake(0.0, results ? 86.0 : 44.0, bounds.size.width, bounds.size.height - (results ? 86.0 : 44.0));
    if (results) {
        UIButton *sortBtn = (UIButton *)[_controls viewWithTag:1001];
        sortBtn.hidden = (_mode != 0);
        _durationButton.hidden = (_mode != 0);
    }
    _tableView.backgroundColor = (results && _mode == 0 && _doubleColumn) ? [PPTheme groupBackground] : [PPTheme pageBackground];
    if (!results) { [_loadingOverlay hide]; [_stateFooter setState:PPStateFooterIdle text:@""]; }
}

- (BOOL)isHotSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return NO;
    if ([_history count] > 0) return section == 1;
    return section == 0;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (_state == PPSearchStateIdle) {
        NSInteger count = 0;
        if ([_history count] > 0) count++;
        if ([_hotWords count] > 0) count++;
        return count;
    }
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_state == PPSearchStateIdle) {
        return (NSInteger)([self isHotSection:section] ? [_hotWords count] : [_history count]);
    }
    if (_state == PPSearchStateSuggestions) return (NSInteger)[_suggestions count];
    if (_mode == 1) return (NSInteger)[_items count];
    if (_doubleColumn) return (NSInteger)(([_items count] + 1) / 2);
    return (NSInteger)[_items count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return nil;
    return [self isHotSection:section] ? @"B站热搜" : @"搜索历史";
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return nil;
    BOOL isHistory = ![self isHotSection:section];
    if (!isHistory || [_history count] == 0) return nil;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, tableView.bounds.size.width, 28.0)];
    header.backgroundColor = [PPTheme groupBackground];
    UILabel *label = [PPTheme labelWithFrame:CGRectMake(12.0, 0.0, 200.0, 28.0) font:[PPTheme fontOfSize:12.5] color:[PPTheme secondaryTextColor]];
    label.text = @"搜索历史";
    [header addSubview:label];
    UIButton *clear = [UIButton buttonWithType:UIButtonTypeCustom];
    clear.frame = CGRectMake(tableView.bounds.size.width - 64.0, 0.0, 56.0, 28.0);
    clear.titleLabel.font = [PPTheme fontOfSize:12.0];
    [clear setTitle:@"清空" forState:UIControlStateNormal];
    [clear setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
    [clear addTarget:self action:@selector(clearHistoryTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:clear];
    return header;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return 0.0;
    if (![self isHotSection:section] && [_history count] > 0) return 28.0;
    return 22.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_state == PPSearchStateIdle || _state == PPSearchStateSuggestions) return 40.0;
    if (_mode == 1) return 64.0;
    return _doubleColumn ? 156.0 : 88.0;
}

- (UITableViewCell *)keywordCellInTable:(UITableView *)tableView indexPath:(NSIndexPath *)indexPath text:(NSString *)text {
    static NSString *identifier = @"PPKeywordCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    cell.backgroundColor = [PPTheme pageBackground];
    cell.textLabel.text = text;
    cell.textLabel.font = [PPTheme fontOfSize:13.5];
    cell.textLabel.textColor = [PPTheme textColor];
    cell.accessoryType = UITableViewCellAccessoryNone;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_state == PPSearchStateIdle) {
        NSString *word = [self isHotSection:indexPath.section] ? [_hotWords objectAtIndex:indexPath.row] : [_history objectAtIndex:indexPath.row];
        return [self keywordCellInTable:tableView indexPath:indexPath text:word];
    }
    if (_state == PPSearchStateSuggestions) {
        NSString *word = [_suggestions objectAtIndex:indexPath.row];
        return [self keywordCellInTable:tableView indexPath:indexPath text:word];
    }
    if (_mode == 1) {
        static NSString *identifier = @"PPSearchUserCell";
        PPSearchUserCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (cell == nil) cell = [[PPSearchUserCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        [cell configureWithUser:[_items objectAtIndex:indexPath.row]];
        return cell;
    }
    if (_doubleColumn) {
        static NSString *identifier = @"PPSearchGridCell";
        PPVideoGridCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
        if (cell == nil) cell = [[PPVideoGridCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        NSInteger leftIndex = indexPath.row * 2;
        PPFeedVideoItem *left = leftIndex < (NSInteger)[_items count] ? [_items objectAtIndex:leftIndex] : nil;
        PPFeedVideoItem *right = leftIndex + 1 < (NSInteger)[_items count] ? [_items objectAtIndex:leftIndex + 1] : nil;
        [cell configureWithLeftItem:left rightItem:right];
        __weak PPSearchViewController *weakSelf = self;
        cell.onSelectItem = ^(PPFeedVideoItem *item) {
            PPSearchViewController *strongSelf = weakSelf;
            if (strongSelf != nil && [item.bvid length] > 0) {
                [strongSelf.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:item.bvid] animated:YES];
            }
        };
        return cell;
    }
    static NSString *identifier = @"PPSearchRowCell";
    PPVideoRowCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    [cell configureWithItem:[_items objectAtIndex:indexPath.row]];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (_state == PPSearchStateIdle) {
        NSString *word = [self isHotSection:indexPath.section] ? [_hotWords objectAtIndex:indexPath.row] : [_history objectAtIndex:indexPath.row];
        [self searchWithKeyword:word];
        return;
    }
    if (_state == PPSearchStateSuggestions) {
        [self searchWithKeyword:[_suggestions objectAtIndex:indexPath.row]];
        return;
    }
    if (_mode == 1) {
        PPSearchUserItem *user = [_items objectAtIndex:indexPath.row];
        if (user.mid > 0) [self.navigationController pushViewController:[[PPSpaceViewController alloc] initWithMid:user.mid] animated:YES];
        return;
    }
    if (_doubleColumn) return;
    PPFeedVideoItem *item = [_items objectAtIndex:indexPath.row];
    if ([item.bvid length] > 0) {
        [self.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:item.bvid] animated:YES];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return (_state == PPSearchStateIdle && ![self isHotSection:indexPath.section]);
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewCellEditingStyleDelete;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete || _state != PPSearchStateIdle || [self isHotSection:indexPath.section]) return;
    if (indexPath.row >= (NSInteger)[_history count]) return;
    [_history removeObjectAtIndex:indexPath.row];
    [[NSUserDefaults standardUserDefaults] setObject:[_history copy] forKey:PPSearchHistoryKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self reloadData];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (scrollView == _tableView) [_searchBar resignFirstResponder];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (scrollView != _tableView || _state != PPSearchStateResults || _searching || !_hasMore) return;
    if (scrollView.contentOffset.y + scrollView.bounds.size.height > scrollView.contentSize.height - 220.0) {
        UISearchBar *bar = _searchBar;
        (void)bar;
        NSString *keyword = _activeKeyword;
        (void)keyword;
        _searchToken += 1;
        [self fetchResultsForPage:_page + 1 replace:NO token:_searchToken];
    }
}

- (void)reloadData {
    [_tableView reloadData];
    NSInteger rows = 0;
    for (NSInteger section = 0; section < [self numberOfSectionsInTableView:_tableView]; section++) {
        rows += [self tableView:_tableView numberOfRowsInSection:section];
    }
    BOOL empty = (rows == 0);
    _emptyLabel.hidden = !empty;
    if (empty) {
        if (_state == PPSearchStateIdle) _emptyLabel.text = @"暂无搜索历史\n下拉热搜尚未加载或网络不可用";
        else if (_state == PPSearchStateSuggestions) _emptyLabel.text = @"暂无搜索建议";
        else _emptyLabel.text = @"暂无结果或请求失败\n请检查网络后重试";
    }
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
}

@end
