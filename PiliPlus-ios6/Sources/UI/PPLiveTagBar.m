#import "PPLiveTagBar.h"
#import "PPLiveAPI.h"
#import "PPTheme.h"

static const CGFloat PPLiveTagBarHeight = 39.0;
static const CGFloat PPLiveTagBarPillHeight = 26.0;
static const CGFloat PPLiveTagBarExpandWidth = 56.0;
static const CGFloat PPLiveTagBarPadding = 8.0;

@interface PPLiveTagBar () <UIScrollViewDelegate>
@end

@implementation PPLiveTagBar {
    UIScrollView *_scrollView;
    UIView *_hairline;
    UIView *_divider;
    UIButton *_expandButton;
    NSMutableArray *_buttons;
    NSArray *_tags;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor whiteColor];
        _buttons = [NSMutableArray array];
        _tags = @[];
        _selectedIndex = -1;
        _scrollView = [[UIScrollView alloc] initWithFrame:CGRectZero];
        _scrollView.showsHorizontalScrollIndicator = NO;
        _scrollView.showsVerticalScrollIndicator = NO;
        _scrollView.alwaysBounceHorizontal = YES;
        _scrollView.alwaysBounceVertical = NO;
        _scrollView.backgroundColor = [UIColor whiteColor];
        _scrollView.delegate = self;
        [self addSubview:_scrollView];
        _hairline = [[UIView alloc] initWithFrame:CGRectZero];
        _hairline.backgroundColor = [PPTheme separatorColor];
        [self addSubview:_hairline];
        _divider = [[UIView alloc] initWithFrame:CGRectZero];
        _divider.backgroundColor = [PPTheme separatorColor];
        [self addSubview:_divider];
        _expandButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _expandButton.backgroundColor = [UIColor clearColor];
        _expandButton.titleLabel.font = [PPTheme fontOfSize:12.0];
        [_expandButton setTitleColor:[PPTheme secondaryTextColor] forState:UIControlStateNormal];
        [_expandButton setTitle:@"全部 ▾" forState:UIControlStateNormal];
        [_expandButton addTarget:self action:@selector(expandTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_expandButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height > 0.0 ? self.bounds.size.height : PPLiveTagBarHeight;
    CGFloat scrollWidth = MAX(0.0, width - PPLiveTagBarExpandWidth);
    _scrollView.frame = CGRectMake(0.0, 0.0, scrollWidth, height);
    _divider.frame = CGRectMake(scrollWidth, 9.0, 0.5, height - 18.0);
    _expandButton.frame = CGRectMake(scrollWidth + 0.5, 0.0, PPLiveTagBarExpandWidth - 0.5, height);
    _hairline.frame = CGRectMake(0.0, height - 0.5, width, 0.5);
    [self layoutTagButtons];
}

- (void)layoutTagButtons {
    CGFloat x = PPLiveTagBarPadding;
    CGFloat pillY = floor((self.bounds.size.height - PPLiveTagBarPillHeight) / 2.0);
    CGFloat maxX = 0.0;
    for (NSUInteger i = 0; i < [_buttons count]; i++) {
        UIButton *button = [_buttons objectAtIndex:i];
        NSString *title = [[_tags objectAtIndex:i] title];
        CGSize textSize = [title sizeWithFont:button.titleLabel.font];
        CGFloat pillWidth = ceil(textSize.width) + 24.0;
        if (pillWidth < 44.0) pillWidth = 44.0;
        button.frame = CGRectMake(x, pillY, pillWidth, PPLiveTagBarPillHeight);
        x += pillWidth + 8.0;
        maxX = x;
    }
    _scrollView.contentSize = CGSizeMake(maxX + PPLiveTagBarPadding, self.bounds.size.height);
}

- (void)setTags:(NSArray *)tags selectedIndex:(NSInteger)index {
    _tags = [tags copy] ?: @[];
    for (UIButton *button in _buttons) [button removeFromSuperview];
    [_buttons removeAllObjects];
    for (NSUInteger i = 0; i < [_tags count]; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = (NSInteger)i;
        [button setTitle:[[_tags objectAtIndex:i] title] forState:UIControlStateNormal];
        button.backgroundColor = [UIColor clearColor];
        button.titleLabel.font = [PPTheme fontOfSize:12.5];
        [button setBackgroundImage:[[UIImage imageNamed:@"live_tag_bg"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 13.0, 0.0, 13.0)] forState:UIControlStateNormal];
        [button setBackgroundImage:[[UIImage imageNamed:@"live_tag_bg_sel"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 13.0, 0.0, 13.0)] forState:UIControlStateSelected];
        [button addTarget:self action:@selector(tagTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_scrollView addSubview:button];
        [_buttons addObject:button];
    }
    [self setNeedsLayout];
    [self selectIndex:index];
}

- (void)selectIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_buttons count]) return;
    if (index == _selectedIndex) {
        [self updateButtonStates];
        return;
    }
    _selectedIndex = index;
    [self updateButtonStates];
    UIButton *button = [_buttons objectAtIndex:index];
    CGFloat left = button.frame.origin.x - PPLiveTagBarPadding;
    CGFloat right = button.frame.origin.x + button.frame.size.width + PPLiveTagBarPadding;
    CGRect target = CGRectMake(MAX(0.0, MIN(left, MAX(0.0, _scrollView.contentSize.width - _scrollView.bounds.size.width))),
                               0.0, _scrollView.bounds.size.width, _scrollView.bounds.size.height);
    if (right > _scrollView.contentOffset.x + _scrollView.bounds.size.width || left < _scrollView.contentOffset.x) {
        [_scrollView scrollRectToVisible:target animated:YES];
    }
}

- (void)updateButtonStates {
    for (NSUInteger i = 0; i < [_buttons count]; i++) {
        UIButton *button = [_buttons objectAtIndex:i];
        BOOL selected = ((NSInteger)i == _selectedIndex);
        button.selected = selected;
        button.titleLabel.font = selected ? [PPTheme boldFontOfSize:12.5] : [PPTheme fontOfSize:12.5];
        [button setTitleColor:(selected ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateNormal];
        [button setTitleColor:(selected ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateSelected];
    }
}

- (NSInteger)tagCount { return (NSInteger)[_tags count]; }

- (NSString *)titleAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_tags count]) return @"";
    PPLiveTagItem *tag = [_tags objectAtIndex:index];
    return tag.title ?: @"";
}

- (void)tagTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index == _selectedIndex) return;
    [self selectIndex:index];
    if ([_delegate respondsToSelector:@selector(liveTagBar:didSelectIndex:)]) {
        [_delegate liveTagBar:self didSelectIndex:index];
    }
}

- (void)expandTapped {
    if ([_delegate respondsToSelector:@selector(liveTagBarDidTapExpand:)]) {
        [_delegate liveTagBarDidTapExpand:self];
    }
}

@end
