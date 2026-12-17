#import "PPPlayerStatusHUD.h"
#import "PPTheme.h"
#import <QuartzCore/QuartzCore.h>
@interface PPPlayerStatusHUD () {
    UIActivityIndicatorView *_spinner;
    UILabel *_label;
    UIView *_panel;
    BOOL _errorMode;
}
@end
@implementation PPPlayerStatusHUD
- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _panel = [[UIView alloc] initWithFrame:CGRectZero];
        _panel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.62];
        _panel.layer.cornerRadius = 6.0;
        _panel.clipsToBounds = YES;
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
        _label = [[UILabel alloc] initWithFrame:CGRectZero];
        _label.font = [PPTheme fontOfSize:11.5];
        _label.textColor = [UIColor whiteColor];
        _label.textAlignment = NSTextAlignmentCenter;
        _label.numberOfLines = 2;
        [_panel addSubview:_spinner]; [_panel addSubview:_label];
        [self addSubview:_panel];
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)];
        [self addGestureRecognizer:tap];
        self.hidden = YES;
        self.userInteractionEnabled = NO;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = MIN(220.0, self.bounds.size.width - 40.0);
    CGFloat h = 52.0;
    _panel.frame = CGRectMake((self.bounds.size.width - w)/2.0, (self.bounds.size.height - h)/2.0, w, h);
    _spinner.center = CGPointMake(w/2.0, 18.0);
    _label.frame = CGRectMake(8.0, 26.0, w - 16.0, 20.0);
}
- (void)showText:(NSString *)text {
    _errorMode = NO;
    self.userInteractionEnabled = NO;
    _label.text = text;
    [_spinner startAnimating];
    _spinner.hidden = NO;
    self.hidden = NO;
    [self setNeedsLayout];
}
- (void)showErrorText:(NSString *)text {
    _errorMode = YES;
    self.userInteractionEnabled = YES;
    _label.text = text;
    [_spinner stopAnimating];
    _spinner.hidden = YES;
    self.hidden = NO;
    [self setNeedsLayout];
}
- (void)hide { [_spinner stopAnimating]; self.hidden = YES; self.userInteractionEnabled = NO; }
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { (void)point; (void)event; return _errorMode; }
- (void)tapped { if (_errorMode && self.onRetry) self.onRetry(); }
@end
