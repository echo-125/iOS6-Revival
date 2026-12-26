#import "RRLandscapeWidgets.h"
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <string.h>

static void RRWFillRoundRect(CGContextRef ctx, CGRect r, CGFloat radius, CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    CGFloat minx = CGRectGetMinX(r), midx = CGRectGetMidX(r), maxx = CGRectGetMaxX(r);
    CGFloat miny = CGRectGetMinY(r), midy = CGRectGetMidY(r), maxy = CGRectGetMaxY(r);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, minx, midy);
    CGContextAddArcToPoint(ctx, minx, miny, midx, miny, radius);
    CGContextAddArcToPoint(ctx, maxx, miny, maxx, midy, radius);
    CGContextAddArcToPoint(ctx, maxx, maxy, midx, maxy, radius);
    CGContextAddArcToPoint(ctx, minx, maxy, minx, midy, radius);
    CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx, red, green, blue, alpha);
    CGContextFillPath(ctx);
}

#pragma mark - Marquee

@interface RRLandscapeMarqueeView () {
    UILabel *_label;
    NSString *_currentText;
    UIFont *_currentFont;
    UIColor *_currentColor;
    CGSize _lastLayoutSize;
}
@end

#pragma mark - HLS rate smoothing

void RRLandscapeRateStateReset(RRLandscapeRateState *state) {
    if (!state) return;
    memset(state, 0, sizeof(*state));
}

double RRLandscapeRateStateStep(RRLandscapeRateState *state, double now,
                                long long totalBytes, NSInteger bitrateKbps) {
    if (!state) return -1.0;
    const NSInteger cap = 12;
    NSInteger last = (state->index + cap - 1) % cap;
    if (state->count > 0 && totalBytes < state->bytes[last]) {
        RRLandscapeRateStateReset(state);
    }

    // Measure the byte delta against the sample closest to four seconds ago,
    // before appending the current sample.
    if (state->count > 0 && now > state->times[last]) {
        long long oldBytes = state->bytes[last];
        double oldTime = state->times[last];
        double bestErr = 1.0e9;
        BOOL haveOld = NO;
        for (NSInteger k = 0; k < state->count; k++) {
            double age = now - state->times[k];
            // Wait until the baseline is at least 2.5s old; otherwise the
            // first HLS segment burst would be divided by a tiny window and
            // produce a misleading 100-200 KB/s spike.
            if (age < 2.5 || age > 6.0) continue;
            double err = fabs(age - 4.0);
            if (err < bestErr) {
                bestErr = err;
                oldBytes = state->bytes[k];
                oldTime = state->times[k];
                haveOld = YES;
            }
        }
        double dt = now - oldTime;
        if (haveOld && dt > 0.15) {
            double diff = (double)(totalBytes - oldBytes);
            double avg = diff > 0.0 ? (diff / dt) / 1024.0 : 0.0;
            if (avg > 0.05) {
                if (!state->hasValue) {
                    state->smoothed = avg;
                } else {
                    double alpha = 1.0 - exp(-dt / 1.5);
                    state->smoothed += alpha * (avg - state->smoothed);
                }
                state->hasValue = YES;
                state->lastProgressAt = now;
            }
        }
    }

    state->times[state->index] = now;
    state->bytes[state->index] = totalBytes;
    state->index = (state->index + 1) % cap;
    if (state->count < cap) state->count++;

    if (state->hasValue && state->smoothed > 0.05 &&
        (now - state->lastProgressAt) <= 6.0) {
        return state->smoothed;
    }
    if (bitrateKbps > 0) return (double)bitrateKbps / 8.0;
    if (state->hasValue && state->smoothed > 0.05) return state->smoothed;
    return -1.0;
}

@implementation RRLandscapeMarqueeView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        _label = [[UILabel alloc] initWithFrame:self.bounds];
        _label.backgroundColor = [UIColor clearColor];
        _label.opaque = NO;
        _label.lineBreakMode = NSLineBreakByClipping;
        _label.autoresizingMask = UIViewAutoresizingNone;
        [self addSubview:_label];
        _lastLayoutSize = CGSizeZero;
    }
    return self;
}

- (void)setText:(NSString *)text font:(UIFont *)font color:(UIColor *)color {
    [self setText:text font:font color:color alignment:NSTextAlignmentLeft];
}

- (void)setText:(NSString *)text font:(UIFont *)font color:(UIColor *)color alignment:(NSTextAlignment)alignment {
    self.textAlignment = alignment;
    NSString *newText = text ? [text copy] : @"";
    UIFont *newFont = font ?: [UIFont systemFontOfSize:12.0];
    UIColor *newColor = color ?: [UIColor whiteColor];
    BOOL changed = (![_currentText isEqualToString:newText] ||
                    ![_currentFont isEqual:newFont] || ![_currentColor isEqual:newColor] ||
                    _label.textAlignment != alignment);
    _currentText = newText;
    _currentFont = newFont;
    _currentColor = newColor;
    if (!changed && CGSizeEqualToSize(_lastLayoutSize, self.bounds.size)) return;
    _label.text = newText;
    _label.font = newFont;
    _label.textColor = newColor;
    _label.textAlignment = alignment;
    _lastLayoutSize = CGSizeZero;
    [self setNeedsLayout];
}

- (void)setTruncateWithEllipsis:(BOOL)truncateWithEllipsis {
    if (_truncateWithEllipsis == truncateWithEllipsis) return;
    _truncateWithEllipsis = truncateWithEllipsis;
    _lastLayoutSize = CGSizeZero;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize b = self.bounds.size;
    if (b.width < 1.0 || b.height < 1.0) return;
    if (CGSizeEqualToSize(_lastLayoutSize, b) && _label.text.length > 0) return;
    _lastLayoutSize = b;

    UILabel *lab = _label;
    [lab.layer removeAllAnimations];
    lab.frame = CGRectMake(0, 0, b.width, b.height);
    lab.textAlignment = self.textAlignment;
    lab.lineBreakMode = NSLineBreakByTruncatingTail;

    if (_truncateWithEllipsis) return;

    NSString *txt = _currentText ?: @"";
    UIFont *font = _currentFont ?: [UIFont systemFontOfSize:12.0];
    CGSize ts = [txt sizeWithFont:font];
    if ([txt length] > 0 && ts.width > b.width + 1.0) {
        CGFloat labelW = ts.width + 24.0;
        lab.lineBreakMode = NSLineBreakByClipping;
        lab.textAlignment = NSTextAlignmentLeft;
        lab.frame = CGRectMake(0, 0, labelW, b.height);
        CGFloat travel = labelW + b.width;
        NSTimeInterval dur = MAX(4.5, (NSTimeInterval)(travel / 30.0));
        // Animate the presentation layer only via transform.translation.x.
        // UIView frame animations mutate the model layer immediately, which
        // makes renderInContext: (used for screenshots) capture the label at
        // -labelW outside the clipped viewport.
        CABasicAnimation *scroll = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
        scroll.fromValue = @(0.0);
        scroll.toValue = @(-travel);
        scroll.duration = dur;
        scroll.beginTime = CACurrentMediaTime() + 0.35;
        scroll.repeatCount = HUGE_VALF;
        scroll.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionLinear];
        scroll.removedOnCompletion = NO;
        [lab.layer addAnimation:scroll forKey:@"RRLandscapeMarqueeScroll"];
    }
}

- (void)setFrame:(CGRect)frame {
    CGSize old = self.bounds.size;
    [super setFrame:frame];
    if (!CGSizeEqualToSize(old, self.bounds.size)) {
        _lastLayoutSize = CGSizeZero;
        [self setNeedsLayout];
    }
}

@end

#pragma mark - Bar Meter

@interface RRLandscapeBarMeterView () {
    CGFloat _levels[16];
    CGFloat _maxBarLevel;
}
@property (nonatomic, readwrite) NSInteger barCount;
@property (nonatomic, readwrite) RRLandscapeMeterStyle meterStyle;
@property (nonatomic, readwrite) CGFloat maxBarLevel;
@end

@implementation RRLandscapeBarMeterView

- (instancetype)initWithFrame:(CGRect)frame barCount:(NSInteger)count style:(RRLandscapeMeterStyle)style {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        _barCount = MAX(1, MIN(16, count));
        _meterStyle = style;
        for (NSInteger i = 0; i < 16; i++) _levels[i] = 0.0;
    }
    return self;
}

- (void)resetMeter {
    for (NSInteger i = 0; i < 16; i++) _levels[i] = 0.0;
    _maxBarLevel = 0.0;
    [self setNeedsDisplay];
}

- (void)updateEnergy:(CGFloat)energy loading:(BOOL)loading tick:(NSInteger)tick {
    NSInteger n = _barCount;
    if (n > 16) n = 16;
    if (loading) {
        double cycle = 1.6;
        double t = (double)(tick % 32) / 32.0;
        double phase = fmod(t / cycle + 0.0, 1.0);
        (void)t; (void)phase;
        double tri = ((tick % 32) < 16) ? ((double)(tick % 32) / 16.0) : ((double)(32 - (tick % 32)) / 16.0);
        double pos = tri * (double)(n - 1);
        for (NSInteger i = 0; i < n; i++) {
            double d = (double)i - pos;
            double g = exp(-(d * d) / 1.15);
            _levels[i] = (CGFloat)(0.18 + 0.82 * g);
        }
    } else if (energy > 0.0) {
        static const float sens[16] = {0.66f,0.82f,1.00f,1.16f,1.34f,0.74f,0.90f,1.08f,1.24f,1.42f,
                                       0.70f,0.88f,1.04f,1.20f,1.36f,1.50f};
        static const float phase[16] = {0.0f,0.8f,1.6f,2.4f,3.2f,4.0f,4.8f,5.6f,6.4f,7.2f,
                                        0.4f,1.2f,2.0f,2.8f,3.6f,4.4f};
        CGFloat e = MAX(0.0f, MIN(1.0f, energy));
        for (NSInteger i = 0; i < n; i++) {
            float wobble = 0.72f + 0.28f * sinf((float)tick * 0.31f + phase[i] + (float)e * 5.0f);
            CGFloat target = e * sens[i] * wobble;
            if (target < 0.0f) target = 0.0f;
            if (target > 1.0f) target = 1.0f;
            CGFloat old = _levels[i];
            if (target > old) _levels[i] = old + (target - old) * 0.62f;
            else _levels[i] = old + (target - old) * 0.085f;
            if (_levels[i] < 0.015f) _levels[i] = 0.0f;
        }
    } else {
        for (NSInteger i = 0; i < n; i++) {
            _levels[i] *= 0.80f;
            if (_levels[i] < 0.015f) _levels[i] = 0.0f;
        }
    }
    CGFloat mx = 0.0;
    for (NSInteger i = 0; i < n; i++) if (_levels[i] > mx) mx = _levels[i];
    _maxBarLevel = mx;
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    NSInteger n = MIN(_barCount, (NSInteger)16);
    if (n < 1 || w < 2.0 || h < 2.0) return;
    CGFloat gap = 4.0;
    CGFloat barW = (w - gap * (CGFloat)(n - 1)) / (CGFloat)n;
    if (barW < 1.0) { gap = 1.0; barW = (w - gap * (CGFloat)(n - 1)) / (CGFloat)n; }

    for (NSInteger i = 0; i < n; i++) {
        CGFloat x = (CGFloat)i * (barW + gap);
        CGFloat lv = MAX(0.0f, MIN(1.0f, _levels[i]));
        if (_meterStyle == RRLandscapeMeterStyleGradient) {
            CGFloat bh = MAX(0.0, lv * h);
            if (bh < 0.4) continue;
            CGFloat red = 0.26f, green = 0.86f, blue = 0.42f;
            if (lv > 0.72f) { red = 1.0f; green = 0.62f; blue = 0.18f; }
            else if (lv > 0.38f) { red = 0.74f; green = 0.92f; blue = 0.30f; }
            CGContextSetRGBFillColor(ctx, red * 0.72f, green * 0.72f, blue * 0.72f, 0.98f);
            CGContextFillRect(ctx, CGRectMake(x, h - bh, barW, bh));
            CGContextSetRGBFillColor(ctx, red, green, blue, 0.98f);
            CGContextFillRect(ctx, CGRectMake(x, h - bh, barW, MAX(0.0, bh - 1.2)));
            CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.24);
            CGContextFillRect(ctx, CGRectMake(x, h - bh, barW, 0.6));
        } else if (_meterStyle == RRLandscapeMeterStyleWarmBlocks) {
            NSInteger blocks = 4;
            CGFloat bgap = 1.5;
            CGFloat blockH = (h - bgap * (CGFloat)(blocks - 1)) / (CGFloat)blocks;
            NSInteger lit = (NSInteger)lroundf(lv * (CGFloat)blocks);
            for (NSInteger b = 0; b < blocks; b++) {
                CGFloat by = h - (CGFloat)(b + 1) * blockH - (CGFloat)b * bgap;
                BOOL on = (b < lit);
                CGFloat r = (b == blocks - 1) ? 0.91f : 0.95f;
                CGFloat g = (b == blocks - 1) ? 0.29f : 0.80f;
                CGFloat bl = (b == blocks - 1) ? 0.15f : 0.38f;
                if (on) CGContextSetRGBFillColor(ctx, r, g, bl, 0.98f);
                else CGContextSetRGBFillColor(ctx, 0.20f, 0.19f, 0.17f, 0.22f);
                CGContextFillRect(ctx, CGRectMake(x, by, barW, MAX(0.5, blockH - 0.3)));
            }
        } else {
            NSInteger blocks = 5;
            CGFloat bgap = 1.0;
            CGFloat blockH = (h - bgap * (CGFloat)(blocks - 1)) / (CGFloat)blocks;
            NSInteger lit = (NSInteger)lroundf(lv * (CGFloat)blocks);
            for (NSInteger b = 0; b < blocks; b++) {
                CGFloat by = h - (CGFloat)(b + 1) * blockH - (CGFloat)b * bgap;
                if (b < lit) CGContextSetRGBFillColor(ctx, 0.086f, 0.133f, 0.071f, 0.96f);
                else CGContextSetRGBFillColor(ctx, 0.086f, 0.133f, 0.071f, 0.10f);
                CGContextFillRect(ctx, CGRectMake(x, by, barW, MAX(0.5, blockH - 0.2)));
            }
        }
    }
}

@end

#pragma mark - Buffer Bar

@interface RRLandscapeBufferView () {
    NSInteger _segments;
    CGFloat _fraction;
    UIColor *_fillColor;
}
@property (nonatomic, readwrite) CGFloat fillFraction;
@end

@implementation RRLandscapeBufferView

- (instancetype)initWithFrame:(CGRect)frame segments:(NSInteger)segments {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.clipsToBounds = YES;
        self.userInteractionEnabled = NO;
        _segments = segments;
        _fraction = 0.0;
        self.trackColor = [UIColor colorWithRed:0.08 green:0.10 blue:0.13 alpha:0.90];
    }
    return self;
}

- (void)setTrackColor:(UIColor *)trackColor {
    _trackColor = trackColor;
    [self setNeedsDisplay];
}

- (void)updateFraction:(CGFloat)fraction color:(UIColor *)color {
    CGFloat f = MAX(0.0f, MIN(1.0f, fraction));
    if (fabs(f - _fraction) < 0.002 && color == _fillColor) return;
    _fraction = f;
    self.fillFraction = f;
    _fillColor = color ?: [UIColor colorWithRed:0.22 green:0.86 blue:0.38 alpha:0.95];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w < 1.0 || h < 0.5) return;
    UIColor *tc = self.trackColor ?: [UIColor colorWithRed:0.08 green:0.10 blue:0.13 alpha:0.9];
    UIColor *fc = _fillColor ?: [UIColor colorWithRed:0.22 green:0.86 blue:0.38 alpha:0.95];
    if (_segments <= 0) {
        CGContextSetFillColorWithColor(ctx, tc.CGColor);
        CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
        if (_fraction > 0.0) {
            CGContextSetFillColorWithColor(ctx, fc.CGColor);
            CGContextFillRect(ctx, CGRectMake(0, 0, w * _fraction, h));
            CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.22);
            CGContextFillRect(ctx, CGRectMake(0, 0, w * _fraction, 0.5));
        }
        return;
    }
    NSInteger n = MAX(1, _segments);
    CGFloat blockW = w / (CGFloat)n;
    NSInteger lit = (NSInteger)lroundf(_fraction * (CGFloat)n);
    for (NSInteger i = 0; i < n; i++) {
        CGRect br = CGRectMake((CGFloat)i * blockW, 0, MAX(0.5, blockW - 0.8), h);
        if (i < lit) CGContextSetFillColorWithColor(ctx, fc.CGColor);
        else CGContextSetFillColorWithColor(ctx, tc.CGColor);
        CGContextFillRect(ctx, br);
    }
}

@end

#pragma mark - Seven Segment LCD

@interface RRLandscapeSevenSegView () {
    NSString *_displayText;
    BOOL _loading;
    BOOL _blinkOn;
}
@end

@implementation RRLandscapeSevenSegView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        _blinkOn = YES;
    }
    return self;
}

- (void)setDisplayText:(NSString *)displayText {
    NSString *s = displayText ? [displayText copy] : @"";
    if ([_displayText isEqualToString:s]) return;
    _displayText = s;
    [self setNeedsDisplay];
}

- (NSString *)displayText { return _displayText; }

- (void)setLoading:(BOOL)loading {
    if (_loading == loading) return;
    _loading = loading;
    [self setNeedsDisplay];
}

- (void)setBlinkOn:(BOOL)blinkOn {
    if (_blinkOn == blinkOn) return;
    _blinkOn = blinkOn;
    [self setNeedsDisplay];
}

static unsigned char RRSevenSegMask(unichar c) {
    switch (c) {
        case '0': return 0x3F; // a b c d e f
        case '1': return 0x06; // b c
        case '2': return 0x5B; // a b g e d
        case '3': return 0x4F; // a b g c d
        case '4': return 0x66; // f g b c
        case '5': return 0x6D; // a f g c d
        case '6': return 0x7D; // a f g e c d
        case '7': return 0x07; // a b c
        case '8': return 0x7F; // all
        case '9': return 0x6F; // a b c d f g
        default: return 0;
    }
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGFloat W = self.bounds.size.width;
    CGFloat H = self.bounds.size.height;
    if (W < 20.0 || H < 10.0) return;

    const CGFloat inkR = 0.086f, inkG = 0.133f, inkB = 0.071f; // #162212
    CGFloat digitW = 24.0, digitH = MIN(38.0, H - 4.0), gap = 4.0, dotW = 6.0;
    CGFloat total = digitW * 5.0 + dotW + gap * 5.0; // 146
    CGFloat startX = (W - (total + 36.0)) * 0.5;
    if (startX < 2.0) startX = 2.0;
    CGFloat y0 = (H - digitH) * 0.5;

    NSString *src = _loading ? @"---.--" : (_displayText ?: @"---.--");
    if (!_loading && [src length] == 5) src = [@" " stringByAppendingString:src];
    if ([src length] != 6) src = @"---.--";

    CGFloat alphaScale = _loading ? (_blinkOn ? 1.0 : 0.22) : 1.0;

    for (NSInteger i = 0; i < 6; i++) {
        unichar c = [src characterAtIndex:(NSUInteger)i];
        CGFloat sx = startX;
        if (i == 0) sx = startX;
        else if (i == 1) sx = startX + (digitW + gap);
        else if (i == 2) sx = startX + 2.0 * (digitW + gap);
        else if (i == 3) sx = startX + 3.0 * (digitW + gap);
        else if (i == 4) sx = startX + 3.0 * (digitW + gap) + dotW + gap;
        else sx = startX + 4.0 * (digitW + gap) + dotW + gap;

        if (c == '.') {
            CGFloat d = 5.0;
            RRWFillRoundRect(ctx, CGRectMake(sx + 0.5, y0 + digitH - d, d, d), 1.4, inkR, inkG, inkB, alphaScale);
            continue;
        }
        if (c == '-') {
            CGRect gr = CGRectMake(sx + digitW * 0.18, y0 + digitH * 0.5 - 2.0, digitW * 0.64, 4.0);
            RRWFillRoundRect(ctx, gr, 1.4, inkR, inkG, inkB, alphaScale);
            continue;
        }
        unsigned char mask = RRSevenSegMask(c);
        if (mask == 0) continue;
        CGFloat t = 4.3;
        CGFloat halfH = digitH * 0.5;
        CGRect segs[7];
        segs[0] = CGRectMake(sx + t, y0, digitW - 2.0 * t, t); // a
        segs[1] = CGRectMake(sx + digitW - t, y0 + t, t, halfH - t - 0.8); // b
        segs[2] = CGRectMake(sx + digitW - t, y0 + halfH + 0.8, t, halfH - t - 0.8); // c
        segs[3] = CGRectMake(sx + t, y0 + digitH - t, digitW - 2.0 * t, t); // d
        segs[4] = CGRectMake(sx, y0 + halfH + 0.8, t, halfH - t - 0.8); // e
        segs[5] = CGRectMake(sx, y0 + t, t, halfH - t - 0.8); // f
        segs[6] = CGRectMake(sx + t, y0 + halfH - t * 0.5, digitW - 2.0 * t, t); // g
        // faint unlit ghosts
        for (int s = 0; s < 7; s++) {
            RRWFillRoundRect(ctx, segs[s], 1.3, inkR, inkG, inkB, 0.065);
        }
        for (int s = 0; s < 7; s++) {
            if (mask & (1u << s)) {
                RRWFillRoundRect(ctx, segs[s], 1.3, inkR, inkG, inkB, 1.0);
            }
        }
    }

    UIFont *mf = [UIFont boldSystemFontOfSize:10.0];
    NSString *mhz = @"MHz";
    CGSize ms = [mhz sizeWithFont:mf];
    CGContextSetRGBFillColor(ctx, inkR, inkG, inkB, 0.94);
    [mhz drawAtPoint:CGPointMake(startX + total + 8.0, (H - ms.height) * 0.5) withFont:mf];
}

@end

#pragma mark - LCD Status Blocks

@interface RRLandscapeLCDStatusView () {
    BOOL _playing;
    BOOL _hasICY;
    NSInteger _sleepSeconds;
}
@end

@implementation RRLandscapeLCDStatusView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
    }
    return self;
}

- (void)setPlaying:(BOOL)playing { if (_playing == playing) return; _playing = playing; [self setNeedsDisplay]; }
- (void)setHasICY:(BOOL)hasICY { if (_hasICY == hasICY) return; _hasICY = hasICY; [self setNeedsDisplay]; }
- (void)setSleepSeconds:(NSInteger)seconds { if (_sleepSeconds == seconds) return; _sleepSeconds = seconds; [self setNeedsDisplay]; }

- (void)drawRect:(CGRect)rect {
    (void)rect;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    NSMutableArray *items = [NSMutableArray array];
    [items addObject:@"FM"];
    if (_playing) [items addObject:@"STEREO"];
    if (_hasICY) [items addObject:@"ICY"];
    if (_sleepSeconds > 0) {
        [items addObject:[NSString stringWithFormat:@"SLEEP %ld:%02ld", (long)(_sleepSeconds / 60), (long)(_sleepSeconds % 60)]];
    }
    UIFont *font = [UIFont boldSystemFontOfSize:8.0];
    CGFloat x = 0.0;
    CGFloat h = MIN(12.0, self.bounds.size.height);
    CGFloat y = (self.bounds.size.height - h) * 0.5;
    for (NSString *s in items) {
        CGSize ts = [s sizeWithFont:font];
        CGFloat bw = ceilf(ts.width) + 7.0;
        if (x + bw > self.bounds.size.width) break;
        CGFloat alpha = ([s isEqualToString:@"FM"] && !_playing) ? 0.55 : 0.96;
        RRWFillRoundRect(ctx, CGRectMake(x, y, bw, h), 1.4, 0.086f, 0.133f, 0.071f, alpha);
        CGContextSetRGBFillColor(ctx, 0.61f, 0.74f, 0.55f, 1.0f);
        [s drawAtPoint:CGPointMake(x + 3.5, y + (h - ts.height) * 0.5) withFont:font];
        x += bw + 4.0;
    }
}

@end

#pragma mark - Scan Dots

@interface RRLandscapeScanDotsView () {
    BOOL _scanning;
    CGFloat _phase;
}
@end

@implementation RRLandscapeScanDotsView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.userInteractionEnabled = NO;
    }
    return self;
}

- (void)setScanning:(BOOL)scanning {
    if (_scanning == scanning) return;
    _scanning = scanning;
    [self setNeedsDisplay];
}

- (void)setPhase:(CGFloat)phase {
    CGFloat p = phase - floorf(phase);
    if (fabs(p - _phase) < 0.002) return;
    _phase = p;
    if (_scanning) [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    (void)rect;
    if (!_scanning) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    NSInteger n = 8;
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    CGFloat margin = 2.0;
    CGFloat spacing = (w - margin * 2.0) / (CGFloat)(n - 1);
    double tri = (_phase < 0.5) ? (_phase * 2.0) : ((1.0 - _phase) * 2.0);
    double pos = tri * (double)(n - 1);
    for (NSInteger i = 0; i < n; i++) {
        double d = (double)i - pos;
        double g = exp(-(d * d) / 1.3);
        CGFloat r = (CGFloat)(1.2 + 1.7 * g);
        CGFloat cx = margin + (CGFloat)i * spacing;
        CGFloat cy = h * 0.5f;
        CGContextSetRGBFillColor(ctx, 0.36f, 0.88f, 1.0f, (CGFloat)(0.18 + 0.35 * g));
        CGContextFillEllipseInRect(ctx, CGRectMake(cx - r * 1.7, cy - r * 1.7, r * 3.4, r * 3.4));
        CGContextSetRGBFillColor(ctx, 0.55f, 0.94f, 1.0f, (CGFloat)(0.30 + 0.70 * g));
        CGContextFillEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2.0, r * 2.0));
        CGContextSetRGBFillColor(ctx, 1.0f, 1.0f, 1.0f, (CGFloat)(0.25 + 0.55 * g));
        CGContextFillEllipseInRect(ctx, CGRectMake(cx - r * 0.35, cy - r * 0.45, r * 0.7, r * 0.6));
    }
}

@end
