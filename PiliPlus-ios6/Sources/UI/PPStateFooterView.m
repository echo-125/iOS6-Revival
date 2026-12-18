#import "PPStateFooterView.h"
#import "PPTheme.h"
@interface PPStateFooterView () {
    UIActivityIndicatorView *_spinner;
    UILabel *_label;
    UIButton *_retry;
}
@end
@implementation PPStateFooterView
- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:CGRectMake(frame.origin.x, frame.origin.y, frame.size.width, 44.0)];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _spinner.backgroundColor = [UIColor clearColor];
        _label = [[UILabel alloc] initWithFrame:CGRectZero];
        // v1.2.0: iOS 6 UILabel defaults to a white background; always clear.
        _label.backgroundColor = [UIColor clearColor];
        _label.opaque = NO;
        _label.font = [PPTheme fontOfSize:11.5];
        _label.textColor = [PPTheme weakTextColor];
        _label.textAlignment = NSTextAlignmentCenter;
        _retry = [UIButton buttonWithType:UIButtonTypeCustom];
        [_retry setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
        _retry.titleLabel.font = [PPTheme fontOfSize:11.5];
        [_retry addTarget:self action:@selector(retryTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_spinner]; [self addSubview:_label]; [self addSubview:_retry];
        // v1.2.1: a footer is visible only after a state was explicitly set.
        self.hidden = YES;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width;
    _spinner.center = CGPointMake(w/2.0 - 54.0, 22.0);
    _label.frame = CGRectMake(10.0, 13.0, w - 20.0, 18.0);
    _retry.frame = CGRectMake(w/2.0 - 90.0, 0.0, 180.0, 44.0);
}
- (void)setState:(PPStateFooterState)state text:(NSString *)text {
    BOOL loading = (state == PPStateFooterLoading);
    BOOL failed = (state == PPStateFooterFailed);
    // v1.2.1: an Idle footer with empty text means "no footer at all". Before,
    // it fell back to a visible "加载失败，点击重试" button (the bogus retry seen
    // under the search page's hot-word list). Failed still shows its retry
    // button even without custom text; a NoMore/empty footer hides everything.
    BOOL clickable = failed ? YES : (state == PPStateFooterIdle && [text length] > 0);
    BOOL noMore = (state == PPStateFooterNoMore && [text length] > 0);
    BOOL visible = loading || clickable || noMore;
    self.hidden = !visible;
    if (loading) [_spinner startAnimating]; else [_spinner stopAnimating];
    _spinner.hidden = !loading;
    _label.hidden = loading || clickable;
    _retry.hidden = !clickable;
    _label.text = text;
    [_retry setTitle:(text.length ? text : @"加载失败，点击重试") forState:UIControlStateNormal];
    [self setNeedsLayout];
}
- (void)retryTapped { if (self.onRetry) self.onRetry(); }
@end
