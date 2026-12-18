#import "PPQualityMenuView.h"
#import "PPTheme.h"
#import <QuartzCore/QuartzCore.h>

@interface PPQualityMenuView ()
@property (nonatomic, strong) NSArray *qualities;
@property (nonatomic, assign) NSInteger current;
@end

@implementation PPQualityMenuView

- (instancetype)initWithQualities:(NSArray *)qualities current:(NSInteger)current {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _qualities = [qualities copy] ?: @[];
        _current = current;
    }
    return self;
}

- (void)show {
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    if (window == nil) return;
    [self presentInHostView:window];
}

// v1.2.0 (P1-7): in landscape fullscreen the host view is the rotated
// _fullscreenOverlay, so the menu shares the player's coordinate space and
// renders upright with exact hit-testing.
- (void)showInView:(UIView *)hostView {
    if (hostView == nil) return;
    [self presentInHostView:hostView];
}

- (void)presentInHostView:(UIView *)host {
    self.frame = host.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.18];

    UIControl *dim = [[UIControl alloc] initWithFrame:self.bounds];
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    dim.backgroundColor = [UIColor clearColor];
    [dim addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:dim];

    CGFloat rowH = 44.0;   // v1.2.0: >= 44 pt touch target
    CGFloat panelW = 124.0;
    CGFloat panelH = rowH * (CGFloat)[_qualities count] + 8.0;
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((self.bounds.size.width - panelW) / 2.0,
                                                             (self.bounds.size.height - panelH) / 2.0,
                                                             panelW, panelH)];
    panel.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.97];
    panel.layer.cornerRadius = 7.0;
    panel.layer.borderWidth = 0.5;
    panel.layer.borderColor = [PPTheme separatorColor].CGColor;
    panel.clipsToBounds = YES;
    panel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [self addSubview:panel];

    for (NSUInteger i = 0; i < [_qualities count]; i++) {
        NSInteger qn = [[_qualities objectAtIndex:i] integerValue];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.frame = CGRectMake(0.0, 4.0 + rowH * (CGFloat)i, panelW, rowH);
        row.tag = qn;
        NSString *label = self.qualityTitleBlock != nil
            ? self.qualityTitleBlock(qn)
            : ((qn == 64) ? @"720P" : (qn == 16 ? @"360P" : [NSString stringWithFormat:@"Q%ld", (long)qn]));
        [row setTitle:label forState:UIControlStateNormal];
        row.titleLabel.font = [PPTheme fontOfSize:13.0];
        [row setTitleColor:(qn == _current ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateNormal];
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
        if (qn == _current) {
            UIImage *check = [UIImage imageNamed:@"player_check_pink"];
            if (check != nil) [row setImage:check forState:UIControlStateNormal];
        }
        [panel addSubview:row];
        if (i + 1 < [_qualities count]) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(10.0, 4.0 + rowH * (CGFloat)(i + 1), panelW - 20.0, 0.5)];
            line.backgroundColor = [PPTheme separatorColor];
            [panel addSubview:line];
        }
    }
    [host addSubview:self];
}

- (void)rowTapped:(UIButton *)sender {
    // v1.2.1 (quality switch root cause): retain self and copy the callback to
    // strong locals BEFORE dismissing. The menu is only owned by its superview
    // (window or fullscreen overlay); after -removeFromSuperview the old code
    // read `self.onSelect` on a deallocated object, so the tap was swallowed.
    PPQualityMenuView *keepAlive = self;
    NSInteger qn = sender.tag;
    void (^select)(NSInteger) = self.onSelect;
    void (^afterDismiss)(void) = self.onDismiss;
    [self removeFromSuperview];
    if (afterDismiss != nil) afterDismiss();
    if (select != nil) select(qn);
    (void)keepAlive;
}

- (void)dismiss {
    PPQualityMenuView *keepAlive = self;
    void (^afterDismiss)(void) = self.onDismiss;
    [self removeFromSuperview];
    if (afterDismiss != nil) afterDismiss();
    (void)keepAlive;
}

@end
