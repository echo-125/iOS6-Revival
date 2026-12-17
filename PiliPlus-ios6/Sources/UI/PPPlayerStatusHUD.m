#import "PPPlayerStatusHUD.h"
#import "PPTheme.h"
#import <QuartzCore/QuartzCore.h>

// v1.2.0: loading HUD redesign.
//  * On iOS 6 a UILabel defaults to a WHITE backgroundColor. Every label here
//    is explicitly clearColor (both _label and the error-state retry label),
//    and the panel is a translucent dark capsule (rgba(0,0,0,0.72)) so text and
//    spinner are legible on any video frame and never show a white rectangle.
//  * Spinner and text are stacked vertically with a fixed gap; no overlap.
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
        self.opaque = NO;
        _panel = [[UIView alloc] initWithFrame:CGRectZero];
        _panel.backgroundColor = [UIColor colorWithRed:0.0 green:0.0 blue:0.0 alpha:0.72];
        _panel.layer.cornerRadius = 10.0;
        _panel.clipsToBounds = YES;
        _panel.userInteractionEnabled = NO;
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
        _spinner.hidesWhenStopped = NO;
        _spinner.backgroundColor = [UIColor clearColor];
        _label = [[UILabel alloc] initWithFrame:CGRectZero];
        _label.backgroundColor = [UIColor clearColor];
        _label.opaque = NO;
        _label.font = [PPTheme fontOfSize:11.5];
        _label.textColor = [UIColor whiteColor];
        _label.textAlignment = NSTextAlignmentCenter;
        _label.numberOfLines = 2;
        _label.lineBreakMode = NSLineBreakByTruncatingTail;
        [_panel addSubview:_spinner];
        [_panel addSubview:_label];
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
    CGFloat hostW = self.bounds.size.width;
    CGFloat hostH = self.bounds.size.height;
    if (hostW <= 0.0 || hostH <= 0.0) return;
    // Text metrics decide the capsule height; width is capped for 320 pt screens.
    CGFloat maxW = MIN(280.0, hostW - 32.0);
    CGSize textSize = [_label sizeThatFits:CGSizeMake(maxW - 28.0, 60.0)];
    CGFloat textW = ceil(MIN(textSize.width, maxW - 28.0));
    CGFloat textH = ceil(MIN(MAX(textSize.height, 16.0), 40.0));
    CGFloat spinnerSide = 20.0;
    CGFloat padX = 18.0;
    CGFloat padTop = 12.0;
    CGFloat padBottom = 12.0;
    CGFloat gap = _errorMode ? 0.0 : 8.0;
    CGFloat spinnerH = _errorMode ? 0.0 : spinnerSide;
    CGFloat contentW = MAX(textW, _errorMode ? 0.0 : spinnerSide);
    CGFloat panelW = MIN(maxW, MAX(128.0, contentW + padX * 2.0));
    CGFloat panelH = padTop + spinnerH + gap + textH + padBottom;
    // Centered on the player surface; for the short 180 pt landscape container
    // keep a 6 pt margin top and bottom.
    panelH = MIN(panelH, hostH - 12.0);
    CGFloat panelX = floor((hostW - panelW) / 2.0);
    CGFloat panelY = floor((hostH - panelH) / 2.0);
    _panel.frame = CGRectMake(panelX, panelY, panelW, panelH);
    CGFloat y = padTop;
    if (!_errorMode) {
        _spinner.frame = CGRectMake(floor((panelW - spinnerSide) / 2.0), y, spinnerSide, spinnerSide);
        y += spinnerSide + gap;
    } else {
        _spinner.frame = CGRectMake(floor((panelW - spinnerSide) / 2.0), 0.0, spinnerSide, spinnerSide);
    }
    _label.frame = CGRectMake(floor((panelW - textW) / 2.0), y, textW, textH);
}

- (void)setBounds:(CGRect)bounds {
    [super setBounds:bounds];
    [self setNeedsLayout];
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
