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
#import "PPVideoAccelCache.h"
#import "PPImageView.h"
#import "PPPreferences.h"
#import "PPHotSearchRankViewController.h"

static NSString * const PPSearchHistoryKey = @"PPSearchHistory";
static const NSInteger PPSearchMaxHistory = 20;
static const NSInteger PPSearchHotTopCount = 10;
static const NSInteger PPSearchDiscoverColumns = 2;

typedef NS_ENUM(NSInteger, PPSearchState) {
    PPSearchStateIdle = 0,
    PPSearchStateSuggestions = 1,
    PPSearchStateResults = 2
};

// Landing-page section kinds (v1.2.1): 历史 -> 搜索发现 -> 热搜前10 + 完整榜单.
typedef NS_ENUM(NSInteger, PPSearchIdleSection) {
    PPSearchIdleSectionNone = -1,
    PPSearchIdleSectionHistory = 0,
    PPSearchIdleSectionDiscover = 1,
    PPSearchIdleSectionHot = 2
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

// v1.2.1: a compact 2-column text-tag row for 搜索发现. Buttons are 44 pt tall
// and have a clear background (lightweight text tags, no rounded/offscreen layers).
@interface PPSearchDiscoverCell : UITableViewCell
@property (nonatomic, copy) void (^onSelectWord)(NSString *keyword);
- (void)configureWithLeftWord:(PPFeedDiscoverWord *)left rightWord:(PPFeedDiscoverWord *)right;
@end

@implementation PPSearchDiscoverCell {
    UIButton *_leftButton;
    UIButton *_rightButton;
    PPFeedDiscoverWord *_leftWord;
    PPFeedDiscoverWord *_rightWord;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme pageBackground];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        CGFloat half = 160.0;
        _leftButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _leftButton.frame = CGRectMake(28.0, 0.0, half - 36.0, 44.0);
        _rightButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _rightButton.frame = CGRectMake(half + 20.0, 0.0, half - 36.0, 44.0);
        for (UIButton *b in @[_leftButton, _rightButton]) {
            b.backgroundColor = [UIColor clearColor];
            b.titleLabel.font = [PPTheme fontOfSize:13.0];
            b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            [b setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
            [b addTarget:self action:@selector(wordTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self.contentView addSubview:b];
        }
    }
    return self;
}

- (void)configureWithLeftWord:(PPFeedDiscoverWord *)left rightWord:(PPFeedDiscoverWord *)right {
    _leftWord = left;
    _rightWord = right;
    _leftButton.hidden = (left == nil);
    _rightButton.hidden = (right == nil);
    if (left != nil) {
        NSString *t = left.showName.length > 0 ? left.showName : left.keyword;
        [_leftButton setTitle:t forState:UIControlStateNormal];
    }
    if (right != nil) {
        NSString *t = right.showName.length > 0 ? right.showName : right.keyword;
        [_rightButton setTitle:t forState:UIControlStateNormal];
    }
}

- (void)wordTapped:(UIButton *)sender {
    PPFeedDiscoverWord *word = (sender == _leftButton) ? _leftWord : _rightWord;
    if (word != nil && [word.keyword length] > 0 && self.onSelectWord != nil) self.onSelectWord(word.keyword);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onSelectWord = nil;
}
@end

@interface PPSearchViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate, UIScrollViewDelegate> {
    UISearchBar *_searchBar;
    UIButton *_searchButton;
    UIView *_controls;
    UISegmentedControl *_modeControl;
    UIButton *_durationButton;
    UITableView *_tableView;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_items;
    NSArray *_suggestions;
    NSArray *_hotWords;        // PPFeedHotWord, top 10
    NSArray *_discoverWords;   // PPFeedDiscoverWord
    NSMutableArray *_history;
    PPSearchState _state;
    NSInteger _mode;
    NSString *_activeKeyword;
    NSString *_defaultKeyword;
    NSString *_defaultQueryKeyword;
    NSTimer *_suggestTimer;
    BOOL _searching;
    BOOL _hasMore;
    NSInteger _page;
    NSInteger _sortIndex;
    NSInteger _durationIndex;
    NSUInteger _searchToken;
    NSUInteger _suggestToken;
    BOOL _doubleColumn;
    NSInteger _discoverRequestCount;
    NSInteger _discoverRefreshCount;
}
@end

@implementation PPSearchViewController

- (NSInteger)resultCount { return _state == PPSearchStateResults ? (NSInteger)[_items count] : 0; }
- (NSString *)activeKeyword { return _activeKeyword; }
- (NSString *)defaultKeyword { return _defaultKeyword ?: @""; }
- (NSString *)defaultQueryKeyword { return _defaultQueryKeyword ?: @""; }
- (NSInteger)hotWordCount { return _state == PPSearchStateIdle ? (NSInteger)[_hotWords count] : 0; }
- (NSInteger)discoverWordCount { return _state == PPSearchStateIdle ? (NSInteger)[_discoverWords count] : 0; }
- (NSInteger)discoverRequestCount { return _discoverRequestCount; }
- (NSInteger)discoverRefreshCount { return _discoverRefreshCount; }
- (NSArray *)displayedHotWords { return _hotWords ?: @[]; }
- (NSArray *)displayedDiscoverWords { return _discoverWords ?: @[]; }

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
    _discoverWords = @[];
    _history = [[self loadHistoryArray] mutableCopy];
    _state = PPSearchStateIdle;
    _mode = 0;
    _hasMore = NO;
    _doubleColumn = [[PPPreferences sharedPreferences] isDoubleColumnForChannel:PPLayoutChannelSearch];

    _searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0.0, 0.0, width - 58.0, 44.0)];
    _searchBar.delegate = self;
    _searchBar.placeholder = @"搜索视频 / UP主 / UID";
    _searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_searchBar];
    // v1.2.1: explicit 搜索 button beside the search bar (>= 44x44 pt). When
    // the field is empty it submits the "大家都在搜" default word.
    _searchButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _searchButton.frame = CGRectMake(width - 58.0, 0.0, 58.0, 44.0);
    _searchButton.backgroundColor = [UIColor clearColor];
    _searchButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [_searchButton setTitle:@"搜索" forState:UIControlStateNormal];
    [_searchButton setTitleColor:[PPTheme pinkColor] forState:UIControlStateNormal];
    _searchButton.titleLabel.font = [PPTheme boldFontOfSize:13.5];
    [_searchButton addTarget:self action:@selector(searchButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_searchButton];
    // Keyboard return key stays enabled even with an empty field (iOS 6
    // UISearchBar lacks the property; its internal text field exposes it).
    [self setReturnKeyAlwaysEnabledInView:_searchBar];

    _controls = [[UIView alloc] initWithFrame:CGRectMake(0.0, 44.0, width, 42.0)];
    _controls.backgroundColor = [PPTheme pageBackground];
    _controls.hidden = YES;
    [self.view addSubview:_controls];
    _modeControl = [[UISegmentedControl alloc] initWithItems:@[@"视频", @"用户"]];
    _modeControl.frame = CGRectMake(8.0, 5.0, 92.0, 32.0);
    _modeControl.selectedSegmentIndex = 0;
    _modeControl.tintColor = [PPTheme pinkColor];
    [_modeControl addTarget:self action:@selector(modeChanged:) forControlEvents:UIControlEventValueChanged];
    [_controls addSubview:_modeControl];
    _durationButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _durationButton.frame = CGRectMake(width - 108.0, 5.0, 100.0, 36.0);
    _durationButton.titleLabel.font = [PPTheme fontOfSize:11.5];
    _durationButton.backgroundColor = [PPTheme groupBackground];
    _durationButton.layer.cornerRadius = 16.0;
    [_durationButton setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
    [_durationButton addTarget:self action:@selector(durationTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controls addSubview:_durationButton];
    UIButton *sortButton = [UIButton buttonWithType:UIButtonTypeCustom];
    sortButton.tag = 1001;
    sortButton.frame = CGRectMake(width - 108.0 - 62.0, 5.0, 58.0, 36.0);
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
    // v1.2.1: keep the last row / 完整榜单 entry clear of the tab bar.
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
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
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];

    [self updateDurationTitle];
    _searchBar.showsCancelButton = NO;
    [self loadDiscoveryWords];
}

// Finds the internal UITextField of UISearchBar and disables automatic return
// key enabling so the keyboard's 搜索 key is tappable with an empty field.
- (void)setReturnKeyAlwaysEnabledInView:(UIView *)view {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[UITextField class]]) {
            ((UITextField *)sub).enablesReturnKeyAutomatically = NO;
        } else if ([sub isKindOfClass:[UISearchBar class]]) {
            if ([sub respondsToSelector:NSSelectorFromString(@"setEnablesReturnKeyAutomatically:")]) {
                [sub setValue:@NO forKey:@"enablesReturnKeyAutomatically"];
            }
        }
        [self setReturnKeyAlwaysEnabledInView:sub];
    }
}

- (void)searchButtonTapped:(id)sender { (void)sender; [self submitSearchFromBar]; }

// v1.2.1: both the right-hand 搜索 button and the keyboard 搜索 key go through
// here. Empty / whitespace-only input falls back to the real default keyword
// (name), then to the display hint (show_name), then to the first landing word.
- (void)submitSearchFromBar {
    NSString *keyword = [_searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([keyword length] == 0) keyword = _defaultQueryKeyword;
    if ([keyword length] == 0) keyword = _defaultKeyword;
    if ([keyword length] == 0 && [_hotWords count] > 0) keyword = [(PPFeedHotWord *)[_hotWords objectAtIndex:0] keyword];
    if ([keyword length] == 0 && [_discoverWords count] > 0) keyword = [(PPFeedDiscoverWord *)[_discoverWords objectAtIndex:0] keyword];
    keyword = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([keyword length] == 0) return;
    [_searchBar resignFirstResponder];
    if (_state == PPSearchStateIdle || _state == PPSearchStateSuggestions) {
        [self searchWithKeyword:keyword];
    } else {
        [self searchWithKeyword:keyword];
    }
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
            NSString *display = [[PPFeedAPI sharedAPI] defaultSearchKeywordWithError:NULL];
            NSString *query = [[PPFeedAPI sharedAPI] defaultSearchQueryKeywordWithError:NULL];
            if ([query length] == 0) query = display;
            NSArray *hot = [[PPFeedAPI sharedAPI] hotSearchWordsWithLimit:PPSearchHotTopCount includeTop:NO error:NULL];
            NSArray *discover = [[PPFeedAPI sharedAPI] discoverWordsWithError:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSearchViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_defaultKeyword = [display copy] ?: @"";
                strongSelf->_defaultQueryKeyword = [query copy] ?: @"";
                if ([display length] > 0) {
                    strongSelf->_searchBar.placeholder = [NSString stringWithFormat:@"大家都在搜：%@", display];
                }
                if ([hot isKindOfClass:[NSArray class]]) {
                    strongSelf->_hotWords = ([hot count] > PPSearchHotTopCount) ? [hot subarrayWithRange:NSMakeRange(0, PPSearchHotTopCount)] : [hot copy];
                }
                if ([discover isKindOfClass:[NSArray class]] && [discover count] > 0) {
                    strongSelf->_discoverWords = [discover copy];
                    strongSelf->_discoverRequestCount += 1;
                }
                if (strongSelf->_state == PPSearchStateIdle) [strongSelf reloadData];
            });
        }
    });
}

- (BOOL)sameSequence:(NSArray *)oldWords asNew:(NSArray *)newWords {
    if ([oldWords count] != [newWords count]) return NO;
    for (NSUInteger i = 0; i < [newWords count]; i++) {
        NSString *a = [(PPFeedDiscoverWord *)[oldWords objectAtIndex:i] keyword];
        NSString *b = [(PPFeedDiscoverWord *)[newWords objectAtIndex:i] keyword];
        if (![a isEqualToString:b]) return NO;
    }
    return YES;
}

// v1.2.1: 换一换 — fetch app.bilibili.com/x/v2/search/recommend again. If the
// server returns the same order twice, rotate by half so the grid visibly changes.
- (void)refreshDiscover {
    _discoverRequestCount += 1;
    __weak PPSearchViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *words = [[PPFeedAPI sharedAPI] discoverWordsWithError:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSearchViewController *ss = weakSelf;
                if (ss == nil) return;
                if (![words isKindOfClass:[NSArray class]] || [words count] == 0) return;
                NSArray *next = words;
                if ([ss sameSequence:ss->_discoverWords asNew:words] && [words count] > 1) {
                    NSUInteger n = [words count];
                    NSUInteger half = n / 2;
                    NSMutableArray *rot = [NSMutableArray arrayWithArray:[words subarrayWithRange:NSMakeRange(half, n - half)]];
                    [rot addObjectsFromArray:[words subarrayWithRange:NSMakeRange(0, half)]];
                    next = [rot copy];
                }
                ss->_discoverWords = [next copy];
                ss->_discoverRefreshCount += 1;
                if (ss->_state == PPSearchStateIdle) [ss reloadData];
            });
        }
    });
}

- (void)refreshDiscoverTapped:(id)sender { (void)sender; [self refreshDiscover]; }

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
    // v1.2.1: empty field + keyboard 搜索 key submits the default word.
    [self submitSearchFromBar];
    (void)searchBar;
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    searchBar.text = @"";
    [self searchForIdleState];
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
                NSInteger pcount = MIN((NSInteger)[strongSelf->_items count], 8);
                for (NSInteger pi = 0; pi < pcount; pi++) {
                    PPFeedVideoItem *pitem = [strongSelf->_items objectAtIndex:pi];
                    if ([pitem.pic length] > 0) {
                        [[PPImageCache sharedCache] prefetchImageURLString:pitem.pic
                            width:(strongSelf->_doubleColumn ? 300 : 240)
                           height:(strongSelf->_doubleColumn ? 188 : 150)];
                    }
                }
                if (result.apiCode != 0) {
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"搜索失败，点击重试"];
                } else if (strongSelf->_hasMore) {
                    [strongSelf->_stateFooter setState:PPStateFooterIdle text:@"点击加载更多"];
                } else if ([strongSelf->_items count] > 0) {
                    [strongSelf->_stateFooter setState:PPStateFooterNoMore text:@"没有更多结果"];
                } else {
                    [strongSelf->_stateFooter setState:PPStateFooterNoMore text:@"没有找到相关结果"];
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
    if (!results) {
        [_loadingOverlay hide];
        // v1.2.1 (bug 7): the pagination footer only belongs to the results
        // list. On the search landing page (idle) and suggestion list it is
        // detached, so the bogus "加载失败，点击重试" footer can never appear
        // under the hot-search block.
        _tableView.tableFooterView = nil;
    } else {
        _tableView.tableFooterView = _stateFooter;
    }
}

#pragma mark - v1.2.1 landing sections

- (PPSearchIdleSection)idleSectionKindAtIndex:(NSInteger)section {
    if (_state != PPSearchStateIdle) return PPSearchIdleSectionNone;
    NSInteger index = section;
    if ([_history count] > 0) {
        if (index == 0) return PPSearchIdleSectionHistory;
        index -= 1;
    }
    if ([_discoverWords count] > 0) {
        if (index == 0) return PPSearchIdleSectionDiscover;
        index -= 1;
    }
    if ([_hotWords count] > 0) {
        if (index == 0) return PPSearchIdleSectionHot;
    }
    return PPSearchIdleSectionNone;
}

- (void)openHotRank {
    PPHotSearchRankViewController *rank = [[PPHotSearchRankViewController alloc] init];
    __weak PPSearchViewController *weakSelf = self;
    rank.onSelectKeyword = ^(NSString *keyword) { [weakSelf searchWithKeyword:keyword]; };
    [self.navigationController pushViewController:rank animated:YES];
}

- (void)openHotRankTapped:(id)sender { (void)sender; [self openHotRank]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (_state == PPSearchStateIdle) {
        NSInteger count = 0;
        if ([_history count] > 0) count++;
        if ([_discoverWords count] > 0) count++;
        if ([_hotWords count] > 0) count++;
        return count;
    }
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (_state == PPSearchStateIdle) {
        PPSearchIdleSection kind = [self idleSectionKindAtIndex:section];
        if (kind == PPSearchIdleSectionHistory) return (NSInteger)[_history count];
        if (kind == PPSearchIdleSectionDiscover) {
            NSInteger n = (NSInteger)[_discoverWords count];
            return (n + PPSearchDiscoverColumns - 1) / PPSearchDiscoverColumns;
        }
        if (kind == PPSearchIdleSectionHot) return (NSInteger)[_hotWords count] + 1; // 10 words + 完整榜单 entry
        return 0;
    }
    if (_state == PPSearchStateSuggestions) return (NSInteger)[_suggestions count];
    if (_mode == 1) return (NSInteger)[_items count];
    if (_doubleColumn) return (NSInteger)(([_items count] + 1) / 2);
    return (NSInteger)[_items count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView; (void)section;
    // v1.2.1: landing headers are custom views (44 pt rows with accessible buttons).
    return nil;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return nil;
    PPSearchIdleSection kind = [self idleSectionKindAtIndex:section];
    CGFloat width = tableView.bounds.size.width;
    if (kind == PPSearchIdleSectionHistory) {
        UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
        header.backgroundColor = [PPTheme pageBackground];
        UILabel *label = [PPTheme labelWithFrame:CGRectMake(12.0, 0.0, 180.0, 44.0) font:[PPTheme boldFontOfSize:13.0] color:[PPTheme textColor]];
        label.text = @"搜索历史";
        [header addSubview:label];
        UIButton *clear = [PPTheme buttonWithFrame:CGRectMake(width - 72.0, 0.0, 64.0, 44.0) title:@"清空" action:@selector(clearHistoryTapped) target:self];
        [clear setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
        clear.titleLabel.font = [PPTheme fontOfSize:12.5];
        [header addSubview:clear];
        return header;
    }
    if (kind == PPSearchIdleSectionDiscover) {
        UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
        header.backgroundColor = [PPTheme pageBackground];
        UILabel *label = [PPTheme labelWithFrame:CGRectMake(12.0, 0.0, 180.0, 44.0) font:[PPTheme boldFontOfSize:13.0] color:[PPTheme textColor]];
        label.text = @"搜索发现";
        [header addSubview:label];
        UIButton *refresh = [PPTheme buttonWithFrame:CGRectMake(width - 90.0, 0.0, 84.0, 44.0) title:@"换一换" action:@selector(refreshDiscoverTapped:) target:self];
        [refresh setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
        refresh.titleLabel.font = [PPTheme fontOfSize:12.5];
        [header addSubview:refresh];
        return header;
    }
    if (kind == PPSearchIdleSectionHot) {
        UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 30.0)];
        header.backgroundColor = [PPTheme pageBackground];
        UILabel *label = [PPTheme labelWithFrame:CGRectMake(12.0, 0.0, 180.0, 30.0) font:[PPTheme boldFontOfSize:13.0] color:[PPTheme textColor]];
        label.text = @"B站热搜";
        [header addSubview:label];
        return header;
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return 0.0;
    PPSearchIdleSection kind = [self idleSectionKindAtIndex:section];
    if (kind == PPSearchIdleSectionHistory) return 44.0;
    if (kind == PPSearchIdleSectionDiscover) return 44.0;
    if (kind == PPSearchIdleSectionHot) return 30.0;
    return 0.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return 0.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_state == PPSearchStateIdle) {
        PPSearchIdleSection kind = [self idleSectionKindAtIndex:indexPath.section];
        if (kind == PPSearchIdleSectionHistory) return 44.0;
        if (kind == PPSearchIdleSectionDiscover) return 44.0;
        if (kind == PPSearchIdleSectionHot) return 44.0;
        return 44.0;
    }
    if (_state == PPSearchStateSuggestions) return 40.0;
    if (_mode == 1) return 64.0;
    return _doubleColumn ? 156.0 : 88.0;
}

- (UITableViewCell *)keywordCellInTable:(UITableView *)tableView indexPath:(NSIndexPath *)indexPath text:(NSString *)text {
    (void)indexPath;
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
        PPSearchIdleSection kind = [self idleSectionKindAtIndex:indexPath.section];
        if (kind == PPSearchIdleSectionHistory) {
            return [self keywordCellInTable:tableView indexPath:indexPath text:[_history objectAtIndex:indexPath.row]];
        }
        if (kind == PPSearchIdleSectionDiscover) {
            static NSString *identifier = @"PPDiscoverWordsCell";
            PPSearchDiscoverCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
            if (cell == nil) cell = [[PPSearchDiscoverCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
            NSInteger leftIndex = indexPath.row * PPSearchDiscoverColumns;
            NSInteger rightIndex = leftIndex + 1;
            PPFeedDiscoverWord *left = leftIndex < (NSInteger)[_discoverWords count] ? [_discoverWords objectAtIndex:leftIndex] : nil;
            PPFeedDiscoverWord *right = rightIndex < (NSInteger)[_discoverWords count] ? [_discoverWords objectAtIndex:rightIndex] : nil;
            [cell configureWithLeftWord:left rightWord:right];
            __weak PPSearchViewController *weakSelf = self;
            cell.onSelectWord = ^(NSString *keyword) {
                PPSearchViewController *ss = weakSelf;
                if (ss != nil) [ss searchWithKeyword:keyword];
            };
            return cell;
        }
        if (kind == PPSearchIdleSectionHot) {
            if (indexPath.row < (NSInteger)[_hotWords count]) {
                static NSString *identifier = @"PPHotWordCell";
                PPHotWordCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
                if (cell == nil) cell = [[PPHotWordCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
                [cell configureWithHotWord:[_hotWords objectAtIndex:indexPath.row] displayRank:indexPath.row + 1];
                return cell;
            }
            // Bottom entry row: 完整榜单 › (real 44 pt button).
            static NSString *entryId = @"PPHotRankEntryCell";
            UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:entryId];
            if (cell == nil) {
                cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:entryId];
                cell.backgroundColor = [PPTheme pageBackground];
                cell.selectionStyle = UITableViewCellSelectionStyleNone;
                UIButton *entry = [UIButton buttonWithType:UIButtonTypeCustom];
                entry.tag = 7788;
                entry.frame = CGRectMake(0.0, 0.0, tableView.bounds.size.width, 44.0);
                entry.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                entry.backgroundColor = [UIColor clearColor];
                [entry setTitle:@"完整榜单 ›" forState:UIControlStateNormal];
                [entry setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
                entry.titleLabel.font = [PPTheme fontOfSize:13.0];
                [entry addTarget:self action:@selector(openHotRankTapped:) forControlEvents:UIControlEventTouchUpInside];
                [cell.contentView addSubview:entry];
            }
            return cell;
        }
        return [self keywordCellInTable:tableView indexPath:indexPath text:@""];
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
                [strongSelf.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid] animated:YES];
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
        PPSearchIdleSection kind = [self idleSectionKindAtIndex:indexPath.section];
        if (kind == PPSearchIdleSectionHistory) {
            [self searchWithKeyword:[_history objectAtIndex:indexPath.row]];
        } else if (kind == PPSearchIdleSectionHot) {
            if (indexPath.row < (NSInteger)[_hotWords count]) {
                PPFeedHotWord *word = [_hotWords objectAtIndex:indexPath.row];
                [self searchWithKeyword:word.keyword];
            }
        }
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
        [self.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid] animated:YES];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_state != PPSearchStateIdle) return NO;
    return [self idleSectionKindAtIndex:indexPath.section] == PPSearchIdleSectionHistory;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewCellEditingStyleDelete;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete || _state != PPSearchStateIdle || [self idleSectionKindAtIndex:indexPath.section] != PPSearchIdleSectionHistory) return;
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
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
}

@end
