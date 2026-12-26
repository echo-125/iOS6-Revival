#import "RRWaveMapViewController.h"
#import "RRTheme.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRPreferences.h"
#import "RRAudioEngine.h"
#import "RRImageCache.h"
#import "RRLogger.h"
#import "RRSettingsViewController.h"
#import "RRStationListViewController.h"
#import <QuartzCore/QuartzCore.h>
#include <stdlib.h>

NSString *const RRDidEnterImmersiveLandscapeNotification = @"RRDidEnterImmersiveLandscapeNotification";

static const CGFloat kRRMapLogicalW = 320.0;
static const CGFloat kRRMapLogicalH = 321.0;
static const CGFloat kRRMapRowH = 48.0;

// 3-detent bottom sheet constants
static const CGFloat kRRSheetHandleH = 34.0;
static const CGFloat kRRSheetFilterH = 26.0;
static const CGFloat kRRSheetHeaderTotalH = 60.0; // handle (34) + filter (26)
static const CGFloat kRRSheetMinH = 34.0;         // Minimized: only handle bar
static const CGFloat kRRSheetHalfH = 156.0;       // Half: 34 + 26 + 96 (2 full 48pt rows)
static const CGFloat kRRSheetFullTopY = 28.0;     // Full: 28pt top map peek
static const CGFloat kRRSheetShadowH = 8.0;
static const CGFloat kRRSheetSnapVelocity = 260.0;

// 1:1 zoomed vector focus canvas (720x642 px @2x => ~1.85 MB decoded)
static const CGFloat kRRFocusPadX = 20.0;
static const CGFloat kRRFocusCanvasW = 360.0; // 320 + 2 * 20
static const CGFloat kRRFocusCanvasH = 321.0;

// Seamless deep ocean fallback color (#0A111A)
static UIColor *RROceanFallbackColor(void) {
    return [UIColor colorWithRed:10.0/255.0 green:17.0/255.0 blue:26.0/255.0 alpha:1.0];
}

#pragma mark - Pre-baked Sheet Textures (Zero Offscreen Shadows)

static UIImage *RRSheetTopShadowImage(void) {
    static UIImage *sImg = nil;
    if (sImg) return sImg;
    CGSize sz = CGSizeMake(kRRMapLogicalW, kRRSheetShadowH);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[8] = {
            0.0, 0.0, 0.0, 0.0,
            0.0, 0.0, 0.0, 0.42
        };
        CGFloat locs[2] = {0.0, 1.0};
        CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
        CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, 0), CGPointMake(0, sz.height), 0);
        CGGradientRelease(grad);
        CGColorSpaceRelease(cs);
    }
    sImg = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return sImg;
}

static UIImage *RRSheetHandleBarImage(void) {
    static UIImage *sImg = nil;
    if (sImg) return sImg;
    CGSize sz = CGSizeMake(kRRMapLogicalW, kRRSheetHandleH);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        // Dark gunmetal brushed gradient
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat comps[12] = {
            54.0/255.0, 60.0/255.0, 69.0/255.0, 1.0,
            34.0/255.0, 39.0/255.0, 46.0/255.0, 1.0,
            24.0/255.0, 28.0/255.0, 34.0/255.0, 1.0
        };
        CGFloat locs[3] = {0.0, 0.52, 1.0};
        CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
        CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, 0), CGPointMake(0, sz.height), 0);
        CGGradientRelease(grad);
        CGColorSpaceRelease(cs);

        // Subtle horizontal brushed-metal hairlines
        for (CGFloat y = 2.0; y < sz.height - 1.0; y += 2.0) {
            CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, (fmodf(y, 4.0) < 2.0) ? 0.028 : 0.012);
            CGContextFillRect(ctx, CGRectMake(0, y, sz.width, 0.5));
        }
        // Top 1px warm specular highlight line
        CGContextSetRGBFillColor(ctx, 0.78, 0.65, 0.38, 0.72);
        CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, 0.5));
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.16);
        CGContextFillRect(ctx, CGRectMake(0, 0.5, sz.width, 0.5));

        // Centered 32x4pt recessed metal grip groove
        CGRect grip = CGRectMake((sz.width - 32.0) * 0.5, 4.0, 32.0, 4.0);
        UIBezierPath *gp = [UIBezierPath bezierPathWithRoundedRect:grip cornerRadius:2.0];
        CGContextSetRGBFillColor(ctx, 0.06, 0.07, 0.09, 0.88);
        [gp fill];
        // Bottom lip specular highlight on recessed groove
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.22);
        CGContextFillRect(ctx, CGRectMake(grip.origin.x + 2.0, CGRectGetMaxY(grip), grip.size.width - 4.0, 0.5));

        // Bottom crisp seam
        CGContextSetRGBFillColor(ctx, 0.04, 0.05, 0.07, 0.90);
        CGContextFillRect(ctx, CGRectMake(0, sz.height - 0.5, sz.width, 0.5));
    }
    sImg = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return sImg;
}

static UIImage *RRSheetArrowIcon(BOOL pointDown) {
    CGSize sz = CGSizeMake(12.0, 10.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx) {
        CGContextSetShouldAntialias(ctx, true);
        CGContextBeginPath(ctx);
        if (pointDown) {
            CGContextMoveToPoint(ctx, 2.0, 3.0);
            CGContextAddLineToPoint(ctx, 10.0, 3.0);
            CGContextAddLineToPoint(ctx, 6.0, 7.6);
        } else {
            CGContextMoveToPoint(ctx, 6.0, 2.4);
            CGContextAddLineToPoint(ctx, 10.0, 7.0);
            CGContextAddLineToPoint(ctx, 2.0, 7.0);
        }
        CGContextClosePath(ctx);
        CGContextSetRGBFillColor(ctx, 0.92, 0.94, 0.98, 0.95);
        CGContextFillPath(ctx);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Beacon View

@interface RRWaveBeaconView : UIView {
    UIView *_ringView;
    UIView *_coreView;
    BOOL _animating;
}
@property (nonatomic, readonly) BOOL isAnimating;
- (void)startPulsing;
- (void)stopPulsing;
@end

@implementation RRWaveBeaconView

- (BOOL)isAnimating { return _animating; }

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        _ringView = [[UIView alloc] initWithFrame:CGRectMake(2, 2, frame.size.width - 4, frame.size.height - 4)];
        _ringView.layer.cornerRadius = (frame.size.width - 4) * 0.5;
        _ringView.layer.borderWidth = 1.6;
        _ringView.layer.borderColor = [UIColor colorWithRed:1.0 green:0.76 blue:0.26 alpha:0.96].CGColor;
        _ringView.backgroundColor = [UIColor colorWithRed:1.0 green:0.74 blue:0.22 alpha:0.20];
        [self addSubview:_ringView];

        CGFloat cs = 8.0;
        _coreView = [[UIView alloc] initWithFrame:CGRectMake((frame.size.width - cs) * 0.5, (frame.size.height - cs) * 0.5, cs, cs)];
        _coreView.layer.cornerRadius = cs * 0.5;
        _coreView.backgroundColor = [UIColor colorWithRed:1.0 green:0.80 blue:0.28 alpha:1.0];
        _coreView.layer.borderWidth = 1.0;
        _coreView.layer.borderColor = [UIColor whiteColor].CGColor;
        [self addSubview:_coreView];
    }
    return self;
}

- (void)startPulsing {
    if (_animating) return;
    _animating = YES;
    self.hidden = NO;

    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform.scale"];
    scale.fromValue = @(0.48);
    scale.toValue = @(1.58);

    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @(0.92);
    fade.toValue = @(0.0);

    CAAnimationGroup *grp = [CAAnimationGroup animation];
    grp.animations = @[scale, fade];
    grp.duration = 1.8;
    grp.repeatCount = HUGE_VALF;
    grp.removedOnCompletion = NO;
    grp.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [_ringView.layer addAnimation:grp forKey:@"rr_beacon_pulse"];
}

- (void)stopPulsing {
    _animating = NO;
    [_ringView.layer removeAllAnimations];
    self.hidden = YES;
}

@end

#pragma mark - Compact 48pt Map Station Cell

@interface RRMapStationCell : UITableViewCell {
    UIImageView *_iconView;
    UILabel *_nameLabel;
    UILabel *_subLabel;
    UILabel *_badgeLabel;
    UIImageView *_ledView;
    NSString *_boundUUID;
    NSString *_boundIconURL;
}
- (void)configureWithStation:(RRStation *)station row:(NSInteger)row isPlaying:(BOOL)playing isLoading:(BOOL)loading;
@end

@implementation RRMapStationCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.opaque = YES;
        self.contentView.opaque = YES;
        self.selectionStyle = UITableViewCellSelectionStyleGray;

        _iconView = [[UIImageView alloc] initWithFrame:CGRectMake(8, 6, 36, 36)];
        _iconView.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_iconView];

        _nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(52, 6, 204, 19)];
        _nameLabel.font = [UIFont boldSystemFontOfSize:13.0];
        _nameLabel.textColor = [RRTheme primaryTextColor];
        _nameLabel.backgroundColor = [UIColor clearColor];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_nameLabel];

        _subLabel = [[UILabel alloc] initWithFrame:CGRectMake(52, 26, 204, 15)];
        _subLabel.font = [UIFont systemFontOfSize:10.5];
        _subLabel.textColor = [RRTheme secondaryTextColor];
        _subLabel.backgroundColor = [UIColor clearColor];
        _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subLabel];

        _badgeLabel = [[UILabel alloc] initWithFrame:CGRectMake(258, 15, 40, 18)];
        _badgeLabel.font = [UIFont boldSystemFontOfSize:9.0];
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.layer.cornerRadius = 3.0;
        _badgeLabel.clipsToBounds = YES;
        [self.contentView addSubview:_badgeLabel];

        _ledView = [[UIImageView alloc] initWithFrame:CGRectMake(302, 19, 10, 10)];
        _ledView.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_ledView];

        UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0, kRRMapRowH - 1.0, 320, 1.0)];
        sep.backgroundColor = [RRTheme separatorColor];
        [self.contentView addSubview:sep];
    }
    return self;
}

- (void)configureWithStation:(RRStation *)station row:(NSInteger)row isPlaying:(BOOL)playing isLoading:(BOOL)loading {
    UIColor *bg = (row % 2 == 0) ? [RRTheme rowColorEven] : [RRTheme rowColorOdd];
    self.backgroundColor = bg;
    self.contentView.backgroundColor = bg;
    _nameLabel.text = station.name ?: @"未命名电台";
    _subLabel.text = [station subtitleSummary];

    if (playing) {
        _badgeLabel.text = @"直播中";
        _badgeLabel.textColor = [UIColor whiteColor];
        _badgeLabel.backgroundColor = [UIColor colorWithRed:0.18 green:0.66 blue:0.32 alpha:1.0];
        _ledView.image = [RRTheme ledImageForState:0];
    } else if (loading) {
        _badgeLabel.text = @"连接中";
        _badgeLabel.textColor = [UIColor colorWithRed:0.36 green:0.22 blue:0.04 alpha:1.0];
        _badgeLabel.backgroundColor = [UIColor colorWithRed:0.98 green:0.78 blue:0.32 alpha:1.0];
        _ledView.image = [RRTheme ledImageForState:1];
    } else if (station.hls) {
        _badgeLabel.text = @"HLS";
        _badgeLabel.textColor = [UIColor colorWithRed:0.24 green:0.38 blue:0.56 alpha:1.0];
        _badgeLabel.backgroundColor = [UIColor colorWithRed:0.86 green:0.90 blue:0.95 alpha:1.0];
        _ledView.image = [RRTheme ledImageForState:3];
    } else {
        _badgeLabel.text = @"直连";
        _badgeLabel.textColor = [UIColor colorWithRed:0.14 green:0.46 blue:0.26 alpha:1.0];
        _badgeLabel.backgroundColor = [UIColor colorWithRed:0.84 green:0.94 blue:0.88 alpha:1.0];
        _ledView.image = [RRTheme ledImageForState:3];
    }

    NSString *uuid = station.stationUUID ?: [station normalizedURLKey];
    NSString *fav = station.faviconURL ?: @"";
    if (![_boundUUID isEqualToString:uuid] || ![_boundIconURL isEqualToString:fav]) {
        _boundUUID = [uuid copy];
        _boundIconURL = [fav copy];
        _iconView.image = [RRTheme stationPlaceholderBadgeForKey:station.name ?: @"R" size:36.0];
        if ([fav length] > 0) {
            __weak RRMapStationCell *weakSelf = self;
            [[RRImageCache sharedCache] loadIconForURL:fav size:36.0 completion:^(UIImage *img, NSString *urlStr) {
                RRMapStationCell *ss = weakSelf;
                if (ss && img && [ss->_boundUUID isEqualToString:uuid] && [ss->_boundIconURL isEqualToString:urlStr]) {
                    ss->_iconView.image = img;
                }
            }];
        }
    }
}

@end

#pragma mark - Skeuomorphic 3-Detent Bottom Sheet View

@interface RRMapBottomSheetView : UIView
@property (nonatomic, strong) UIImageView *shadowStrip;
@property (nonatomic, strong) UIView *handleBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *drillChinaBtn;
@property (nonatomic, strong) UIButton *randomBtn;
@property (nonatomic, strong) UIButton *expandBtn;
@property (nonatomic, strong) UIView *filterBar;
@property (nonatomic, strong) NSArray *filterButtons;
@property (nonatomic, strong) UITableView *tableView;
- (void)layoutContentForHeight:(CGFloat)sheetH showChinaDrill:(BOOL)showChinaDrill;
- (void)setArrowPointDown:(BOOL)pointDown;
- (void)setSelectedFilterIndex:(NSInteger)idx;
@end

@implementation RRMapBottomSheetView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.opaque = YES;
        self.clipsToBounds = NO; // allow pre-baked -8pt gradient shadow strip above top edge
        self.backgroundColor = [RRTheme listBackgroundColor];

        // Pre-baked 320x8pt transparent -> black alpha 0.42 gradient strip (zero layer.shadowOpacity!)
        _shadowStrip = [[UIImageView alloc] initWithFrame:CGRectMake(0, -kRRSheetShadowH, kRRMapLogicalW, kRRSheetShadowH)];
        _shadowStrip.image = RRSheetTopShadowImage();
        _shadowStrip.userInteractionEnabled = NO;
        [self addSubview:_shadowStrip];

        // Handle bar (h = 34pt)
        _handleBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, kRRSheetHandleH)];
        _handleBar.backgroundColor = [UIColor colorWithRed:0.13 green:0.15 blue:0.19 alpha:1.0];
        _handleBar.opaque = YES;
        [self addSubview:_handleBar];

        UIImageView *handleBg = [[UIImageView alloc] initWithFrame:_handleBar.bounds];
        handleBg.image = RRSheetHandleBarImage();
        handleBg.userInteractionEnabled = NO;
        [_handleBar addSubview:handleBg];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 10, 224, 20)];
        _titleLabel.backgroundColor = [UIColor clearColor];
        _titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.text = @"国家总台 · 41台";
        [_handleBar addSubview:_titleLabel];

        _drillChinaBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _drillChinaBtn.frame = CGRectMake(170, 9, 72, 22);
        [_drillChinaBtn setBackgroundImage:[RRTheme mapPillImageSelected:YES size:CGSizeMake(72, 22)] forState:UIControlStateNormal];
        [_drillChinaBtn setTitle:@"中国省图 ›" forState:UIControlStateNormal];
        [_drillChinaBtn setTitleColor:[UIColor colorWithRed:0.22 green:0.14 blue:0.03 alpha:1.0] forState:UIControlStateNormal];
        _drillChinaBtn.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
        _drillChinaBtn.hidden = YES;
        [_handleBar addSubview:_drillChinaBtn];

        _randomBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _randomBtn.frame = CGRectMake(250, 7, 28, 24);
        [_randomBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(28, 24)] forState:UIControlStateNormal];
        [_randomBtn setImage:[RRTheme diceIconImageOfSize:14.0 dark:NO] forState:UIControlStateNormal];
        _randomBtn.accessibilityLabel = @"随机播放";
        [_handleBar addSubview:_randomBtn];

        _expandBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _expandBtn.frame = CGRectMake(284, 7, 28, 24);
        [_expandBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(28, 24)] forState:UIControlStateNormal];
        [_expandBtn setImage:RRSheetArrowIcon(NO) forState:UIControlStateNormal];
        _expandBtn.accessibilityLabel = @"切换抽屉档位";
        [_handleBar addSubview:_expandBtn];

        // Independent filter sub-bar (y = 34..60, h = 26pt)
        _filterBar = [[UIView alloc] initWithFrame:CGRectMake(0, kRRSheetHandleH, kRRMapLogicalW, kRRSheetFilterH)];
        _filterBar.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.17 alpha:1.0];
        _filterBar.opaque = YES;
        [self addSubview:_filterBar];

        UIView *fBotLine = [[UIView alloc] initWithFrame:CGRectMake(0, kRRSheetFilterH - 1.0, kRRMapLogicalW, 1.0)];
        fBotLine.backgroundColor = [UIColor colorWithRed:0.04 green:0.05 blue:0.08 alpha:0.95];
        [_filterBar addSubview:fBotLine];

        NSArray *titles = @[@"全", @"音", @"新", @"交"];
        NSMutableArray *fBtns = [NSMutableArray array];
        CGFloat bw = 71.0, bh = 20.0, gap = 4.0, startX = 12.0;
        for (NSInteger i = 0; i < 4; i++) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
            b.frame = CGRectMake(startX + (CGFloat)i * (bw + gap), 3.0, bw, bh);
            b.tag = i;
            [b setTitle:titles[(NSUInteger)i] forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
            [_filterBar addSubview:b];
            [fBtns addObject:b];
        }
        _filterButtons = [fBtns copy];
        [self setSelectedFilterIndex:0];

        // Station list table (y = 60..sheetH)
        CGFloat initTableH = MAX(0.0, frame.size.height - kRRSheetHeaderTotalH);
        _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, kRRSheetHeaderTotalH, kRRMapLogicalW, initTableH) style:UITableViewStylePlain];
        _tableView.rowHeight = kRRMapRowH;
        _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
        _tableView.backgroundColor = [RRTheme listBackgroundColor];
        _tableView.opaque = YES;
        _tableView.alwaysBounceVertical = YES;
        [self addSubview:_tableView];
    }
    return self;
}

- (void)layoutContentForHeight:(CGFloat)sheetH showChinaDrill:(BOOL)showChinaDrill {
    _drillChinaBtn.hidden = !showChinaDrill;
    CGFloat titleRight = showChinaDrill ? 164.0 : 242.0;
    _titleLabel.frame = CGRectMake(10, 10, titleRight - 10.0, 20);
    CGFloat bodyH = MAX(0.0, sheetH - kRRSheetHandleH);
    _filterBar.hidden = (bodyH < 4.0);
    CGFloat tableH = MAX(0.0, sheetH - kRRSheetHeaderTotalH);
    _tableView.hidden = (tableH < 1.0);
    _tableView.frame = CGRectMake(0, kRRSheetHeaderTotalH, kRRMapLogicalW, tableH);
}

- (void)setArrowPointDown:(BOOL)pointDown {
    [_expandBtn setImage:RRSheetArrowIcon(pointDown) forState:UIControlStateNormal];
}

- (void)setSelectedFilterIndex:(NSInteger)idx {
    for (UIButton *b in _filterButtons) {
        BOOL sel = (b.tag == idx);
        [b setBackgroundImage:[RRTheme mapPillImageSelected:sel size:b.frame.size] forState:UIControlStateNormal];
        [b setTitleColor:(sel ? [UIColor colorWithRed:0.22 green:0.13 blue:0.02 alpha:1.0]
                              : [UIColor colorWithRed:0.86 green:0.90 blue:0.95 alpha:1.0])
                forState:UIControlStateNormal];
    }
}

@end

#pragma mark - Polygon Helpers

static BOOL RRPointInRing(CGPoint pt, NSArray *ring) {
    NSUInteger n = [ring count];
    if (n < 3) return NO;
    BOOL inside = NO;
    for (NSUInteger i = 0, j = n - 1; i < n; j = i++) {
        NSArray *pi = ring[i];
        NSArray *pj = ring[j];
        CGFloat xi = [pi[0] floatValue], yi = [pi[1] floatValue];
        CGFloat xj = [pj[0] floatValue], yj = [pj[1] floatValue];
        BOOL intersect = ((yi > pt.y) != (yj > pt.y)) &&
                         (pt.x < (xj - xi) * (pt.y - yi) / ((yj - yi) + 1e-6f) + xi);
        if (intersect) inside = !inside;
    }
    return inside;
}

static BOOL RRPointInAreaDict(CGPoint pt, NSDictionary *areaDict) {
    NSArray *bbox = areaDict[@"bbox"];
    if ([bbox count] == 4) {
        CGFloat x0 = [bbox[0] floatValue], y0 = [bbox[1] floatValue];
        CGFloat x1 = [bbox[2] floatValue], y1 = [bbox[3] floatValue];
        if (pt.x < x0 || pt.x > x1 || pt.y < y0 || pt.y > y1) return NO;
    }
    NSArray *rings = areaDict[@"rings"];
    for (NSArray *ring in rings) {
        if ([ring isKindOfClass:[NSArray class]] && RRPointInRing(pt, ring)) return YES;
    }
    return NO;
}

static void RRAddRingPathToContext(CGContextRef ctx, NSArray *ring, CGFloat scale, CGFloat ox, CGFloat oy) {
    NSUInteger n = [ring count];
    if (n < 3) return;
    NSArray *p0 = ring[0];
    CGContextMoveToPoint(ctx, [p0[0] floatValue] * scale + ox, [p0[1] floatValue] * scale + oy);
    for (NSUInteger i = 1; i < n; i++) {
        NSArray *pi = ring[i];
        CGContextAddLineToPoint(ctx, [pi[0] floatValue] * scale + ox, [pi[1] floatValue] * scale + oy);
    }
    CGContextClosePath(ctx);
}

#pragma mark - RRWaveMapViewController

@interface RRWaveMapViewController () <UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate> {
    UISegmentedControl *_scopeSeg;
    UIView *_mapViewport;
    UIImageView *_mapImageView;   // STRICT single active bitmap (overview OR 1:1 focus bake)
    UIView *_bezelTopLine;
    UIView *_pillOverlayView;
    RRWaveBeaconView *_beaconView;

    UIView *_hintPill;
    UILabel *_hintLabel;
    UIButton *_backBtn;
    UIButton *_topRightQuickBtn;
    UIView *_fullPeekDimView;     // dark overlay shown when sheet is Full; tap collapses to Half

    RRMapBottomSheetView *_bottomSheet;
    RRMapSheetDetent _sheetDetent;
    CGFloat _sheetDragStartY;

    NSDictionary *_mapData;
    UIImage *_focusMapImage;      // nil when in overview; released immediately on exit/purge
    NSInteger _scope;             // 0=China 1=World
    NSString *_zoomedRegion;      // nil at level 1
    NSString *_selectedArea;      // province name (China) or country code (World)
    NSInteger _filterIdx;         // 0=全 1=音 2=新 3=交
    CGFloat _miniInset;

    CGFloat _zoomScale;
    CGFloat _zoomTX;
    CGFloat _zoomTY;
    CGPoint _panOffset;
    CGPoint _panStartOffset;

    NSArray *_rawAreaStations;
    NSArray *_filteredStations;
    NSMutableArray *_level1Pills;
    NSMutableArray *_level2Pills;
    UITapGestureRecognizer *_mapTapGR;
    UIPanGestureRecognizer *_mapPanGR;
    UIPanGestureRecognizer *_sheetPanGR;
    UITapGestureRecognizer *_sheetHandleTapGR;
    UITapGestureRecognizer *_peekTapGR;
    BOOL _visible;
    BOOL _hasPurged;
}
@end

@implementation RRWaveMapViewController

- (NSInteger)currentScope { return _scope; }
- (NSInteger)activeMapImageCount { return (_mapImageView && _mapImageView.image != nil) ? 1 : 0; }
- (BOOL)isUsingVectorFocusImage { return (_zoomedRegion != nil && _focusMapImage != nil && _mapImageView.image == _focusMapImage); }
- (NSString *)zoomedRegionName { return _zoomedRegion; }
- (NSString *)selectedAreaName { return _selectedArea; }
- (RRMapSheetDetent)sheetDetent { return _sheetDetent; }
- (BOOL)drawerExpanded { return (_sheetDetent != RRMapSheetDetentMinimized); }
- (CGRect)bottomSheetFrame { return _bottomSheet ? _bottomSheet.frame : CGRectZero; }
- (NSInteger)activeFilterIndex { return _filterIdx; }
- (BOOL)isBeaconAnimating { return _beaconView ? _beaconView.isAnimating : NO; }
- (BOOL)isShowingChinaMapImage { return (_scope == 0 && _mapImageView && _mapImageView.image != nil); }
- (CGPoint)currentPanOffset { return _panOffset; }
- (UITableView *)tableView { return _bottomSheet.tableView; }
- (NSUInteger)currentStationCount { return [_filteredStations count]; }

- (CGFloat)availableStageHeight {
    CGFloat vh = self.view.bounds.size.height;
    if (vh < 200.0) vh = 367.0;
    return MAX(160.0, vh - _miniInset);
}

- (CGFloat)sheetOriginYForDetent:(RRMapSheetDetent)detent stageHeight:(CGFloat)H {
    switch (detent) {
        case RRMapSheetDetentFull:      return kRRSheetFullTopY;
        case RRMapSheetDetentHalf:      return H - kRRSheetHalfH;
        case RRMapSheetDetentMinimized:
        default:                        return H - kRRSheetMinH;
    }
}

- (CGFloat)visibleMapHeight {
    if (_bottomSheet) return _bottomSheet.frame.origin.y;
    return [self sheetOriginYForDetent:_sheetDetent stageHeight:[self availableStageHeight]];
}

- (CGPoint)selectedAreaScreenPoint {
    if (!_mapData || [_selectedArea length] == 0) return CGPointZero;
    NSDictionary *ad = [self areaDicts][_selectedArea];
    if (!ad) return CGPointZero;
    CGFloat ax = [ad[@"ax"] floatValue];
    CGFloat ay = [ad[@"ay"] floatValue];
    if (_zoomedRegion) {
        return CGPointMake(ax * _zoomScale + _zoomTX + _panOffset.x,
                           ay * _zoomScale + _zoomTY + _panOffset.y);
    }
    return CGPointMake(ax, ay);
}

- (BOOL)hasShadowInHierarchy:(UIView *)v {
    if (!v) return NO;
    if (v.layer.shadowOpacity > 0.01f) return YES;
    for (UIView *sub in v.subviews) {
        if ([self hasShadowInHierarchy:sub]) return YES;
    }
    return NO;
}

- (BOOL)hasBottomSheetShadowOpacity {
    return [self hasShadowInHierarchy:_bottomSheet];
}

- (BOOL)hasDoubleTapGesture {
    for (UIGestureRecognizer *gr in _mapViewport.gestureRecognizers) {
        if ([gr isKindOfClass:[UITapGestureRecognizer class]] && ((UITapGestureRecognizer *)gr).numberOfTapsRequired > 1) {
            return YES;
        }
    }
    return NO;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"地图";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"地图" image:[RRTheme tabIconNamed:@"map"] tag:0];
        _scope = [RRPreferences sharedPreferences].lastMapScope;
        if (_scope != 1) _scope = 0;
        _sheetDetent = RRMapSheetDetentMinimized;
        _zoomScale = 1.0;
        _rawAreaStations = @[];
        _filteredStations = @[];
        _level1Pills = [NSMutableArray array];
        _level2Pills = [NSMutableArray array];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.view.backgroundColor = RROceanFallbackColor();
    self.view.opaque = YES;

    [self buildMapViewport];
    [self buildNavItems];
    [self buildBottomSheet];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineStationDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(purgeForImmersiveLandscape) name:RRDidEnterImmersiveLandscapeNotification object:nil];
    [nc addObserver:self selector:@selector(onAppResignActive) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onAppBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self loadScopeAssets:_scope];
    [self layoutStageAnimated:NO];
    [self restoreInitialSelection];
}

- (void)dealloc {
    [_beaconView stopPulsing];
    _focusMapImage = nil;
    _mapImageView.image = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    if (!_mapData || !_mapImageView.image || _hasPurged) {
        _hasPurged = NO;
        [self loadScopeAssets:_scope];
        if (_zoomedRegion) {
            [self zoomToRegionNamed:_zoomedRegion animated:NO];
        } else {
            [self rebuildLevel1Pills];
        }
        [self reloadStationsForSelection];
    }
    [self layoutStageAnimated:NO];
    [self updateBeaconPositionAndAnimation];
    [_bottomSheet.tableView reloadData];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [_beaconView stopPulsing];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (_bottomSheet && _mapViewport) {
        [self layoutStageAnimated:NO];
    }
}

- (void)onAppResignActive {
    [_beaconView stopPulsing];
}

- (void)onAppBecomeActive {
    if (_visible) [self updateBeaconPositionAndAnimation];
}

- (void)purgeForImmersiveLandscape {
    _hasPurged = YES;
    [_beaconView stopPulsing];
    _mapImageView.image = nil;
    _focusMapImage = nil;
    _mapData = nil;
    _rawAreaStations = @[];
    _filteredStations = @[];
    [_bottomSheet.tableView reloadData];
    for (UIView *v in _level1Pills) [v removeFromSuperview];
    [_level1Pills removeAllObjects];
    for (UIView *v in _level2Pills) [v removeFromSuperview];
    [_level2Pills removeAllObjects];
    [[RRStationStore sharedStore] unloadWorldStations];
    [RRTheme purgeM2TransientCaches];
    [[RRLogger sharedLogger] logLine:@"WaveMap purged overview + focus + table icons for immersive landscape"];
}

- (void)setMiniPlayerInset:(CGFloat)bottomInset {
    _miniInset = bottomInset;
    if ([self isViewLoaded]) {
        [self layoutStageAnimated:NO];
    }
}

#pragma mark - Nav Bar

- (void)buildNavItems {
    UIButton *gearBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    gearBtn.frame = CGRectMake(0, 0, 34, 30);
    [gearBtn setImage:[RRTheme navGearIconImage] forState:UIControlStateNormal];
    [gearBtn addTarget:self action:@selector(onOpenSettings) forControlEvents:UIControlEventTouchUpInside];
    gearBtn.accessibilityLabel = @"设置";
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:gearBtn];

    _scopeSeg = [[UISegmentedControl alloc] initWithItems:@[@"中国", @"世界"]];
    _scopeSeg.segmentedControlStyle = UISegmentedControlStyleBar;
    _scopeSeg.frame = CGRectMake(0, 0, 128, 28);
    _scopeSeg.tintColor = [UIColor colorWithRed:0.32 green:0.38 blue:0.46 alpha:1.0];
    _scopeSeg.selectedSegmentIndex = _scope;
    [_scopeSeg addTarget:self action:@selector(onScopeSegChanged) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = _scopeSeg;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"列表"
                                                                              style:UIBarButtonItemStyleBordered
                                                                             target:self
                                                                             action:@selector(onOpenList)];
}

- (void)onOpenSettings {
    RRSettingsViewController *vc = [[RRSettingsViewController alloc] init];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)onOpenList {
    RRStationListViewController *vc = [[RRStationListViewController alloc] init];
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)onScopeSegChanged {
    [self switchToScope:_scopeSeg.selectedSegmentIndex animated:YES];
}

#pragma mark - Full-Canvas Map Viewport (320 x 321 pt, #0A111A seamless backdrop)

- (void)buildMapViewport {
    CGFloat vh = MAX(kRRMapLogicalH, self.view.bounds.size.height > 200.0 ? self.view.bounds.size.height : 367.0);
    _mapViewport = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, vh)];
    _mapViewport.backgroundColor = RROceanFallbackColor();
    _mapViewport.opaque = YES;
    _mapViewport.clipsToBounds = YES;
    [self.view addSubview:_mapViewport];

    _mapImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, kRRMapLogicalH)];
    _mapImageView.backgroundColor = RROceanFallbackColor();
    _mapImageView.contentMode = UIViewContentModeScaleToFill;
    _mapImageView.userInteractionEnabled = NO;
    [_mapViewport addSubview:_mapImageView];

    _beaconView = [[RRWaveBeaconView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
    _beaconView.hidden = YES;
    [_mapViewport addSubview:_beaconView];

    _pillOverlayView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, vh)];
    _pillOverlayView.backgroundColor = [UIColor clearColor];
    _pillOverlayView.userInteractionEnabled = YES;
    [_mapViewport addSubview:_pillOverlayView];

    // Top brass hairline for zoomed mode (overview has baked top bezel)
    _bezelTopLine = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, 1.0)];
    _bezelTopLine.backgroundColor = [UIColor colorWithRed:0.78 green:0.62 blue:0.30 alpha:0.72];
    _bezelTopLine.userInteractionEnabled = NO;
    _bezelTopLine.hidden = YES;
    [_mapViewport addSubview:_bezelTopLine];

    _hintPill = [[UIView alloc] initWithFrame:CGRectMake(8, 6, 136, 19)];
    _hintPill.backgroundColor = [UIColor colorWithRed:0.04 green:0.07 blue:0.11 alpha:0.78];
    _hintPill.layer.cornerRadius = 9.5;
    _hintPill.userInteractionEnabled = NO;
    _hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 1.5, 120, 16)];
    _hintLabel.backgroundColor = [UIColor clearColor];
    _hintLabel.font = [UIFont systemFontOfSize:9.5];
    _hintLabel.textColor = [UIColor colorWithRed:0.86 green:0.91 blue:0.96 alpha:0.95];
    _hintLabel.text = @"轻触大区/陆地放大 · 北↑";
    [_hintPill addSubview:_hintLabel];
    [_mapViewport addSubview:_hintPill];

    _backBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _backBtn.frame = CGRectMake(8, 6, 58, 22);
    [_backBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(58, 22)] forState:UIControlStateNormal];
    _backBtn.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
    [_backBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_backBtn setTitle:@"← 全国" forState:UIControlStateNormal];
    [_backBtn addTarget:self action:@selector(onBackTap) forControlEvents:UIControlEventTouchUpInside];
    _backBtn.hidden = YES;
    [_mapViewport addSubview:_backBtn];

    _topRightQuickBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _topRightQuickBtn.frame = CGRectMake(kRRMapLogicalW - 88, 6, 80, 22);
    [_topRightQuickBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(80, 22)] forState:UIControlStateNormal];
    _topRightQuickBtn.titleLabel.font = [UIFont boldSystemFontOfSize:10.0];
    [_topRightQuickBtn setTitleColor:[UIColor colorWithRed:0.98 green:0.82 blue:0.42 alpha:1.0] forState:UIControlStateNormal];
    [_topRightQuickBtn addTarget:self action:@selector(onTopRightQuickTap) forControlEvents:UIControlEventTouchUpInside];
    [_mapViewport addSubview:_topRightQuickBtn];

    // Dark translucent overlay covering the top 28pt peek when sheet is Full
    _fullPeekDimView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, vh)];
    _fullPeekDimView.backgroundColor = [UIColor colorWithRed:0.02 green:0.03 blue:0.05 alpha:1.0];
    _fullPeekDimView.alpha = 0.0;
    _fullPeekDimView.userInteractionEnabled = NO;
    [self.view addSubview:_fullPeekDimView];

    _peekTapGR = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapTopPeekDimArea)];
    _peekTapGR.numberOfTapsRequired = 1;
    [_fullPeekDimView addGestureRecognizer:_peekTapGR];

    // Single-tap ONLY on map viewport (zero double-tap delay!)
    _mapTapGR = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onMapTap:)];
    _mapTapGR.numberOfTapsRequired = 1;
    _mapTapGR.cancelsTouchesInView = NO;
    _mapTapGR.delegate = self;
    [_mapViewport addGestureRecognizer:_mapTapGR];

    _mapPanGR = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onMapPan:)];
    _mapPanGR.delegate = self;
    [_mapViewport addGestureRecognizer:_mapPanGR];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if ([touch.view isKindOfClass:[UIButton class]]) return NO;
    return YES;
}

#pragma mark - 3-Detent Bottom Sheet

- (void)buildBottomSheet {
    CGFloat H = [self availableStageHeight];
    CGFloat y = [self sheetOriginYForDetent:_sheetDetent stageHeight:H];
    _bottomSheet = [[RRMapBottomSheetView alloc] initWithFrame:CGRectMake(0, y, kRRMapLogicalW, H - y)];
    _bottomSheet.tableView.dataSource = self;
    _bottomSheet.tableView.delegate = self;
    [_bottomSheet.drillChinaBtn addTarget:self action:@selector(drillToChinaFromWorld) forControlEvents:UIControlEventTouchUpInside];
    [_bottomSheet.randomBtn addTarget:self action:@selector(playRandomInCurrentList) forControlEvents:UIControlEventTouchUpInside];
    [_bottomSheet.expandBtn addTarget:self action:@selector(toggleDrawerExpanded) forControlEvents:UIControlEventTouchUpInside];
    for (UIButton *fb in _bottomSheet.filterButtons) {
        [fb addTarget:self action:@selector(onFilterButtonTap:) forControlEvents:UIControlEventTouchUpInside];
    }

    _sheetHandleTapGR = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onSheetHandleTap:)];
    _sheetHandleTapGR.numberOfTapsRequired = 1;
    _sheetHandleTapGR.delegate = self;
    [_bottomSheet.handleBar addGestureRecognizer:_sheetHandleTapGR];

    _sheetPanGR = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onSheetPan:)];
    _sheetPanGR.delegate = self;
    [_bottomSheet.handleBar addGestureRecognizer:_sheetPanGR];

    // Also allow dragging up/down from the filter sub-bar
    UIPanGestureRecognizer *filterPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onSheetPan:)];
    filterPan.delegate = self;
    [_bottomSheet.filterBar addGestureRecognizer:filterPan];

    [self.view addSubview:_bottomSheet];
}

- (void)onSheetHandleTap:(UITapGestureRecognizer *)gr {
    (void)gr;
    [self toggleDrawerExpanded];
}

- (void)toggleDrawerExpanded {
    // Cycle: Minimized -> Half -> Full -> Minimized
    RRMapSheetDetent next = RRMapSheetDetentMinimized;
    if (_sheetDetent == RRMapSheetDetentMinimized) next = RRMapSheetDetentHalf;
    else if (_sheetDetent == RRMapSheetDetentHalf) next = RRMapSheetDetentFull;
    else next = RRMapSheetDetentMinimized;
    [self setSheetDetent:next animated:YES];
}

- (void)tapTopPeekDimArea {
    if (_sheetDetent == RRMapSheetDetentFull) {
        [self setSheetDetent:RRMapSheetDetentHalf animated:YES];
    }
}

- (void)setSheetDetent:(RRMapSheetDetent)detent animated:(BOOL)animated {
    _sheetDetent = detent;
    if (detent == RRMapSheetDetentHalf && _zoomedRegion && [_selectedArea length] > 0) {
        [self autoCenterSelectedAreaForHalfSheet];
    } else if (_zoomedRegion) {
        _panOffset = [self clampedPanOffset:_panOffset forVisibleMapHeight:[self sheetOriginYForDetent:detent stageHeight:[self availableStageHeight]]];
    }
    [self layoutStageAnimated:animated];
}

- (CGFloat)dimAlphaForSheetY:(CGFloat)sheetY stageHeight:(CGFloat)H {
    CGFloat halfY = H - kRRSheetHalfH;
    if (sheetY >= halfY) return 0.0;
    CGFloat span = MAX(1.0, halfY - kRRSheetFullTopY);
    CGFloat t = MAX(0.0, MIN(1.0, (halfY - sheetY) / span));
    return t * 0.48;
}

- (void)applySheetY:(CGFloat)sheetY stageHeight:(CGFloat)H {
    CGFloat clampedY = MAX(kRRSheetFullTopY, MIN(H - kRRSheetMinH, sheetY));
    CGFloat sheetH = MAX(kRRSheetMinH, H - clampedY);
    _bottomSheet.frame = CGRectMake(0, clampedY, kRRMapLogicalW, sheetH);
    BOOL showChinaDrill = (_scope == 1 && [_selectedArea isEqualToString:@"CN"]);
    [_bottomSheet layoutContentForHeight:sheetH showChinaDrill:showChinaDrill];
    _fullPeekDimView.alpha = [self dimAlphaForSheetY:clampedY stageHeight:H];
    _fullPeekDimView.userInteractionEnabled = (_sheetDetent == RRMapSheetDetentFull && clampedY <= kRRSheetFullTopY + 12.0);
}

- (RRMapSheetDetent)targetDetentForSheetY:(CGFloat)sheetY velocityY:(CGFloat)vy stageHeight:(CGFloat)H {
    if (vy < -kRRSheetSnapVelocity) {
        if (_sheetDetent == RRMapSheetDetentMinimized) return RRMapSheetDetentHalf;
        return RRMapSheetDetentFull;
    }
    if (vy > kRRSheetSnapVelocity) {
        if (_sheetDetent == RRMapSheetDetentFull) return RRMapSheetDetentHalf;
        return RRMapSheetDetentMinimized;
    }
    CGFloat yMin = [self sheetOriginYForDetent:RRMapSheetDetentMinimized stageHeight:H];
    CGFloat yHalf = [self sheetOriginYForDetent:RRMapSheetDetentHalf stageHeight:H];
    CGFloat yFull = [self sheetOriginYForDetent:RRMapSheetDetentFull stageHeight:H];
    CGFloat dMin = fabsf(sheetY - yMin);
    CGFloat dHalf = fabsf(sheetY - yHalf);
    CGFloat dFull = fabsf(sheetY - yFull);
    if (dFull <= dHalf && dFull <= dMin) return RRMapSheetDetentFull;
    if (dHalf <= dMin) return RRMapSheetDetentHalf;
    return RRMapSheetDetentMinimized;
}

- (void)onSheetPan:(UIPanGestureRecognizer *)gr {
    CGFloat H = [self availableStageHeight];
    if (gr.state == UIGestureRecognizerStateBegan) {
        _sheetDragStartY = _bottomSheet.frame.origin.y;
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGFloat dy = [gr translationInView:self.view].y;
        // Pure sheet frame update — zero map redraw!
        [self applySheetY:(_sheetDragStartY + dy) stageHeight:H];
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        CGFloat vy = [gr velocityInView:self.view].y;
        RRMapSheetDetent target = [self targetDetentForSheetY:_bottomSheet.frame.origin.y velocityY:vy stageHeight:H];
        [self setSheetDetent:target animated:YES];
    }
}

- (void)simulateSheetPanWithTranslationY:(CGFloat)dy velocityY:(CGFloat)vy ended:(BOOL)ended {
    CGFloat H = [self availableStageHeight];
    CGFloat startY = [self sheetOriginYForDetent:_sheetDetent stageHeight:H];
    CGFloat curY = MAX(kRRSheetFullTopY, MIN(H - kRRSheetMinH, startY + dy));
    [self applySheetY:curY stageHeight:H];
    if (ended) {
        RRMapSheetDetent target = [self targetDetentForSheetY:curY velocityY:vy stageHeight:H];
        [self setSheetDetent:target animated:NO];
    }
}

- (void)autoCenterSelectedAreaForHalfSheet {
    if (!_zoomedRegion || [_selectedArea length] == 0) return;
    NSDictionary *ad = [self areaDicts][_selectedArea];
    if (!ad) return;
    CGFloat H = [self availableStageHeight];
    CGFloat mapVis = [self sheetOriginYForDetent:RRMapSheetDetentHalf stageHeight:H];
    CGFloat ax = [ad[@"ax"] floatValue];
    CGFloat ay = [ad[@"ay"] floatValue];
    CGFloat sxUnpanned = ax * _zoomScale + _zoomTX;
    CGFloat syUnpanned = ay * _zoomScale + _zoomTY;
    CGFloat wantPanX = kRRMapLogicalW * 0.5 - sxUnpanned;
    CGFloat wantPanY = mapVis * 0.5 - syUnpanned;
    _panOffset = [self clampedPanOffset:CGPointMake(wantPanX, wantPanY) forVisibleMapHeight:mapVis];
}

- (void)layoutStageAnimated:(BOOL)animated {
    CGFloat vh = self.view.bounds.size.height;
    if (vh < 200.0) vh = 367.0;
    CGFloat H = [self availableStageHeight];
    CGFloat targetSheetY = [self sheetOriginYForDetent:_sheetDetent stageHeight:H];

    _mapViewport.frame = CGRectMake(0, 0, kRRMapLogicalW, vh);
    _pillOverlayView.frame = CGRectMake(0, 0, kRRMapLogicalW, vh);
    _fullPeekDimView.frame = CGRectMake(0, 0, kRRMapLogicalW, vh);

    void (^apply)(void) = ^{
        [self applySheetY:targetSheetY stageHeight:H];
        [self->_bottomSheet setArrowPointDown:(self->_sheetDetent == RRMapSheetDetentFull)];
        [self applyMapPosition];
    };

    if (animated) {
        // Strict iOS 6 animation API (no usingSpringWithDamping!)
        [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:apply completion:nil];
    } else {
        apply();
    }
}

#pragma mark - Scope Loading & 1:1 Vector Focus Bake (STRICT Single-Active Bitmap)

- (void)loadOverviewBitmapForCurrentScope {
    _focusMapImage = nil;
    _mapImageView.image = nil;
    NSString *imgName = (_scope == 0) ? @"map_china_base@2x" : @"map_world_base@2x";
    NSString *ip = [[NSBundle mainBundle] pathForResource:imgName ofType:@"png"];
    if (ip) {
        _mapImageView.image = [UIImage imageWithContentsOfFile:ip];
    }
    _bezelTopLine.hidden = YES;
}

- (void)loadScopeAssets:(NSInteger)scope {
    [_beaconView stopPulsing];
    _mapImageView.image = nil;
    _focusMapImage = nil;
    _mapData = nil;
    for (UIView *v in _level1Pills) [v removeFromSuperview];
    [_level1Pills removeAllObjects];
    for (UIView *v in _level2Pills) [v removeFromSuperview];
    [_level2Pills removeAllObjects];

    _scope = (scope == 1) ? 1 : 0;
    if (_scope == 0) {
        [[RRStationStore sharedStore] unloadWorldStations];
    }

    NSString *jsonName = (_scope == 0) ? @"map_china" : @"map_world";
    NSString *jp = [[NSBundle mainBundle] pathForResource:jsonName ofType:@"json"];
    NSData *jd = jp ? [NSData dataWithContentsOfFile:jp] : nil;
    id obj = jd ? [NSJSONSerialization JSONObjectWithData:jd options:0 error:NULL] : nil;
    if ([obj isKindOfClass:[NSDictionary class]]) {
        _mapData = (NSDictionary *)obj;
    }

    if (!_zoomedRegion) {
        [self loadOverviewBitmapForCurrentScope];
    }

    if (_scope == 0) {
        NSInteger natCnt = [_mapData[@"nationalCount"] integerValue];
        [_topRightQuickBtn setTitle:[NSString stringWithFormat:@"国家总台(%ld)", (long)natCnt] forState:UIControlStateNormal];
        [_backBtn setTitle:@"← 全国" forState:UIControlStateNormal];
        _hintLabel.text = @"轻触大区/陆地放大 · 北↑";
    } else {
        NSInteger featCnt = [_mapData[@"featuredCount"] integerValue];
        [_topRightQuickBtn setTitle:[NSString stringWithFormat:@"全球精选(%ld)", (long)featCnt] forState:UIControlStateNormal];
        [_backBtn setTitle:@"← 世界" forState:UIControlStateNormal];
        _hintLabel.text = @"轻触大洲放大 · 北↑ 南↓";
    }

    [self rebuildLevel1Pills];
    [self updateHeaderChrome];
}

- (UIImage *)bakeFocusImageForRegion:(NSDictionary *)region selectedArea:(NSString *)selectedKey {
    if (!region || !_mapData) return nil;

    CGSize sz = CGSizeMake(kRRFocusCanvasW, kRRFocusCanvasH);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return nil;
    }
    CGContextSetShouldAntialias(ctx, true);
    CGContextSetAllowsAntialiasing(ctx, true);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGContextSetLineCap(ctx, kCGLineCapRound);

    // 1. Deep indigo ocean radial vignette (r0=0 => zero pinhole!)
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {
        28.0/255.0, 50.0/255.0, 76.0/255.0, 1.0,
        10.0/255.0, 17.0/255.0, 26.0/255.0, 1.0
    };
    CGFloat locs[2] = {0.0, 1.0};
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGPoint gCenter = CGPointMake(sz.width * 0.50, sz.height * 0.44);
    CGFloat gRadius = hypotf(sz.width * 0.62, sz.height * 0.64);
    CGContextDrawRadialGradient(ctx, grad, gCenter, 0.0, gCenter, gRadius, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    CGFloat ox = _zoomTX + kRRFocusPadX;
    CGFloat oy = _zoomTY;
    CGFloat sc = _zoomScale;

    // 2. Subtle graticule aligned to map space
    CGContextSetRGBStrokeColor(ctx, 0.52, 0.72, 0.86, 0.10);
    CGContextSetLineWidth(ctx, 0.5);
    CGFloat step = (_scope == 0) ? 20.0 : 12.0;
    for (CGFloat mx = 0; mx <= kRRMapLogicalW; mx += step) {
        CGFloat sx = mx * sc + ox;
        if (sx < -2 || sx > sz.width + 2) continue;
        CGContextMoveToPoint(ctx, sx, 0);
        CGContextAddLineToPoint(ctx, sx, sz.height);
    }
    for (CGFloat my = 0; my <= kRRMapLogicalH; my += step) {
        CGFloat sy = my * sc + oy;
        if (sy < -2 || sy > sz.height + 2) continue;
        CGContextMoveToPoint(ctx, 0, sy);
        CGContextAddLineToPoint(ctx, sz.width, sy);
    }
    CGContextStrokePath(ctx);

    NSDictionary *areas = [self areaDicts];
    NSArray *focusKeys = (_scope == 0) ? (region[@"provinces"] ?: @[]) : (region[@"countries"] ?: @[]);
    NSSet *focusSet = [NSSet setWithArray:focusKeys];
    NSArray *regColor = region[@"color"];
    CGFloat fr = ([regColor count] == 3) ? [regColor[0] floatValue] / 255.0 : 0.20;
    CGFloat fg = ([regColor count] == 3) ? [regColor[1] floatValue] / 255.0 : 0.36;
    CGFloat fb = ([regColor count] == 3) ? [regColor[2] floatValue] / 255.0 : 0.44;

    // 3. Background landmass (World bgRings + non-focus target areas)
    if (_scope == 1) {
        NSArray *bgRings = _mapData[@"bgRings"];
        if ([bgRings isKindOfClass:[NSArray class]]) {
            CGContextBeginPath(ctx);
            for (NSArray *ring in bgRings) {
                if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
            }
            CGContextSetRGBFillColor(ctx, 0.145, 0.215, 0.295, 0.90);
            CGContextFillPath(ctx);

            CGContextBeginPath(ctx);
            for (NSArray *ring in bgRings) {
                if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
            }
            CGContextSetRGBStrokeColor(ctx, 0.32, 0.48, 0.62, 0.52);
            CGContextSetLineWidth(ctx, 0.55);
            CGContextStrokePath(ctx);
        }
    }

    // Non-focus provinces/countries
    CGContextBeginPath(ctx);
    for (NSString *k in areas) {
        if ([focusSet containsObject:k]) continue;
        NSArray *rings = areas[k][@"rings"];
        for (NSArray *ring in rings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
    }
    CGContextSetRGBFillColor(ctx, 0.155, 0.235, 0.320, 0.92);
    CGContextFillPath(ctx);

    CGContextBeginPath(ctx);
    for (NSString *k in areas) {
        if ([focusSet containsObject:k]) continue;
        NSArray *rings = areas[k][@"rings"];
        for (NSArray *ring in rings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
    }
    CGContextSetRGBStrokeColor(ctx, 0.34, 0.52, 0.66, 0.55);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokePath(ctx);

    // 4. Focus region coastal glow halo
    CGContextBeginPath(ctx);
    for (NSString *k in focusKeys) {
        NSArray *rings = areas[k][@"rings"];
        for (NSArray *ring in rings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
    }
    CGContextSetRGBStrokeColor(ctx, 0.45, 0.78, 0.94, 0.18);
    CGContextSetLineWidth(ctx, 3.2);
    CGContextStrokePath(ctx);

    // 5. Focus region normal fill + crisp 1px borders
    CGContextBeginPath(ctx);
    for (NSString *k in focusKeys) {
        if ([k isEqualToString:selectedKey]) continue;
        NSArray *rings = areas[k][@"rings"];
        for (NSArray *ring in rings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
    }
    CGContextSetRGBFillColor(ctx, fr * 1.12, fg * 1.14, fb * 1.16, 0.96);
    CGContextFillPath(ctx);

    CGContextBeginPath(ctx);
    for (NSString *k in focusKeys) {
        if ([k isEqualToString:selectedKey]) continue;
        NSArray *rings = areas[k][@"rings"];
        for (NSArray *ring in rings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
    }
    CGContextSetRGBStrokeColor(ctx, 0.46, 0.68, 0.84, 0.92);
    CGContextSetLineWidth(ctx, 0.75);
    CGContextStrokePath(ctx);

    // 6. Selected province / country warm amber-gold highlight!
    if ([selectedKey length] > 0 && areas[selectedKey]) {
        NSArray *selRings = areas[selectedKey][@"rings"];
        CGContextBeginPath(ctx);
        for (NSArray *ring in selRings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
        CGContextSetRGBFillColor(ctx, 0.34, 0.42, 0.38, 0.98);
        CGContextFillPath(ctx);

        CGContextBeginPath(ctx);
        for (NSArray *ring in selRings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
        CGContextSetRGBFillColor(ctx, 0.98, 0.74, 0.24, 0.26);
        CGContextFillPath(ctx);

        CGContextBeginPath(ctx);
        for (NSArray *ring in selRings) {
            if ([ring isKindOfClass:[NSArray class]]) RRAddRingPathToContext(ctx, ring, sc, ox, oy);
        }
        CGContextSetRGBStrokeColor(ctx, 1.0, 0.80, 0.32, 0.98);
        CGContextSetLineWidth(ctx, 1.35);
        CGContextStrokePath(ctx);
    }

    UIImage *baked = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return baked;
}

- (void)refreshFocusImageIfZoomed {
    if (!_zoomedRegion) return;
    NSDictionary *reg = [self regionDictNamed:_zoomedRegion];
    if (!reg) return;
    // Drop previous bitmap before allocating new focus bake (strict single-active!)
    _mapImageView.image = nil;
    _focusMapImage = nil;
    @autoreleasepool {
        _focusMapImage = [self bakeFocusImageForRegion:reg selectedArea:_selectedArea];
    }
    _mapImageView.image = _focusMapImage;
    _bezelTopLine.hidden = NO;
}

- (void)restoreInitialSelection {
    RRPreferences *prefs = [RRPreferences sharedPreferences];
    if (_scope == 0) {
        _selectedArea = @"全国";
        if ([prefs.lastMapRegion length] > 0 && [self regionDictNamed:prefs.lastMapRegion]) {
            if ([prefs.lastMapArea length] > 0 && _mapData[@"provinces"][prefs.lastMapArea]) {
                _selectedArea = prefs.lastMapArea;
            }
            [self zoomToRegionNamed:prefs.lastMapRegion animated:NO];
        }
    } else {
        _selectedArea = @"__FEATURED__";
        if ([prefs.lastMapRegion length] > 0 && [self regionDictNamed:prefs.lastMapRegion]) {
            if ([prefs.lastMapArea length] > 0 && _mapData[@"countries"][prefs.lastMapArea]) {
                _selectedArea = prefs.lastMapArea;
            }
            [self zoomToRegionNamed:prefs.lastMapRegion animated:NO];
        }
    }
    [self reloadStationsForSelection];
    [self updateBeaconPositionAndAnimation];
}

- (void)switchToScope:(NSInteger)scope animated:(BOOL)animated {
    NSInteger target = (scope == 1) ? 1 : 0;
    if (_scope == target && _mapData && _mapImageView.image) return;

    _scopeSeg.selectedSegmentIndex = target;
    _zoomedRegion = nil;
    _panOffset = CGPointZero;
    _zoomScale = 1.0;
    _zoomTX = 0.0;
    _zoomTY = 0.0;
    _filterIdx = 0;
    [_bottomSheet setSelectedFilterIndex:0];
    _sheetDetent = RRMapSheetDetentMinimized;

    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapScope = target;
    prefs.lastMapRegion = @"";
    prefs.lastMapArea = @"";
    [prefs saveToDisk];

    [self loadScopeAssets:target];
    _selectedArea = (target == 0) ? @"全国" : @"__FEATURED__";
    [self layoutStageAnimated:NO];
    [self reloadStationsForSelection];
    [self updateBeaconPositionAndAnimation];

    if (animated) {
        _mapViewport.alpha = 0.45;
        [UIView animateWithDuration:0.20 animations:^{
            self->_mapViewport.alpha = 1.0;
        }];
    }
}

- (void)drillToChinaFromWorld {
    if (_scope != 1) return;
    [self switchToScope:0 animated:YES];
}

#pragma mark - Pills & Regions

- (NSArray *)regionArray {
    return (_scope == 0) ? (_mapData[@"regions"] ?: @[]) : (_mapData[@"continents"] ?: @[]);
}

- (NSDictionary *)areaDicts {
    return (_scope == 0) ? (_mapData[@"provinces"] ?: @{}) : (_mapData[@"countries"] ?: @{});
}

- (NSDictionary *)regionDictNamed:(NSString *)name {
    if (!name) return nil;
    for (NSDictionary *r in [self regionArray]) {
        if ([r[@"name"] isEqualToString:name]) return r;
    }
    return nil;
}

- (void)rebuildLevel1Pills {
    for (UIView *v in _level1Pills) [v removeFromSuperview];
    [_level1Pills removeAllObjects];
    for (UIView *v in _level2Pills) [v removeFromSuperview];
    [_level2Pills removeAllObjects];

    CGFloat pw = (_scope == 0) ? 50.0 : 54.0;
    CGFloat ph = 17.0;
    for (NSDictionary *r in [self regionArray]) {
        NSString *name = r[@"name"] ?: @"";
        NSInteger cnt = [r[@"count"] integerValue];
        CGFloat lx = [r[@"lx"] floatValue];
        CGFloat ly = [r[@"ly"] floatValue];
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(floorf(lx - pw * 0.5), floorf(ly - ph * 0.5), pw, ph);
        [btn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(pw, ph)] forState:UIControlStateNormal];
        [btn setTitle:[NSString stringWithFormat:@"%@ %ld", name, (long)cnt] forState:UIControlStateNormal];
        [btn setTitleColor:[UIColor colorWithRed:0.93 green:0.96 blue:0.99 alpha:1.0] forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:8.5];
        btn.accessibilityLabel = name;
        [btn addTarget:self action:@selector(onRegionPillTap:) forControlEvents:UIControlEventTouchUpInside];
        [_pillOverlayView addSubview:btn];
        [_level1Pills addObject:btn];
    }
    [self repositionLevel1Pills];
}

- (void)repositionLevel1Pills {
    NSArray *regs = [self regionArray];
    for (NSUInteger i = 0; i < [_level1Pills count] && i < [regs count]; i++) {
        UIButton *btn = _level1Pills[i];
        NSDictionary *r = regs[i];
        btn.center = CGPointMake([r[@"lx"] floatValue], [r[@"ly"] floatValue]);
    }
}

- (void)rebuildLevel2PillsForRegion:(NSDictionary *)region {
    for (UIView *v in _level2Pills) [v removeFromSuperview];
    [_level2Pills removeAllObjects];
    if (!region) return;

    NSArray *keys = (_scope == 0) ? (region[@"provinces"] ?: @[]) : (region[@"countries"] ?: @[]);
    NSDictionary *areas = [self areaDicts];
    BOOL isEurope = (_scope == 1 && [_zoomedRegion isEqualToString:@"欧洲"]);
    CGFloat pw = isEurope ? 38.0 : 40.0;
    CGFloat ph = isEurope ? 17.0 : 16.0;

    for (NSString *k in keys) {
        NSDictionary *ad = areas[k];
        if (!ad) continue;
        NSString *label = (_scope == 0) ? k : (ad[@"name"] ?: k);
        BOOL sel = [_selectedArea isEqualToString:k];

        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(0, 0, pw, ph);
        [btn setBackgroundImage:[RRTheme mapPillImageSelected:sel size:CGSizeMake(pw, ph)] forState:UIControlStateNormal];
        [btn setTitle:label forState:UIControlStateNormal];
        [btn setTitleColor:(sel ? [UIColor colorWithRed:0.22 green:0.13 blue:0.02 alpha:1.0]
                                : [UIColor colorWithRed:0.93 green:0.96 blue:0.99 alpha:1.0])
                  forState:UIControlStateNormal];
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:9.0];
        btn.accessibilityLabel = k;
        [btn addTarget:self action:@selector(onAreaPillTap:) forControlEvents:UIControlEventTouchUpInside];
        [_pillOverlayView addSubview:btn];
        [_level2Pills addObject:btn];
    }
    [self repositionLevel2Pills];
}

- (void)repositionLevel2Pills {
    NSDictionary *areas = [self areaDicts];
    for (UIButton *btn in _level2Pills) {
        NSString *k = btn.accessibilityLabel;
        NSDictionary *ad = areas[k];
        if (!ad) continue;
        CGFloat lx = [ad[@"lx"] floatValue];
        CGFloat ly = [ad[@"ly"] floatValue];
        CGFloat sx = lx * _zoomScale + _zoomTX + _panOffset.x;
        CGFloat sy = ly * _zoomScale + _zoomTY + _panOffset.y;
        btn.frame = CGRectMake(floorf(sx - btn.frame.size.width * 0.5),
                               floorf(sy - btn.frame.size.height * 0.5),
                               btn.frame.size.width, btn.frame.size.height);
    }
}

- (void)updateLevel2PillSelection {
    for (UIButton *btn in _level2Pills) {
        BOOL sel = [btn.accessibilityLabel isEqualToString:_selectedArea];
        [btn setBackgroundImage:[RRTheme mapPillImageSelected:sel size:btn.frame.size] forState:UIControlStateNormal];
        [btn setTitleColor:(sel ? [UIColor colorWithRed:0.22 green:0.13 blue:0.02 alpha:1.0]
                                : [UIColor colorWithRed:0.93 green:0.96 blue:0.99 alpha:1.0])
                  forState:UIControlStateNormal];
    }
}

- (void)onRegionPillTap:(UIButton *)btn {
    [self zoomToRegionNamed:btn.accessibilityLabel animated:YES];
}

- (void)onAreaPillTap:(UIButton *)btn {
    [self selectAreaNamed:btn.accessibilityLabel];
}

- (void)onBackTap {
    [self zoomOutToOverviewAnimated:YES];
}

- (void)onTopRightQuickTap {
    _selectedArea = (_scope == 0) ? @"全国" : @"__FEATURED__";
    if (_zoomedRegion) [self zoomOutToOverviewAnimated:YES];
    else {
        [self reloadStationsForSelection];
        [self setSheetDetent:RRMapSheetDetentHalf animated:YES];
    }
}

#pragma mark - Zoom & Pure GPU Pan

- (void)computeZoomForRegion:(NSDictionary *)region {
    NSArray *pre = region[@"zoom"];
    if ([pre count] == 3) {
        _zoomScale = [pre[0] floatValue];
        _zoomTX = [pre[1] floatValue];
        _zoomTY = [pre[2] floatValue];
        return;
    }
    NSArray *bbox = region[@"bbox"];
    if ([bbox count] != 4) {
        _zoomScale = 1.0; _zoomTX = 0.0; _zoomTY = 0.0; return;
    }
    CGFloat x0 = [bbox[0] floatValue], y0 = [bbox[1] floatValue];
    CGFloat x1 = [bbox[2] floatValue], y1 = [bbox[3] floatValue];
    CGFloat bw = MAX(x1 - x0, 20.0);
    CGFloat bh = MAX(y1 - y0, 18.0);
    BOOL isEurope = (_scope == 1 && [region[@"name"] isEqualToString:@"欧洲"]);
    CGFloat pad = isEurope ? 0.80 : 0.78;
    CGFloat maxS = isEurope ? 6.5 : ((_scope == 0) ? 3.2 : 3.6);
    if (_scope == 0 && [region[@"name"] isEqualToString:@"华南"]) maxS = 2.85;
    CGFloat usableH = kRRMapLogicalH - 72.0;
    CGFloat s = MAX(1.35, MIN(maxS, MIN((kRRMapLogicalW * pad) / bw, (usableH * pad) / bh)));
    CGFloat cx = (x0 + x1) * 0.5;
    CGFloat cy = (y0 + y1) * 0.5;
    _zoomScale = s;
    _zoomTX = kRRMapLogicalW * 0.5 - cx * s;
    _zoomTY = 148.0 - cy * s;
}

- (void)applyMapPosition {
    if (!_zoomedRegion) {
        _mapImageView.frame = CGRectMake(0, 0, kRRMapLogicalW, kRRMapLogicalH);
        [self repositionLevel1Pills];
    } else {
        // Pure GPU position shift on the 1:1 baked 360x321 canvas (zero scaling, zero redraw!)
        _mapImageView.bounds = CGRectMake(0, 0, kRRFocusCanvasW, kRRFocusCanvasH);
        _mapImageView.center = CGPointMake(kRRMapLogicalW * 0.5 + _panOffset.x,
                                           kRRFocusCanvasH * 0.5 + _panOffset.y);
        [self repositionLevel2Pills];
    }
    [self updateBeaconCenter];
}

- (CGPoint)clampedPanOffset:(CGPoint)offset forVisibleMapHeight:(CGFloat)mapVis {
    if (!_zoomedRegion) return CGPointZero;
    CGFloat limitX = kRRFocusPadX;
    CGFloat minY = MIN(0.0, mapVis - kRRFocusCanvasH);
    CGFloat maxY = 0.0;
    return CGPointMake(MAX(-limitX, MIN(limitX, offset.x)),
                       MAX(minY, MIN(maxY, offset.y)));
}

- (void)zoomToRegionNamed:(NSString *)regionName animated:(BOOL)animated {
    NSDictionary *reg = [self regionDictNamed:regionName];
    if (!reg) return;
    _zoomedRegion = [regionName copy];
    _panOffset = CGPointZero;
    [self computeZoomForRegion:reg];

    // Smart linking: zooming into a region keeps the sheet Minimized so user sees the whole region clearly
    _sheetDetent = RRMapSheetDetentMinimized;

    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapRegion = _zoomedRegion;
    [prefs saveToDisk];

    for (UIView *v in _level1Pills) v.hidden = YES;
    _hintPill.hidden = YES;
    _backBtn.hidden = NO;

    NSArray *keys = (_scope == 0) ? (reg[@"provinces"] ?: @[]) : (reg[@"countries"] ?: @[]);
    if (![keys containsObject:_selectedArea] && [keys count] > 0) {
        _selectedArea = keys[0];
    }

    // Bake 1:1 vector focus image & drop overview bitmap (strict single active!)
    [self refreshFocusImageIfZoomed];
    [self rebuildLevel2PillsForRegion:reg];
    [self reloadStationsForSelection];
    [self layoutStageAnimated:animated];

    if (animated) {
        _mapImageView.alpha = 0.65;
        [UIView animateWithDuration:0.22 animations:^{
            self->_mapImageView.alpha = 1.0;
        }];
    }
    [self updateBeaconPositionAndAnimation];
}

- (void)zoomOutToOverviewAnimated:(BOOL)animated {
    _zoomedRegion = nil;
    _panOffset = CGPointZero;
    _zoomScale = 1.0;
    _zoomTX = 0.0;
    _zoomTY = 0.0;
    // Smart linking: returning to overview always collapses sheet to Minimized (full 287pt canvas!)
    _sheetDetent = RRMapSheetDetentMinimized;

    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapRegion = @"";
    prefs.lastMapArea = @"";
    [prefs saveToDisk];

    for (UIView *v in _level2Pills) [v removeFromSuperview];
    [_level2Pills removeAllObjects];
    for (UIView *v in _level1Pills) v.hidden = NO;
    _hintPill.hidden = NO;
    _backBtn.hidden = YES;

    // Immediately free zoomed focus image before reloading overview
    [self loadOverviewBitmapForCurrentScope];

    _selectedArea = (_scope == 0) ? @"全国" : @"__FEATURED__";
    [self reloadStationsForSelection];
    [self layoutStageAnimated:animated];

    if (animated) {
        _mapImageView.alpha = 0.65;
        [UIView animateWithDuration:0.22 animations:^{
            self->_mapImageView.alpha = 1.0;
        }];
    }
    [self updateBeaconPositionAndAnimation];
}

- (void)selectAreaNamed:(NSString *)areaName {
    if ([areaName length] == 0) return;
    NSDictionary *ad = [self areaDicts][areaName];
    if (!ad) return;
    _selectedArea = [areaName copy];
    NSString *regKey = (_scope == 0) ? ad[@"region"] : ad[@"continent"];
    if (!_zoomedRegion && regKey) {
        [self zoomToRegionNamed:regKey animated:YES];
        // Now immediately pop Half & center selected area anchor in upper 165pt band
        _sheetDetent = RRMapSheetDetentHalf;
        [self autoCenterSelectedAreaForHalfSheet];
        [self layoutStageAnimated:YES];
    } else {
        // Smart linking: selecting a province/country pops sheet to Half + centers anchor in upper band!
        _sheetDetent = RRMapSheetDetentHalf;
        [self autoCenterSelectedAreaForHalfSheet];
        [self refreshFocusImageIfZoomed];
        [self updateLevel2PillSelection];
        [self reloadStationsForSelection];
        [self layoutStageAnimated:YES];
    }
    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapArea = _selectedArea;
    [prefs saveToDisk];
    [self updateBeaconPositionAndAnimation];
}

#pragma mark - Polygon Hit-Testing & Pan Gestures

- (CGPoint)viewportPointToMapPoint:(CGPoint)vpPt {
    if (!_zoomedRegion || _zoomScale <= 1.001) {
        return vpPt;
    }
    CGFloat mx = (vpPt.x - _panOffset.x - _zoomTX) / _zoomScale;
    CGFloat my = (vpPt.y - _panOffset.y - _zoomTY) / _zoomScale;
    return CGPointMake(mx, my);
}

- (NSString *)polygonHitAreaAtMapPoint:(CGPoint)pt {
    NSDictionary *areas = [self areaDicts];
    for (NSString *k in areas) {
        if (RRPointInAreaDict(pt, areas[k])) {
            return k;
        }
    }
    CGFloat bestDist = 16.0;
    NSString *bestKey = nil;
    for (NSString *k in areas) {
        NSDictionary *ad = areas[k];
        CGFloat dx = pt.x - [ad[@"ax"] floatValue];
        CGFloat dy = pt.y - [ad[@"ay"] floatValue];
        if (fabsf(dx) <= 16.0 && fabsf(dy) <= 16.0) {
            CGFloat d = hypotf(dx, dy);
            if (d < bestDist) {
                bestDist = d;
                bestKey = k;
            }
        }
    }
    return bestKey;
}

- (void)onMapTap:(UITapGestureRecognizer *)gr {
    if (_sheetDetent == RRMapSheetDetentFull) {
        [self setSheetDetent:RRMapSheetDetentHalf animated:YES];
        return;
    }
    CGPoint vp = [gr locationInView:_mapViewport];
    if (vp.y >= _bottomSheet.frame.origin.y) return;
    CGPoint mp = [self viewportPointToMapPoint:vp];
    NSString *hit = [self polygonHitAreaAtMapPoint:mp];
    if (!hit) {
        if (_zoomedRegion) [self zoomOutToOverviewAnimated:YES];
        return;
    }
    NSDictionary *ad = [self areaDicts][hit];
    NSString *reg = (_scope == 0) ? ad[@"region"] : ad[@"continent"];
    if (!_zoomedRegion) {
        _selectedArea = [hit copy];
        [self zoomToRegionNamed:reg animated:YES];
    } else if ([reg isEqualToString:_zoomedRegion]) {
        [self selectAreaNamed:hit];
    } else {
        _selectedArea = [hit copy];
        [self zoomToRegionNamed:reg animated:YES];
    }
}

- (void)simulateMapPanBegan {
    if (_sheetDetent == RRMapSheetDetentHalf) {
        [self setSheetDetent:RRMapSheetDetentMinimized animated:NO];
    }
}

- (void)onMapPan:(UIPanGestureRecognizer *)gr {
    if (!_zoomedRegion) return;
    CGPoint trans = [gr translationInView:_mapViewport];
    if (gr.state == UIGestureRecognizerStateBegan) {
        _panStartOffset = _panOffset;
        // Smart linking: dragging the map yields the full canvas by sinking Half sheet -> Minimized!
        if (_sheetDetent == RRMapSheetDetentHalf) {
            [self setSheetDetent:RRMapSheetDetentMinimized animated:YES];
        }
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        CGFloat mapVis = [self visibleMapHeight];
        CGPoint raw = CGPointMake(_panStartOffset.x + trans.x, _panStartOffset.y + trans.y);
        CGPoint clamped = [self clampedPanOffset:raw forVisibleMapHeight:mapVis];
        _panOffset = CGPointMake(clamped.x + (raw.x - clamped.x) * 0.25,
                                 clamped.y + (raw.y - clamped.y) * 0.25);
        [self applyMapPosition];
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        CGFloat mapVis = [self visibleMapHeight];
        CGPoint target = [self clampedPanOffset:_panOffset forVisibleMapHeight:mapVis];
        [UIView animateWithDuration:0.20 animations:^{
            self->_panOffset = target;
            [self applyMapPosition];
        }];
    }
}

- (void)simulatePanDelta:(CGPoint)delta ended:(BOOL)ended {
    if (!_zoomedRegion) return;
    CGFloat mapVis = [self visibleMapHeight];
    CGPoint raw = CGPointMake(_panOffset.x + delta.x, _panOffset.y + delta.y);
    _panOffset = ended ? [self clampedPanOffset:raw forVisibleMapHeight:mapVis] : raw;
    [self applyMapPosition];
}

#pragma mark - Beacon

- (void)updateBeaconCenter {
    RRStation *cur = [RRAudioEngine sharedEngine].currentStation;
    if (!cur || !_mapData) return;
    NSString *key = (_scope == 0) ? cur.province : [cur.countryCode uppercaseString];
    NSDictionary *ad = ([key length] > 0) ? [self areaDicts][key] : nil;
    if (!ad) return;
    CGFloat ax = [ad[@"ax"] floatValue];
    CGFloat ay = [ad[@"ay"] floatValue];
    if (_zoomedRegion) {
        CGFloat sx = ax * _zoomScale + _zoomTX + _panOffset.x;
        CGFloat sy = ay * _zoomScale + _zoomTY + _panOffset.y;
        _beaconView.center = CGPointMake(sx, sy);
    } else {
        _beaconView.center = CGPointMake(ax, ay);
    }
}

- (void)updateBeaconPositionAndAnimation {
    if (!_visible || !_mapData) {
        [_beaconView stopPulsing];
        return;
    }
    RRStation *cur = [RRAudioEngine sharedEngine].currentStation;
    if (!cur) {
        [_beaconView stopPulsing];
        return;
    }
    NSString *key = (_scope == 0) ? cur.province : [cur.countryCode uppercaseString];
    NSDictionary *ad = ([key length] > 0) ? [self areaDicts][key] : nil;
    if (!ad) {
        [_beaconView stopPulsing];
        return;
    }
    [self updateBeaconCenter];
    [_beaconView startPulsing];
}

#pragma mark - Stations & Filtering

- (void)updateHeaderChrome {
    BOOL showChinaDrill = (_scope == 1 && [_selectedArea isEqualToString:@"CN"]);
    [_bottomSheet layoutContentForHeight:_bottomSheet.frame.size.height showChinaDrill:showChinaDrill];
}

- (void)reloadStationsForSelection {
    RRStationStore *store = [RRStationStore sharedStore];
    NSString *titlePrefix = @"";
    if (_scope == 0) {
        if ([_selectedArea length] == 0 || [_selectedArea isEqualToString:@"全国"]) {
            _rawAreaStations = [store nationalStations] ?: @[];
            titlePrefix = @"国家总台";
        } else {
            _rawAreaStations = [store stationsForProvince:_selectedArea] ?: @[];
            titlePrefix = _selectedArea;
        }
    } else {
        if ([_selectedArea length] == 0 || [_selectedArea isEqualToString:@"__FEATURED__"]) {
            _rawAreaStations = [store worldFeaturedStations] ?: @[];
            titlePrefix = @"全球精选";
        } else {
            _rawAreaStations = [store worldStationsForCountryCode:_selectedArea] ?: @[];
            NSDictionary *ad = [self areaDicts][_selectedArea];
            titlePrefix = ad[@"name"] ?: _selectedArea;
        }
    }
    [self updateHeaderChrome];
    [self applyFilterWithTitlePrefix:titlePrefix];
}

- (void)applyFilterWithTitlePrefix:(NSString *)prefix {
    if (_filterIdx == 0) {
        _filteredStations = _rawAreaStations;
    } else {
        NSString *kw = (_filterIdx == 1) ? @"音" : ((_filterIdx == 2) ? @"新" : @"交");
        NSString *en = (_filterIdx == 1) ? @"music" : ((_filterIdx == 2) ? @"news" : @"traffic");
        NSMutableArray *out = [NSMutableArray array];
        for (RRStation *s in _rawAreaStations) {
            NSString *blob = [[NSString stringWithFormat:@"%@ %@ %@", s.category ?: @"", s.tags ?: @"", s.name ?: @""] lowercaseString];
            if ([blob rangeOfString:kw].location != NSNotFound || [blob rangeOfString:en].location != NSNotFound) {
                [out addObject:s];
            }
        }
        _filteredStations = ([out count] > 0) ? [out copy] : @[];
    }
    _bottomSheet.titleLabel.text = [NSString stringWithFormat:@"%@ · %lu台", prefix, (unsigned long)[_filteredStations count]];
    [_bottomSheet.tableView setContentOffset:CGPointZero animated:NO];
    [_bottomSheet.tableView reloadData];
}

- (void)onFilterButtonTap:(UIButton *)btn {
    [self selectFilterIndex:btn.tag];
}

- (void)selectFilterIndex:(NSInteger)filterIdx {
    _filterIdx = MAX(0, MIN(3, filterIdx));
    [_bottomSheet setSelectedFilterIndex:_filterIdx];
    NSString *prefix = _selectedArea ?: @"";
    if (_scope == 0 && ([prefix length] == 0 || [prefix isEqualToString:@"全国"])) prefix = @"国家总台";
    else if (_scope == 1) {
        if ([prefix length] == 0 || [prefix isEqualToString:@"__FEATURED__"]) prefix = @"全球精选";
        else prefix = [self areaDicts][prefix][@"name"] ?: prefix;
    }
    [self applyFilterWithTitlePrefix:prefix];
}

- (void)playRandomInCurrentList {
    NSArray *pool = ([_filteredStations count] > 0) ? _filteredStations : _rawAreaStations;
    if ([pool count] == 0) return;
    NSUInteger idx = (NSUInteger)(arc4random() % (uint32_t)[pool count]);
    RRStation *st = pool[idx];
    NSString *title = _bottomSheet.titleLabel.text ?: @"地图电台";
    [[RRAudioEngine sharedEngine] playStation:st inPlaylist:pool title:title];
    [_bottomSheet.tableView reloadData];
}

- (void)onAudioChanged {
    if (_visible) {
        [self updateBeaconPositionAndAnimation];
        [_bottomSheet.tableView reloadData];
    }
}

#pragma mark - Table DataSource & Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)[_filteredStations count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"RRMapStationCell";
    RRMapStationCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[RRMapStationCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    RRStation *s = _filteredStations[(NSUInteger)indexPath.row];
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    BOOL same = (e.currentStation && [[e.currentStation normalizedURLKey] isEqualToString:[s normalizedURLKey]]);
    [cell configureWithStation:s row:indexPath.row isPlaying:(same && [e isLivePlaying]) isLoading:(same && [e isLoading])];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    RRStation *s = _filteredStations[(NSUInteger)indexPath.row];
    NSString *title = _bottomSheet.titleLabel.text ?: @"地图电台";
    [[RRAudioEngine sharedEngine] playStation:s inPlaylist:_filteredStations title:title];
    [_bottomSheet.tableView reloadData];
}

#pragma mark - Self-Test Verification Helpers

- (BOOL)verifyOrientationForScope:(NSInteger)scope detail:(NSString **)detailOut {
    NSString *jsonName = (scope == 0) ? @"map_china" : @"map_world";
    NSString *jp = [[NSBundle mainBundle] pathForResource:jsonName ofType:@"json"];
    NSData *jd = jp ? [NSData dataWithContentsOfFile:jp] : nil;
    NSDictionary *dict = jd ? [NSJSONSerialization JSONObjectWithData:jd options:0 error:NULL] : nil;
    if (![dict isKindOfClass:[NSDictionary class]]) {
        if (detailOut) *detailOut = @"missing_json";
        return NO;
    }
    if (scope == 0) {
        NSDictionary *p = dict[@"provinces"];
        CGFloat hljY = [p[@"黑龙江"][@"ay"] floatValue], bjY = [p[@"北京"][@"ay"] floatValue],
                shY = [p[@"上海"][@"ay"] floatValue], gdY = [p[@"广东"][@"ay"] floatValue], hnY = [p[@"海南"][@"ay"] floatValue];
        CGFloat xjX = [p[@"新疆"][@"ax"] floatValue], scX = [p[@"四川"][@"ax"] floatValue],
                hbX = [p[@"湖北"][@"ax"] floatValue], shX = [p[@"上海"][@"ax"] floatValue], hljX = [p[@"黑龙江"][@"ax"] floatValue];
        BOOL ns = (hljY < bjY && bjY < shY && shY < gdY && gdY < hnY);
        BOOL ew = (xjX < scX && scX < hbX && hbX < shX && shX < hljX);
        if (detailOut) *detailOut = [NSString stringWithFormat:@"CN NS=%d(%.0f<%.0f<%.0f<%.0f<%.0f) EW=%d(%.0f<%.0f<%.0f<%.0f<%.0f)",
            ns, hljY, bjY, shY, gdY, hnY, ew, xjX, scX, hbX, shX, hljX];
        return (ns && ew);
    } else {
        NSDictionary *c = dict[@"countries"];
        CGFloat gbY = [c[@"GB"][@"ay"] floatValue], jpY = [c[@"JP"][@"ay"] floatValue],
                brY = [c[@"BR"][@"ay"] floatValue], auY = [c[@"AU"][@"ay"] floatValue];
        CGFloat usX = [c[@"US"][@"ax"] floatValue], gbX = [c[@"GB"][@"ax"] floatValue],
                deX = [c[@"DE"][@"ax"] floatValue], cnX = [c[@"CN"][@"ax"] floatValue], jpX = [c[@"JP"][@"ax"] floatValue];
        BOOL ns = (gbY < jpY && jpY < brY && brY < auY);
        BOOL ew = (usX < gbX && gbX < deX && deX < cnX && cnX < jpX);
        if (detailOut) *detailOut = [NSString stringWithFormat:@"W NS=%d(%.0f<%.0f<%.0f<%.0f) EW=%d(%.0f<%.0f<%.0f<%.0f<%.0f)",
            ns, gbY, jpY, brY, auY, ew, usX, gbX, deX, cnX, jpX];
        return (ns && ew);
    }
}

- (BOOL)verifyVisiblePillsZeroOverlap:(NSString **)detailOut {
    NSArray *pills = _zoomedRegion ? _level2Pills : _level1Pills;
    for (NSUInteger i = 0; i < [pills count]; i++) {
        UIView *a = pills[i];
        if (a.hidden) continue;
        for (NSUInteger j = i + 1; j < [pills count]; j++) {
            UIView *b = pills[j];
            if (b.hidden) continue;
            if (CGRectIntersectsRect(a.frame, b.frame)) {
                if (detailOut) *detailOut = [NSString stringWithFormat:@"overlap %@ vs %@", a.accessibilityLabel, b.accessibilityLabel];
                return NO;
            }
        }
    }
    if (detailOut) *detailOut = [NSString stringWithFormat:@"pills=%lu ok", (unsigned long)[pills count]];
    return YES;
}

- (BOOL)verifyEuropeSpatialSpread:(NSString **)detailOut {
    if (_scope != 1 || ![_zoomedRegion isEqualToString:@"欧洲"] || [_level2Pills count] < 6) {
        if (detailOut) *detailOut = [NSString stringWithFormat:@"not_in_eu scope=%ld region=%@ count=%lu",
                                     (long)_scope, _zoomedRegion ?: @"-", (unsigned long)[_level2Pills count]];
        return NO;
    }
    NSMutableDictionary *centers = [NSMutableDictionary dictionary];
    CGFloat minX = 9999.0, maxX = -9999.0;
    for (UIView *v in _level2Pills) {
        if (v.accessibilityLabel) {
            centers[v.accessibilityLabel] = [NSValue valueWithCGPoint:v.center];
            if (v.center.x < minX) minX = v.center.x;
            if (v.center.x > maxX) maxX = v.center.x;
        }
    }
    CGPoint gb = [centers[@"GB"] CGPointValue];
    CGPoint de = [centers[@"DE"] CGPointValue];
    CGPoint fr = [centers[@"FR"] CGPointValue];
    CGPoint it = [centers[@"IT"] CGPointValue];
    CGFloat xSpan = maxX - minX;
    NSString *ov = @"";
    BOOL noOv = [self verifyVisiblePillsZeroOverlap:&ov];
    BOOL orderOK = (gb.x < de.x && fr.x < it.x);
    BOOL spanOK = (xSpan >= 90.0);
    if (detailOut) {
        *detailOut = [NSString stringWithFormat:@"GB.x=%.1f<DE.x=%.1f FR.x=%.1f<IT.x=%.1f xSpan=%.1fpt ov=%@ vec=%d",
                      gb.x, de.x, fr.x, it.x, xSpan, ov, self.isUsingVectorFocusImage ? 1 : 0];
    }
    return (orderOK && spanOK && noOv && self.isUsingVectorFocusImage);
}

@end
