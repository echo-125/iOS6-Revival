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

// v1.3.2 search landing visual system (pure Frame; rounded shapes are PNGs).
static const CGFloat PPSearchTopBarHeight = 48.0;
static const CGFloat PPSearchCardInset = 12.0;
static const CGFloat PPSearchCardGap = 10.0;
static const CGFloat PPSearchSectionHeaderHeight = 54.0; // 10 pt gap + 44 pt title row
static const NSInteger PPSearchHistoryDisplayMax = 10;
static const NSInteger PPSearchHistoryMaxLines = 3;
static const CGFloat PPSearchHistorySlotHeight = 44.0; // every tag keeps a 44 pt touch row
static const CGFloat PPSearchHistoryPillHeight = 30.0; // visible capsule inside that row
static const CGFloat PPSearchHistoryPillGap = 8.0;
static const CGFloat PPSearchHistoryPad = 12.0;

static UIColor *PPSearchHex(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

// 1 physical pixel on the Retina display (0.5 pt @2x); falls back to 1 pt on 1x.
static CGFloat PPSearchHairline(void) {
    CGFloat scale = [[UIScreen mainScreen] scale];
    return scale > 1.0 ? 1.0 / scale : 1.0;
}

static UIImage *PPSearchStretchable(NSString *name, UIEdgeInsets caps) {
    UIImage *img = [UIImage imageNamed:name];
    return img != nil ? [img resizableImageWithCapInsets:caps] : nil;
}

// Flow layout for search-history pills. Returns how many tags fit in at most
// three 44 pt rows (10 tags max); writes the visible capsule frames (relative to
// the inner content area) and, optionally, the row count.
static NSInteger PPSearchHistoryLayout(NSArray *words, CGFloat contentWidth, CGRect *outFrames, NSInteger maxCount, NSInteger *outRows) {
    UIFont *font = [UIFont systemFontOfSize:13.0];
    CGFloat x = 0.0;
    NSInteger row = 0;
    NSInteger shown = 0;
    NSInteger usedRows = 1;
    NSInteger limit = MIN((NSInteger)[words count], maxCount);
    for (NSInteger i = 0; i < limit; i++) {
        id raw = [words objectAtIndex:i];
        if (![raw isKindOfClass:[NSString class]] || [(NSString *)raw length] == 0) continue;
        NSString *text = (NSString *)raw;
        CGSize sz = [text sizeWithFont:font
                     constrainedToSize:CGSizeMake(MAX(10.0, contentWidth - 24.0), PPSearchHistoryPillHeight)
                         lineBreakMode:NSLineBreakByTruncatingTail];
        CGFloat pillW = MIN(contentWidth, MAX(44.0, ceil(sz.width) + 24.0));
        if (x > 0.0 && x + pillW > contentWidth + 0.5) {
            row += 1;
            x = 0.0;
        }
        if (row >= PPSearchHistoryMaxLines) break;
        if (outFrames != NULL) {
            outFrames[shown] = CGRectMake(x,
                                          row * PPSearchHistorySlotHeight + (PPSearchHistorySlotHeight - PPSearchHistoryPillHeight) / 2.0,
                                          pillW, PPSearchHistoryPillHeight);
        }
        x += pillW + PPSearchHistoryPillGap;
        shown += 1;
        usedRows = row + 1;
    }
    if (outRows != NULL) *outRows = (shown > 0) ? usedRows : 1;
    return shown;
}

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

// v1.3.2: 搜索发现 — a compact 2-column grid inside the white section card.
// Each word is a real 44 pt UIButton whose soft rounded background is a
// pre-rendered stretchable PNG (no layer cornerRadius / masksToBounds).
@interface PPSearchDiscoverCell : UITableViewCell
@property (nonatomic, copy) void (^onSelectWord)(NSString *keyword);
- (void)configureWithLeftWord:(PPFeedDiscoverWord *)left rightWord:(PPFeedDiscoverWord *)right;
@end

@implementation PPSearchDiscoverCell {
    UIView *_cardView;
    UIView *_borderLeft;
    UIView *_borderRight;
    UIView *_borderBottom;
    UIButton *_leftButton;
    UIButton *_rightButton;
    PPFeedDiscoverWord *_leftWord;
    PPFeedDiscoverWord *_rightWord;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = [UIColor whiteColor];
        [self.contentView addSubview:_cardView];
        _leftButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _rightButton = [UIButton buttonWithType:UIButtonTypeCustom];
        UIImage *normalBg = PPSearchStretchable(@"search_discover_bg", UIEdgeInsetsMake(0.0, 12.0, 0.0, 12.0));
        UIImage *pressedBg = PPSearchStretchable(@"search_discover_bg_hl", UIEdgeInsetsMake(0.0, 12.0, 0.0, 12.0));
        for (UIButton *b in @[_leftButton, _rightButton]) {
            b.backgroundColor = [UIColor clearColor];
            if (normalBg != nil) [b setBackgroundImage:normalBg forState:UIControlStateNormal];
            if (pressedBg != nil) [b setBackgroundImage:pressedBg forState:UIControlStateHighlighted];
            b.titleLabel.font = [PPTheme fontOfSize:13.0];
            b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            b.contentEdgeInsets = UIEdgeInsetsMake(0.0, 12.0, 0.0, 8.0);
            [b setTitleColor:PPSearchHex(0x333333) forState:UIControlStateNormal];
            [b setTitleColor:PPSearchHex(0x222222) forState:UIControlStateHighlighted];
            [b addTarget:self action:@selector(wordTapped:) forControlEvents:UIControlEventTouchUpInside];
            [self.contentView addSubview:b];
        }
        _borderLeft = [[UIView alloc] initWithFrame:CGRectZero];
        _borderRight = [[UIView alloc] initWithFrame:CGRectZero];
        _borderBottom = [[UIView alloc] initWithFrame:CGRectZero];
        for (UIView *line in @[_borderLeft, _borderRight, _borderBottom]) {
            line.backgroundColor = PPSearchHex(0xE5E5E5);
            line.userInteractionEnabled = NO;
            [self.contentView addSubview:line];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat H = self.contentView.bounds.size.height;
    if (W <= 0.0 || H <= 0.0) return;
    CGFloat hair = PPSearchHairline();
    CGFloat cardX = PPSearchCardInset;
    CGFloat cardW = W - PPSearchCardInset * 2.0;
    _cardView.frame = CGRectMake(cardX, 0.0, cardW, H);
    _borderLeft.frame = CGRectMake(cardX, 0.0, hair, H);
    _borderRight.frame = CGRectMake(cardX + cardW - hair, 0.0, hair, H);
    _borderBottom.frame = CGRectMake(cardX, H - hair, cardW, hair);
    CGFloat pad = 8.0;
    CGFloat gap = 10.0;
    CGFloat cellW = floor((cardW - pad * 2.0 - gap) / 2.0);
    _leftButton.frame = CGRectMake(cardX + pad, 0.0, cellW, H);
    _rightButton.frame = CGRectMake(cardX + pad + cellW + gap, 0.0, cellW, H);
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

// v1.3.2: 搜索历史 — one flow-layout cell with up to 10 pre-rendered light-gray
// pill buttons (max three rows). Each pill is visually 30 pt tall inside a 44 pt
// tall button so the tap target stays >= 44 pt. The capsule background is a
// stretchable PNG; long labels truncate with an ellipsis.
@interface PPSearchHistoryTagsCell : UITableViewCell
@property (nonatomic, copy) void (^onSelectWord)(NSString *keyword);
- (void)configureWithWords:(NSArray *)words;
@end

@implementation PPSearchHistoryTagsCell {
    UIView *_cardView;
    UIView *_borderLeft;
    UIView *_borderRight;
    UIView *_borderBottom;
    NSMutableArray *_buttons;
    NSArray *_words;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _buttons = [[NSMutableArray alloc] init];
        _words = @[];
        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = [UIColor whiteColor];
        [self.contentView addSubview:_cardView];
        _borderLeft = [[UIView alloc] initWithFrame:CGRectZero];
        _borderRight = [[UIView alloc] initWithFrame:CGRectZero];
        _borderBottom = [[UIView alloc] initWithFrame:CGRectZero];
        for (UIView *line in @[_borderLeft, _borderRight, _borderBottom]) {
            line.backgroundColor = PPSearchHex(0xE5E5E5);
            line.userInteractionEnabled = NO;
            [self.contentView addSubview:line];
        }
    }
    return self;
}

- (void)configureWithWords:(NSArray *)words {
    _words = [words copy] ?: @[];
    [self setNeedsLayout];
}

- (UIButton *)newTagButton {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.backgroundColor = [UIColor clearColor];
    b.titleLabel.font = [PPTheme fontOfSize:13.0];
    b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
    b.contentEdgeInsets = UIEdgeInsetsMake(0.0, 10.0, 0.0, 10.0);
    [b setTitleColor:PPSearchHex(0x333333) forState:UIControlStateNormal];
    [b setTitleColor:PPSearchHex(0x222222) forState:UIControlStateHighlighted];
    UIImageView *pill = [[UIImageView alloc] initWithFrame:CGRectZero];
    pill.tag = 9921;
    pill.userInteractionEnabled = NO;
    pill.image = PPSearchStretchable(@"search_tag_bg", UIEdgeInsetsMake(0.0, 16.0, 0.0, 16.0));
    [b insertSubview:pill atIndex:0];
    [b addTarget:self action:@selector(tagTapped:) forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat H = self.contentView.bounds.size.height;
    if (W <= 0.0 || H <= 0.0) return;
    CGFloat hair = PPSearchHairline();
    CGFloat cardX = PPSearchCardInset;
    CGFloat cardW = W - PPSearchCardInset * 2.0;
    _cardView.frame = CGRectMake(cardX, 0.0, cardW, H);
    _borderLeft.frame = CGRectMake(cardX, 0.0, hair, H);
    _borderRight.frame = CGRectMake(cardX + cardW - hair, 0.0, hair, H);
    _borderBottom.frame = CGRectMake(cardX, H - hair, cardW, hair);

    CGFloat contentW = cardW - PPSearchHistoryPad * 2.0;
    CGRect frames[PPSearchHistoryDisplayMax];
    NSInteger shown = PPSearchHistoryLayout(_words, contentW, frames, PPSearchHistoryDisplayMax, NULL);
    while ((NSInteger)[_buttons count] < shown) {
        UIButton *b = [self newTagButton];
        [_buttons addObject:b];
        // Append in tag order so subviews / VoiceOver / tests read pills left-to-right.
        [self.contentView addSubview:b];
    }
    for (NSInteger i = 0; i < (NSInteger)[_buttons count]; i++) {
        UIButton *b = [_buttons objectAtIndex:i];
        if (i >= shown) { b.hidden = YES; continue; }
        b.hidden = NO;
        b.tag = i;
        [b setTitle:[_words objectAtIndex:i] forState:UIControlStateNormal];
        CGRect pill = frames[i];
        b.frame = CGRectMake(cardX + PPSearchHistoryPad + pill.origin.x,
                             pill.origin.y - (PPSearchHistorySlotHeight - PPSearchHistoryPillHeight) / 2.0,
                             pill.size.width, PPSearchHistorySlotHeight);
        UIView *bg = [b viewWithTag:9921];
        bg.frame = CGRectMake(0.0, (PPSearchHistorySlotHeight - PPSearchHistoryPillHeight) / 2.0,
                              pill.size.width, PPSearchHistoryPillHeight);
    }
}

- (void)tagTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)[_words count]) return;
    NSString *word = [_words objectAtIndex:idx];
    if ([word isKindOfClass:[NSString class]] && [word length] > 0 && self.onSelectWord != nil) self.onSelectWord(word);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onSelectWord = nil;
}
@end

// v1.3.2: the bottom full-width "查看完整榜单 ›" entry inside the hot-search card.
@interface PPSearchHotEntryCell : UITableViewCell
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation PPSearchHotEntryCell {
    UIView *_cardView;
    UIView *_borderLeft;
    UIView *_borderRight;
    UIView *_borderBottom;
    UIButton *_entryButton;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = [UIColor whiteColor];
        [self.contentView addSubview:_cardView];
        _entryButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _entryButton.tag = 7788;
        _entryButton.backgroundColor = [UIColor clearColor];
        [_entryButton setTitle:@"查看完整榜单 ›" forState:UIControlStateNormal];
        [_entryButton setTitleColor:[PPTheme pinkColor] forState:UIControlStateNormal];
        [_entryButton setTitleColor:PPSearchHex(0xE05580) forState:UIControlStateHighlighted];
        _entryButton.titleLabel.font = [PPTheme boldFontOfSize:13.5];
        UIImage *normalBg = PPSearchStretchable(@"search_entry_bg", UIEdgeInsetsZero);
        UIImage *pressedBg = PPSearchStretchable(@"search_entry_bg_hl", UIEdgeInsetsZero);
        if (normalBg != nil) [_entryButton setBackgroundImage:normalBg forState:UIControlStateNormal];
        if (pressedBg != nil) [_entryButton setBackgroundImage:pressedBg forState:UIControlStateHighlighted];
        [_entryButton addTarget:self action:@selector(entryTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_entryButton];
        _borderLeft = [[UIView alloc] initWithFrame:CGRectZero];
        _borderRight = [[UIView alloc] initWithFrame:CGRectZero];
        _borderBottom = [[UIView alloc] initWithFrame:CGRectZero];
        for (UIView *line in @[_borderLeft, _borderRight, _borderBottom]) {
            line.backgroundColor = PPSearchHex(0xE5E5E5);
            line.userInteractionEnabled = NO;
            [self.contentView addSubview:line];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat H = self.contentView.bounds.size.height;
    if (W <= 0.0 || H <= 0.0) return;
    CGFloat hair = PPSearchHairline();
    CGFloat cardX = PPSearchCardInset;
    CGFloat cardW = W - PPSearchCardInset * 2.0;
    _cardView.frame = CGRectMake(cardX, 0.0, cardW, H);
    _entryButton.frame = CGRectMake(cardX, 0.0, cardW, H);
    _borderLeft.frame = CGRectMake(cardX, 0.0, hair, H);
    _borderRight.frame = CGRectMake(cardX + cardW - hair, 0.0, hair, H);
    _borderBottom.frame = CGRectMake(cardX, H - hair, cardW, hair);
}

- (void)entryTapped {
    if (self.onTap != nil) self.onTap();
}

@end

@interface PPSearchViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate, UIScrollViewDelegate> {
    UISearchBar *_searchBar;
    UIButton *_searchButton;
    UIView *_searchBackdrop;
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
    self.view.backgroundColor = [PPTheme groupBackground];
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

    // v1.3.2: 48 pt white search header pinned at y = 0 with a 1 px #E5E5E5 bottom
    // line. The white backing and field capsule are pre-rendered PNGs; the
    // UISearchBar instance is kept so the existing v1.2.1 delegate/return-key
    // contract and autotest introspection remain intact.
    _searchBackdrop = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, PPSearchTopBarHeight)];
    _searchBackdrop.backgroundColor = [UIColor whiteColor];
    _searchBackdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [self.view addSubview:_searchBackdrop];
    UIView *searchHairline = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPSearchTopBarHeight - PPSearchHairline(), width, PPSearchHairline())];
    searchHairline.backgroundColor = [PPTheme separatorColor];
    searchHairline.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [_searchBackdrop addSubview:searchHairline];

    _searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0.0, 2.0, width - 58.0, 44.0)];
    _searchBar.delegate = self;
    _searchBar.placeholder = @"搜索视频 / UP主 / UID";
    _searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    _searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _searchBar.translucent = NO;
    UIImage *barBg = PPSearchStretchable(@"search_bar_bg", UIEdgeInsetsZero);
    if (barBg != nil) [_searchBar setBackgroundImage:barBg];
    UIImage *fieldBg = PPSearchStretchable(@"search_field_bg", UIEdgeInsetsMake(14.0, 14.0, 14.0, 14.0));
    if (fieldBg != nil) {
        [_searchBar setSearchFieldBackgroundImage:fieldBg forState:UIControlStateNormal];
        [_searchBar setSearchFieldBackgroundImage:fieldBg forState:UIControlStateHighlighted];
    }
    UIImage *magnifier = [UIImage imageNamed:@"search_icon"];
    if (magnifier != nil) {
        [_searchBar setImage:magnifier forSearchBarIcon:UISearchBarIconSearch state:UIControlStateNormal];
        [_searchBar setImage:magnifier forSearchBarIcon:UISearchBarIconSearch state:UIControlStateHighlighted];
    }
    [self.view addSubview:_searchBar];
    // v1.2.1: explicit 搜索 button beside the search bar (>= 44x44 pt). When
    // the field is empty it submits the "大家都在搜" default word.
    _searchButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _searchButton.frame = CGRectMake(width - 58.0, 2.0, 58.0, 44.0);
    _searchButton.backgroundColor = [UIColor clearColor];
    _searchButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
    [_searchButton setTitle:@"搜索" forState:UIControlStateNormal];
    [_searchButton setTitleColor:[PPTheme pinkColor] forState:UIControlStateNormal];
    [_searchButton setTitleColor:PPSearchHex(0xE05580) forState:UIControlStateHighlighted];
    _searchButton.titleLabel.font = [UIFont boldSystemFontOfSize:14.5];
    [_searchButton addTarget:self action:@selector(searchButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_searchButton];
    // Keyboard return key stays enabled even with an empty field (iOS 6
    // UISearchBar lacks the property; its internal text field exposes it).
    [self setReturnKeyAlwaysEnabledInView:_searchBar];

    _controls = [[UIView alloc] initWithFrame:CGRectMake(0.0, PPSearchTopBarHeight, width, 42.0)];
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
    // v1.4.1 (review P2-10): pre-rendered stretchable pill, no layer cornerRadius.
    [_durationButton setBackgroundImage:[[UIImage imageNamed:@"v141_pill_36"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 18.0, 0.0, 18.0)] forState:UIControlStateNormal];
    [_durationButton setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
    [_durationButton addTarget:self action:@selector(durationTapped) forControlEvents:UIControlEventTouchUpInside];
    [_controls addSubview:_durationButton];
    UIButton *sortButton = [UIButton buttonWithType:UIButtonTypeCustom];
    sortButton.tag = 1001;
    sortButton.frame = CGRectMake(width - 108.0 - 62.0, 5.0, 58.0, 36.0);
    [sortButton setTitle:@"综合 ▾" forState:UIControlStateNormal];
    sortButton.titleLabel.font = [PPTheme fontOfSize:11.5];
    [sortButton setBackgroundImage:[[UIImage imageNamed:@"v141_pill_36"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 18.0, 0.0, 18.0)] forState:UIControlStateNormal];
    [sortButton setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
    [sortButton addTarget:self action:@selector(sortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_controls addSubview:sortButton];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, PPSearchTopBarHeight, width, bounds.size.height - PPSearchTopBarHeight) style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.backgroundView = nil;
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    // v1.2.1: keep the last row / 完整榜单 entry clear of the tab bar.
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    [self.view addSubview:_tableView];
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 150.0, width - 32.0, 44.0)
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
    [self applyLayoutPreference];
    [self updateLayoutForState];
    if (_state == PPSearchStateIdle) [self reloadData];
}

- (void)applyLayoutPreference {
    BOOL wantedDouble = [[PPPreferences sharedPreferences] isDoubleColumnForChannel:PPLayoutChannelSearch];
    if (wantedDouble == _doubleColumn) return;
    _doubleColumn = wantedDouble;
    [_tableView reloadData];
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
                    id obj = [strongSelf->_items objectAtIndex:pi];
                    if (mode == 1) {
                        if ([obj isKindOfClass:[PPSearchUserItem class]]) {
                            PPSearchUserItem *user = (PPSearchUserItem *)obj;
                            if ([user.face length] > 0) {
                                [[PPImageCache sharedCache] prefetchAvatarURLString:user.face diameter:44.0];
                            }
                        }
                    } else if ([obj isKindOfClass:[PPFeedVideoItem class]]) {
                        PPFeedVideoItem *pitem = (PPFeedVideoItem *)obj;
                        if ([pitem.pic length] > 0) {
                            [[PPImageCache sharedCache] prefetchImageURLString:pitem.pic
                                width:(strongSelf->_doubleColumn ? 300 : 240)
                               height:(strongSelf->_doubleColumn ? 188 : 150)];
                        }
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
    CGFloat tableTop = results ? (PPSearchTopBarHeight + 42.0) : PPSearchTopBarHeight;
    _tableView.frame = CGRectMake(0.0, tableTop, bounds.size.width, bounds.size.height - tableTop);
    if (results) {
        UIButton *sortBtn = (UIButton *)[_controls viewWithTag:1001];
        sortBtn.hidden = (_mode != 0);
        _durationButton.hidden = (_mode != 0);
    }
    if (results) {
        // Results keep the v1.2.1 white / grouped list and native separators.
        _tableView.backgroundColor = (_mode == 0 && _doubleColumn) ? [PPTheme groupBackground] : [PPTheme pageBackground];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    } else {
        // Landing and suggestions use the #F4F4F4 canvas; landing rows draw
        // their own white inset cards with hairline borders.
        _tableView.backgroundColor = [PPTheme groupBackground];
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    }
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

// v1.3.2 section header: 10 pt gap + a 44 pt white card title row with a pink
// accent bar, bold title and an optional >=44 pt action on the right.
- (UIView *)landingHeaderForKind:(PPSearchIdleSection)kind width:(CGFloat)width {
    CGFloat hair = PPSearchHairline();
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, PPSearchSectionHeaderHeight)];
    header.backgroundColor = [UIColor clearColor];
    CGFloat cardX = PPSearchCardInset;
    CGFloat cardW = width - PPSearchCardInset * 2.0;
    CGFloat top = PPSearchCardGap;
    CGFloat titleH = PPSearchSectionHeaderHeight - top;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(cardX, top, cardW, titleH)];
    card.backgroundColor = [UIColor whiteColor];
    [header addSubview:card];
    UIView *accent = [[UIView alloc] initWithFrame:CGRectMake(cardX + 11.0, top + (titleH - 14.0) / 2.0, 3.0, 14.0)];
    accent.backgroundColor = [PPTheme pinkColor];
    [header addSubview:accent];
    UILabel *label = [PPTheme labelWithFrame:CGRectMake(cardX + 21.0, top, 180.0, titleH)
                                       font:[UIFont boldSystemFontOfSize:14.5]
                                      color:[PPTheme textColor]];
    [header addSubview:label];

    if (kind == PPSearchIdleSectionHistory) {
        label.text = @"搜索历史";
        label.frame = CGRectMake(cardX + 21.0, top, cardW - 21.0 - 80.0, titleH);
        UIButton *clear = [PPTheme buttonWithFrame:CGRectMake(width - cardX - 72.0, top, 72.0, titleH)
                                            title:@"清空"
                                           action:@selector(clearHistoryTapped)
                                           target:self];
        clear.backgroundColor = [UIColor clearColor];
        [clear setTitleColor:PPSearchHex(0x666666) forState:UIControlStateNormal];
        [clear setTitleColor:[PPTheme pinkColor] forState:UIControlStateHighlighted];
        clear.titleLabel.font = [PPTheme fontOfSize:12.5];
        [header addSubview:clear];
    } else if (kind == PPSearchIdleSectionDiscover) {
        label.text = @"搜索发现";
        label.frame = CGRectMake(cardX + 21.0, top, cardW - 21.0 - 100.0, titleH);
        UIButton *refresh = [UIButton buttonWithType:UIButtonTypeCustom];
        refresh.frame = CGRectMake(width - cardX - 96.0, top, 92.0, titleH);
        refresh.backgroundColor = [UIColor clearColor];
        [refresh setTitle:@"换一换" forState:UIControlStateNormal];
        [refresh setTitleColor:[PPTheme pinkColor] forState:UIControlStateNormal];
        [refresh setTitleColor:PPSearchHex(0xE05580) forState:UIControlStateHighlighted];
        refresh.titleLabel.font = [PPTheme fontOfSize:12.5];
        UIImage *refreshIcon = [UIImage imageNamed:@"search_refresh"];
        if (refreshIcon != nil) [refresh setImage:refreshIcon forState:UIControlStateNormal];
        [refresh addTarget:self action:@selector(refreshDiscoverTapped:) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:refresh];
    } else if (kind == PPSearchIdleSectionHot) {
        label.text = @"热搜";
        label.frame = CGRectMake(cardX + 21.0, top, cardW - 21.0 - 100.0, titleH);
        UIButton *shortcut = [UIButton buttonWithType:UIButtonTypeCustom];
        shortcut.frame = CGRectMake(width - cardX - 96.0, top, 92.0, titleH);
        shortcut.backgroundColor = [UIColor clearColor];
        [shortcut setTitle:@"完整榜单 ›" forState:UIControlStateNormal];
        [shortcut setTitleColor:[PPTheme pinkColor] forState:UIControlStateNormal];
        [shortcut setTitleColor:PPSearchHex(0xE05580) forState:UIControlStateHighlighted];
        shortcut.titleLabel.font = [PPTheme fontOfSize:12.5];
        [shortcut addTarget:self action:@selector(openHotRankTapped:) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:shortcut];
    }

    // Hairline card edges (top / sides / bottom), non-interactive.
    for (UIView *line in @[
             [[UIView alloc] initWithFrame:CGRectMake(cardX, top, cardW, hair)],
             [[UIView alloc] initWithFrame:CGRectMake(cardX, PPSearchSectionHeaderHeight - hair, cardW, hair)],
             [[UIView alloc] initWithFrame:CGRectMake(cardX, top, hair, titleH)],
             [[UIView alloc] initWithFrame:CGRectMake(cardX + cardW - hair, top, hair, titleH)],
         ]) {
        line.backgroundColor = PPSearchHex(0xE5E5E5);
        line.userInteractionEnabled = NO;
        [header addSubview:line];
    }
    return header;
}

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
        // v1.3.2: history renders as one flow-layout cell of pill tags.
        if (kind == PPSearchIdleSectionHistory) return 1;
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
    if (kind == PPSearchIdleSectionHistory || kind == PPSearchIdleSectionDiscover || kind == PPSearchIdleSectionHot) {
        return [self landingHeaderForKind:kind width:width];
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (_state != PPSearchStateIdle) return 0.0;
    PPSearchIdleSection kind = [self idleSectionKindAtIndex:section];
    if (kind == PPSearchIdleSectionNone) return 0.0;
    return PPSearchSectionHeaderHeight;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    (void)tableView; (void)section;
    // The 10 pt gap between cards is the transparent top strip of each section
    // header. Zero-height footers avoid UIKit's plain-table footer chrome (which
    // on iOS 6 also floats/misplaces a gradient strip over scrolled content).
    return 0.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (_state == PPSearchStateIdle) {
        PPSearchIdleSection kind = [self idleSectionKindAtIndex:indexPath.section];
        if (kind == PPSearchIdleSectionHistory) {
            CGFloat contentW = tableView.bounds.size.width - PPSearchCardInset * 2.0 - PPSearchHistoryPad * 2.0;
            NSInteger rows = 1;
            PPSearchHistoryLayout(_history, contentW, NULL, PPSearchHistoryDisplayMax, &rows);
            return rows * PPSearchHistorySlotHeight;
        }
        if (kind == PPSearchIdleSectionDiscover) return 44.0;
        if (kind == PPSearchIdleSectionHot) {
            if (indexPath.row < (NSInteger)[_hotWords count]) return 40.0; // compact hot rows 1..10
            return 44.0; // 查看完整榜单 entry
        }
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
            static NSString *historyId = @"PPSearchHistoryTagsCell";
            PPSearchHistoryTagsCell *cell = [tableView dequeueReusableCellWithIdentifier:historyId];
            if (cell == nil) cell = [[PPSearchHistoryTagsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:historyId];
            [cell configureWithWords:_history];
            __weak PPSearchViewController *weakSelf = self;
            cell.onSelectWord = ^(NSString *keyword) {
                PPSearchViewController *ss = weakSelf;
                if (ss != nil) [ss searchWithKeyword:keyword];
            };
            return cell;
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
                BOOL isLastHot = (indexPath.row == (NSInteger)[_hotWords count] - 1);
                [cell configureWithHotWord:[_hotWords objectAtIndex:indexPath.row]
                               displayRank:indexPath.row + 1
                                     style:PPHotWordStyleLanding
                                   topEdge:NO
                                bottomEdge:isLastHot];
                return cell;
            }
            // Bottom entry row: a full-card 44 pt "查看完整榜单 ›" button.
            static NSString *entryId = @"PPSearchHotEntryCell";
            PPSearchHotEntryCell *cell = [tableView dequeueReusableCellWithIdentifier:entryId];
            if (cell == nil) cell = [[PPSearchHotEntryCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:entryId];
            __weak PPSearchViewController *weakSelf = self;
            cell.onTap = ^{
                PPSearchViewController *ss = weakSelf;
                if (ss != nil) [ss openHotRank];
            };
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
        if (indexPath.row < (NSInteger)[_items count]) {
            id obj = [_items objectAtIndex:indexPath.row];
            if ([obj isKindOfClass:[PPSearchUserItem class]]) {
                [cell configureWithUser:(PPSearchUserItem *)obj];
            }
        }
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
        if (kind == PPSearchIdleSectionHot) {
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
        if (indexPath.row < (NSInteger)[_items count]) {
            id obj = [_items objectAtIndex:indexPath.row];
            if ([obj isKindOfClass:[PPSearchUserItem class]]) {
                PPSearchUserItem *user = (PPSearchUserItem *)obj;
                if (user.mid > 0) [self.navigationController pushViewController:[[PPSpaceViewController alloc] initWithMid:user.mid] animated:YES];
            }
        }
        return;
    }
    if (_doubleColumn) return;
    if (indexPath.row < (NSInteger)[_items count]) {
        id obj = [_items objectAtIndex:indexPath.row];
        if ([obj isKindOfClass:[PPFeedVideoItem class]]) {
            PPFeedVideoItem *item = (PPFeedVideoItem *)obj;
            if ([item.bvid length] > 0) {
                [self.navigationController pushViewController:[[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid] animated:YES];
            }
        }
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView; (void)indexPath;
    // v1.3.2: history is a flow-layout pill cell (multiple tags in one row), so
    // per-row swipe deletion no longer maps to a single tag; "清空" clears all.
    return NO;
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
