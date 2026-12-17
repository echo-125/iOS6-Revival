#import "PPLoadingOverlayView.h"
#import "PPTheme.h"
@interface PPLoadingOverlayView () {
    UIActivityIndicatorView *_spinner;
    UILabel *_label;
}
@end
@implementation PPLoadingOverlayView
- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.92];
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
        _spinner.backgroundColor = [UIColor clearColor];
        _label = [[UILabel alloc] initWithFrame:CGRectZero];
        // v1.2.0: iOS 6 UILabel defaults to a white background; always clear.
        _label.backgroundColor = [UIColor clearColor];
        _label.opaque = NO;
        _label.font = [PPTheme fontOfSize:12.5];
        _label.textColor = [PPTheme weakTextColor];
        _label.textAlignment = NSTextAlignmentCenter;
        _label.numberOfLines = 2;
        [self addSubview:_spinner];
        [self addSubview:_label];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat cx = self.bounds.size.width / 2.0;
    CGFloat cy = self.bounds.size.height / 2.0;
    _spinner.center = CGPointMake(cx, cy - 18.0);
    _label.frame = CGRectMake(12.0, cy + 4.0, self.bounds.size.width - 24.0, 34.0);
}
- (void)showWithText:(NSString *)text inView:(UIView *)view {
    if (view == nil) return;
    [self removeFromSuperview];
    self.frame = view.bounds;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _label.text = text;
    [_spinner startAnimating];
    [view addSubview:self];
    [self setNeedsLayout];
}
- (void)setText:(NSString *)text { _label.text = text; }
- (void)hide { [_spinner stopAnimating]; [self removeFromSuperview]; }
@end
