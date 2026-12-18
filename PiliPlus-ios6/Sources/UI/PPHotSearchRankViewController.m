#import "PPHotSearchRankViewController.h"
#import "PPTheme.h"
#import "PPFeedAPI.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"

#pragma mark - v1.3.2 shared rank palette / badge helpers

static UIColor *PPHotHex(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

static CGFloat PPHotHairline(void) {
    CGFloat scale = [[UIScreen mainScreen] scale];
    return scale > 1.0 ? 1.0 / scale : 1.0;
}

// Unified with the search landing top-10: 1 pink, 2 orange, 3 gold, 4+ gray.
static UIColor *PPHotRankTint(NSInteger rank) {
    switch (rank) {
        case 1: return PPHotHex(0xFB7299);
        case 2: return PPHotHex(0xFF6B00);
        case 3: return PPHotHex(0xF5A623);
        default: return PPHotHex(0x999999);
    }
}

// The API's recommend_reason may be a sentence; the v1.3.2 design shows only a
// compact solid micro badge: 新 when the reason mentions newness, otherwise 热.
static NSString *PPHotBadgeGlyph(NSString *tag) {
    NSString *t = [tag stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([t length] == 0) return @"";
    if ([t rangeOfString:@"新"].location != NSNotFound) return @"新";
    return @"热";
}

@implementation PPHotWordCell {
    UIView *_cardView;
    UIView *_borderTop;
    UIView *_borderBottom;
    UIView *_borderLeft;
    UIView *_borderRight;
    UIView *_separator;
    UIImageView *_rankBadgeView;
    UILabel *_rankLabel;
    UILabel *_wordLabel;
    UILabel *_tagLabel;       // legacy ivar kept (hidden); v1.3.2 uses the micro badge below
    UIImageView *_badgeView;
    UILabel *_badgeLabel;
    UILabel *_arrowLabel;
    PPHotWordStyle _style;
    BOOL _isPinned;
    BOOL _showsTopEdge;
    BOOL _showsBottomEdge;
    BOOL _hasTagBadge;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor clearColor];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _style = PPHotWordStyleRank;

        _cardView = [[UIView alloc] initWithFrame:CGRectZero];
        _cardView.backgroundColor = [UIColor whiteColor];
        [self.contentView addSubview:_cardView];

        _separator = [[UIView alloc] initWithFrame:CGRectZero];
        _separator.backgroundColor = PPHotHex(0xF0F0F1);
        _separator.userInteractionEnabled = NO;
        _separator.hidden = YES;
        [self.contentView addSubview:_separator];

        _rankBadgeView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _rankBadgeView.image = [UIImage imageNamed:@"search_badge_top"];
        _rankBadgeView.hidden = YES;
        _rankBadgeView.userInteractionEnabled = NO;
        [self.contentView addSubview:_rankBadgeView];

        _rankLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _rankLabel.backgroundColor = [UIColor clearColor];
        _rankLabel.textAlignment = NSTextAlignmentCenter;
        _rankLabel.userInteractionEnabled = NO;
        [self.contentView addSubview:_rankLabel];

        _wordLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _wordLabel.backgroundColor = [UIColor clearColor];
        _wordLabel.font = [UIFont systemFontOfSize:13.5];
        _wordLabel.textColor = PPHotHex(0x222222);
        _wordLabel.numberOfLines = 1;
        _wordLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_wordLabel];

        _tagLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tagLabel.backgroundColor = [UIColor clearColor];
        _tagLabel.hidden = YES;
        [self.contentView addSubview:_tagLabel];

        _badgeView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _badgeView.userInteractionEnabled = NO;
        _badgeView.hidden = YES;
        [self.contentView addSubview:_badgeView];
        _badgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _badgeLabel.backgroundColor = [UIColor clearColor];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.font = [UIFont boldSystemFontOfSize:10.5];
        _badgeLabel.textColor = [UIColor whiteColor];
        [_badgeView addSubview:_badgeLabel];

        _arrowLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _arrowLabel.backgroundColor = [UIColor clearColor];
        _arrowLabel.text = @"›";
        _arrowLabel.font = [UIFont systemFontOfSize:18.0];
        _arrowLabel.textColor = PPHotHex(0xC8C8C8);
        _arrowLabel.textAlignment = NSTextAlignmentCenter;
        _arrowLabel.userInteractionEnabled = NO;
        _arrowLabel.hidden = YES;
        [self.contentView addSubview:_arrowLabel];

        _borderTop = [[UIView alloc] initWithFrame:CGRectZero];
        _borderBottom = [[UIView alloc] initWithFrame:CGRectZero];
        _borderLeft = [[UIView alloc] initWithFrame:CGRectZero];
        _borderRight = [[UIView alloc] initWithFrame:CGRectZero];
        for (UIView *line in @[_borderTop, _borderBottom, _borderLeft, _borderRight]) {
            line.backgroundColor = PPHotHex(0xE5E5E5);
            line.userInteractionEnabled = NO;
            [self.contentView addSubview:line];
        }
    }
    return self;
}

- (void)configureWithHotWord:(id)word displayRank:(NSInteger)rank {
    [self configureWithHotWord:word displayRank:rank style:PPHotWordStyleRank topEdge:NO bottomEdge:NO];
}

- (void)configureWithHotWord:(id)word displayRank:(NSInteger)rank style:(PPHotWordStyle)style topEdge:(BOOL)topEdge bottomEdge:(BOOL)bottomEdge {
    _style = style;
    _showsTopEdge = topEdge;
    _showsBottomEdge = bottomEdge;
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
    _isPinned = isTop;
    _wordLabel.text = showName;
    _wordLabel.font = (!isTop && shownRank <= 3) ? [UIFont boldSystemFontOfSize:14.0] : [UIFont systemFontOfSize:13.5];
    if (isTop) {
        _rankLabel.text = @"置顶";
        _rankLabel.font = [UIFont boldSystemFontOfSize:9.5];
        _rankLabel.textColor = [UIColor whiteColor];
    } else {
        _rankLabel.text = [NSString stringWithFormat:@"%ld", (long)shownRank];
        _rankLabel.font = shownRank <= 3 ? [UIFont boldSystemFontOfSize:15.0] : [UIFont systemFontOfSize:13.5];
        _rankLabel.textColor = PPHotRankTint(shownRank);
    }
    NSString *glyph = PPHotBadgeGlyph(tag);
    _hasTagBadge = ([glyph length] > 0);
    if (_hasTagBadge) {
        _badgeLabel.text = glyph;
        _badgeView.image = [UIImage imageNamed:([glyph isEqualToString:@"新"] ? @"search_badge_new" : @"search_badge_hot")];
    } else {
        _badgeLabel.text = @"";
        _badgeView.image = nil;
    }
    [self setNeedsLayout];
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    _cardView.backgroundColor = highlighted ? PPHotHex(0xF7F8FA) : [UIColor whiteColor];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat W = self.contentView.bounds.size.width;
    CGFloat H = self.contentView.bounds.size.height;
    if (W <= 0.0 || H <= 0.0) return;
    CGFloat hair = PPHotHairline();
    CGFloat cardX = 12.0;
    CGFloat cardW = W - 24.0;
    _cardView.frame = CGRectMake(cardX, 0.0, cardW, H);
    _borderTop.frame = CGRectMake(cardX, 0.0, cardW, hair);
    _borderBottom.frame = CGRectMake(cardX, H - hair, cardW, hair);
    _borderLeft.frame = CGRectMake(cardX, 0.0, hair, H);
    _borderRight.frame = CGRectMake(cardX + cardW - hair, 0.0, hair, H);
    _borderTop.hidden = !_showsTopEdge;
    _borderBottom.hidden = !_showsBottomEdge;

    CGFloat rankX = cardX + 5.0;
    CGFloat rankW = 34.0;
    if (_isPinned) {
        _rankBadgeView.hidden = NO;
        _rankBadgeView.frame = CGRectMake(rankX, (H - 18.0) / 2.0, rankW, 18.0);
        _rankLabel.frame = _rankBadgeView.frame;
    } else {
        _rankBadgeView.hidden = YES;
        _rankLabel.frame = CGRectMake(rankX, 0.0, rankW, H);
    }

    CGFloat wordX = rankX + rankW + 2.0; // 53 pt
    CGFloat rightEdge = cardX + cardW - 10.0;
    BOOL showsArrow = (_style == PPHotWordStyleRankCard);
    if (showsArrow) {
        _arrowLabel.hidden = NO;
        _arrowLabel.frame = CGRectMake(rightEdge - 10.0, 0.0, 10.0, H);
        rightEdge -= 14.0;
    } else {
        _arrowLabel.hidden = YES;
    }
    if (_hasTagBadge) {
        CGFloat bw = 28.0;
        _badgeView.hidden = NO;
        _badgeView.frame = CGRectMake(rightEdge - bw, (H - 18.0) / 2.0, bw, 18.0);
        _badgeLabel.frame = CGRectMake(0.0, 0.0, bw, 18.0);
        rightEdge -= (bw + 6.0);
    } else {
        _badgeView.hidden = YES;
    }
    _wordLabel.frame = CGRectMake(wordX, 0.0, MAX(24.0, rightEdge - wordX), H);

    BOOL wantsSeparator = (showsArrow && !_showsBottomEdge);
    _separator.hidden = !wantsSeparator;
    if (wantsSeparator) {
        _separator.frame = CGRectMake(wordX, H - hair, cardX + cardW - 10.0 - wordX, hair);
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _cardView.backgroundColor = [UIColor whiteColor];
    _isPinned = NO;
    _hasTagBadge = NO;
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
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _items = [[NSMutableArray alloc] init];
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 44.0;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.backgroundView = nil;
    // 10 pt breathing room above the first card; matches the landing section gap.
    _tableView.contentInset = UIEdgeInsetsMake(10.0, 0.0, 10.0, 0.0);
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
    BOOL isFirst = (indexPath.row == 0);
    BOOL isLast = (indexPath.row == (NSInteger)[_items count] - 1);
    [cell configureWithHotWord:word displayRank:indexPath.row + 1 style:PPHotWordStyleRankCard topEdge:isFirst bottomEdge:isLast];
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
