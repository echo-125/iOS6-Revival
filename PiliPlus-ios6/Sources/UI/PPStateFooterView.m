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
    BOOL clickable = (failed || state == PPStateFooterIdle);
    if (loading) [_spinner startAnimating]; else [_spinner stopAnimating];
    _spinner.hidden = !loading;
    _label.hidden = clickable;
    _retry.hidden = !clickable;
    _label.text = text;
    [_retry setTitle:(text.length ? text : @"加载失败，点击重试") forState:UIControlStateNormal];
    [self setNeedsLayout];
}
- (void)retryTapped { if (self.onRetry) self.onRetry(); }
@end
