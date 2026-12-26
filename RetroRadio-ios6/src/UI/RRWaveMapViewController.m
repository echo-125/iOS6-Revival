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
static const CGFloat kRRMapLogicalH = 202.0;
static const CGFloat kRRMapCompactH = 108.0;
static const CGFloat kRRDrawerHeaderH = 28.0;
static const CGFloat kRRMapRowH = 48.0;

// 1:1 zoomed vector focus canvas (~720x456 px @2x => ~1.31 MB decoded)
static const CGFloat kRRFocusPadX = 20.0;
static const CGFloat kRRFocusPadY = 13.0;
static const CGFloat kRRFocusCanvasW = 360.0; // 320 + 2 * 20
static const CGFloat kRRFocusCanvasH = 228.0; // 202 + 2 * 13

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
    UIView *_bezelBottomLine;
    UIView *_pillOverlayView;
    RRWaveBeaconView *_beaconView;

    UIView *_hintPill;
    UILabel *_hintLabel;
    UIButton *_backBtn;
    UIButton *_topRightQuickBtn;

    UIView *_drawerHeader;
    UILabel *_drawerTitleLabel;
    UISegmentedControl *_filterSeg;
    UIButton *_drillChinaBtn;
    UIButton *_randomBtn;
    UIButton *_expandBtn;
    UITableView *_tableView;

    NSDictionary *_mapData;
    UIImage *_focusMapImage;      // nil when in overview; released immediately on exit/purge
    NSInteger _scope;             // 0=China 1=World
    NSString *_zoomedRegion;      // nil at level 1
    NSString *_selectedArea;      // province name (China) or country code (World)
    BOOL _drawerExpanded;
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
- (BOOL)drawerExpanded { return _drawerExpanded; }
- (NSInteger)activeFilterIndex { return _filterIdx; }
- (BOOL)isBeaconAnimating { return _beaconView ? _beaconView.isAnimating : NO; }
- (BOOL)isShowingChinaMapImage { return (_scope == 0 && _mapImageView && _mapImageView.image != nil); }
- (CGPoint)currentPanOffset { return _panOffset; }
- (UITableView *)tableView { return _tableView; }
- (NSUInteger)currentStationCount { return [_filteredStations count]; }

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
    self.view.backgroundColor = [RRTheme listBackgroundColor];

    [self buildNavItems];
    [self buildMapViewport];
    [self buildDrawer];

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
    [_tableView reloadData];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [_beaconView stopPulsing];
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
    [_tableView reloadData];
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

#pragma mark - Map Viewport

- (void)buildMapViewport {
    _mapViewport = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, kRRMapLogicalH)];
    _mapViewport.backgroundColor = [UIColor colorWithRed:0.04 green:0.07 blue:0.11 alpha:1.0];
    _mapViewport.opaque = YES;
    _mapViewport.clipsToBounds = YES;
    [self.view addSubview:_mapViewport];

    _mapImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, kRRMapLogicalH)];
    _mapImageView.backgroundColor = [UIColor clearColor];
    _mapImageView.contentMode = UIViewContentModeScaleToFill;
    _mapImageView.userInteractionEnabled = NO;
    [_mapViewport addSubview:_mapImageView];

    _beaconView = [[RRWaveBeaconView alloc] initWithFrame:CGRectMake(0, 0, 26, 26)];
    _beaconView.hidden = YES;
    [_mapViewport addSubview:_beaconView];

    _pillOverlayView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, kRRMapLogicalH)];
    _pillOverlayView.backgroundColor = [UIColor clearColor];
    _pillOverlayView.userInteractionEnabled = YES;
    [_mapViewport addSubview:_pillOverlayView];

    // Subtle crisp brass bezel hairlines for zoomed mode (overview has baked bezel)
    _bezelTopLine = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, 1.0)];
    _bezelTopLine.backgroundColor = [UIColor colorWithRed:0.78 green:0.62 blue:0.30 alpha:0.72];
    _bezelTopLine.userInteractionEnabled = NO;
    _bezelTopLine.hidden = YES;
    [_mapViewport addSubview:_bezelTopLine];

    _bezelBottomLine = [[UIView alloc] initWithFrame:CGRectMake(0, kRRMapLogicalH - 1.0, kRRMapLogicalW, 1.0)];
    _bezelBottomLine.backgroundColor = [UIColor colorWithRed:0.54 green:0.40 blue:0.18 alpha:0.72];
    _bezelBottomLine.userInteractionEnabled = NO;
    _bezelBottomLine.hidden = YES;
    [_mapViewport addSubview:_bezelBottomLine];

    _hintPill = [[UIView alloc] initWithFrame:CGRectMake(8, 6, 134, 18)];
    _hintPill.backgroundColor = [UIColor colorWithRed:0.04 green:0.07 blue:0.11 alpha:0.76];
    _hintPill.layer.cornerRadius = 9.0;
    _hintPill.userInteractionEnabled = NO;
    _hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 1, 118, 16)];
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

    // Single-tap ONLY (NO double-tap gesture, zero requireGestureRecognizerToFail delay!)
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

#pragma mark - Drawer

- (void)buildDrawer {
    _drawerHeader = [[UIView alloc] initWithFrame:CGRectMake(0, kRRMapLogicalH, kRRMapLogicalW, kRRDrawerHeaderH)];
    _drawerHeader.backgroundColor = [UIColor colorWithRed:0.13 green:0.15 blue:0.19 alpha:1.0];
    _drawerHeader.opaque = YES;
    [self.view addSubview:_drawerHeader];

    UIView *topLine = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRMapLogicalW, 1)];
    topLine.backgroundColor = [UIColor colorWithRed:0.68 green:0.54 blue:0.28 alpha:0.65];
    [_drawerHeader addSubview:topLine];

    _drawerTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(8, 4, 128, 20)];
    _drawerTitleLabel.backgroundColor = [UIColor clearColor];
    _drawerTitleLabel.font = [UIFont boldSystemFontOfSize:11.0];
    _drawerTitleLabel.textColor = [UIColor whiteColor];
    _drawerTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _drawerTitleLabel.text = @"国家总台 · 41台";
    [_drawerHeader addSubview:_drawerTitleLabel];

    _filterSeg = [[UISegmentedControl alloc] initWithItems:@[@"全", @"音", @"新", @"交"]];
    _filterSeg.segmentedControlStyle = UISegmentedControlStyleBar;
    _filterSeg.frame = CGRectMake(138, 4, 108, 20);
    _filterSeg.tintColor = [UIColor colorWithRed:0.28 green:0.34 blue:0.42 alpha:1.0];
    [_filterSeg setTitleTextAttributes:@{UITextAttributeFont: [UIFont boldSystemFontOfSize:10.0]} forState:UIControlStateNormal];
    _filterSeg.selectedSegmentIndex = 0;
    [_filterSeg addTarget:self action:@selector(onFilterChanged) forControlEvents:UIControlEventValueChanged];
    [_drawerHeader addSubview:_filterSeg];

    _drillChinaBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _drillChinaBtn.frame = CGRectMake(176, 4, 70, 20);
    [_drillChinaBtn setBackgroundImage:[RRTheme mapPillImageSelected:YES size:CGSizeMake(70, 20)] forState:UIControlStateNormal];
    [_drillChinaBtn setTitle:@"中国省图 ›" forState:UIControlStateNormal];
    [_drillChinaBtn setTitleColor:[UIColor colorWithRed:0.22 green:0.14 blue:0.03 alpha:1.0] forState:UIControlStateNormal];
    _drillChinaBtn.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
    [_drillChinaBtn addTarget:self action:@selector(drillToChinaFromWorld) forControlEvents:UIControlEventTouchUpInside];
    _drillChinaBtn.hidden = YES;
    [_drawerHeader addSubview:_drillChinaBtn];

    _randomBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _randomBtn.frame = CGRectMake(252, 3, 28, 22);
    [_randomBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(28, 22)] forState:UIControlStateNormal];
    [_randomBtn setImage:[RRTheme diceIconImageOfSize:14.0 dark:NO] forState:UIControlStateNormal];
    [_randomBtn addTarget:self action:@selector(playRandomInCurrentList) forControlEvents:UIControlEventTouchUpInside];
    _randomBtn.accessibilityLabel = @"随机播放";
    [_drawerHeader addSubview:_randomBtn];

    _expandBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _expandBtn.frame = CGRectMake(286, 3, 26, 22);
    [_expandBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(26, 22)] forState:UIControlStateNormal];
    [_expandBtn setTitle:@"▲" forState:UIControlStateNormal];
    [_expandBtn setTitleColor:[UIColor colorWithWhite:0.90 alpha:1.0] forState:UIControlStateNormal];
    _expandBtn.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
    [_expandBtn addTarget:self action:@selector(toggleDrawerExpanded) forControlEvents:UIControlEventTouchUpInside];
    [_drawerHeader addSubview:_expandBtn];

    UITapGestureRecognizer *htap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onDrawerHeaderTap:)];
    htap.delegate = self;
    [_drawerHeader addGestureRecognizer:htap];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, kRRMapLogicalH + kRRDrawerHeaderH, kRRMapLogicalW, 91.0) style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = kRRMapRowH;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.backgroundColor = [RRTheme listBackgroundColor];
    _tableView.opaque = YES;
    _tableView.alwaysBounceVertical = YES;
    [self.view addSubview:_tableView];
}

- (void)onDrawerHeaderTap:(UITapGestureRecognizer *)gr {
    CGPoint p = [gr locationInView:_drawerHeader];
    if (p.x >= 134 && p.x <= 284 && !_drillChinaBtn.hidden) return;
    if (p.x >= 138 && p.x <= 246 && !_filterSeg.hidden) return;
    [self toggleDrawerExpanded];
}

- (void)toggleDrawerExpanded {
    _drawerExpanded = !_drawerExpanded;
    if (_drawerExpanded && _zoomedRegion) {
        [self autoCenterSelectedAreaForExpandedDrawer];
    } else if (!_drawerExpanded && _zoomedRegion) {
        _panOffset = [self clampedPanOffset:_panOffset];
    }
    [self layoutStageAnimated:YES];
}

- (CGPoint)viewportCenterOffsetForSelectedArea {
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat baseY = (mapH - kRRMapLogicalH) * 0.5;
    if (!_drawerExpanded || !_zoomedRegion || [_selectedArea length] == 0) {
        return CGPointMake(0.0, baseY);
    }
    NSDictionary *ad = [self areaDicts][_selectedArea];
    if (!ad) return CGPointMake(0.0, baseY);
    CGFloat ax = [ad[@"ax"] floatValue];
    CGFloat ay = [ad[@"ay"] floatValue];
    // Anchor position in the unpanned 320x202 zoomed screen
    CGFloat sx = ax * _zoomScale + _zoomTX;
    CGFloat sy = ay * _zoomScale + _zoomTY;
    CGFloat desiredX = kRRMapLogicalW * 0.5 - sx;
    CGFloat desiredY = mapH * 0.5 - sy;
    // Clamp strictly inside the 360x228 baked focus canvas so NO empty margin is ever exposed!
    CGFloat minX = -kRRFocusPadX;
    CGFloat maxX = kRRFocusPadX;
    CGFloat minY = mapH - (kRRMapLogicalH + kRRFocusPadY);
    CGFloat maxY = kRRFocusPadY;
    return CGPointMake(MAX(minX, MIN(maxX, desiredX)),
                       MAX(minY, MIN(maxY, desiredY)));
}

- (void)autoCenterSelectedAreaForExpandedDrawer {
    CGFloat mapH = kRRMapCompactH;
    NSDictionary *ad = (_selectedArea.length > 0) ? [self areaDicts][_selectedArea] : nil;
    if (!ad) return;
    CGFloat ax = [ad[@"ax"] floatValue];
    CGFloat ay = [ad[@"ay"] floatValue];
    CGFloat sx = ax * _zoomScale + _zoomTX;
    CGFloat sy = ay * _zoomScale + _zoomTY;
    CGFloat baseY = (mapH - kRRMapLogicalH) * 0.5;
    CGFloat wantPanX = kRRMapLogicalW * 0.5 - sx;
    CGFloat wantPanY = (mapH * 0.5 - sy) - baseY;
    _panOffset = [self clampedPanOffset:CGPointMake(wantPanX, wantPanY)];
}

- (void)layoutStageAnimated:(BOOL)animated {
    CGFloat vh = self.view.bounds.size.height;
    if (vh < 200.0) vh = 367.0;
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat drawerY = mapH;
    CGFloat tableY = drawerY + kRRDrawerHeaderH;

    void (^apply)(void) = ^{
        self->_mapViewport.frame = CGRectMake(0, 0, kRRMapLogicalW, mapH);
        self->_drawerHeader.frame = CGRectMake(0, drawerY, kRRMapLogicalW, kRRDrawerHeaderH);
        self->_tableView.frame = CGRectMake(0, tableY, kRRMapLogicalW, vh - tableY);
        self->_tableView.contentInset = UIEdgeInsetsMake(0, 0, self->_miniInset, 0);
        self->_tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, self->_miniInset, 0);
        [self->_expandBtn setTitle:(self->_drawerExpanded ? @"▼" : @"▲") forState:UIControlStateNormal];
        self->_bezelBottomLine.frame = CGRectMake(0, mapH - 1.0, kRRMapLogicalW, 1.0);
        self->_pillOverlayView.frame = CGRectMake(0, 0, kRRMapLogicalW, mapH);
        [self applyMapPosition];
    };

    if (animated) {
        [UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:apply completion:nil];
    } else {
        apply();
    }
}

#pragma mark - Scope Loading & 1:1 Vector Focus Bake (STRICT Single-Active Bitmap)

- (void)loadOverviewBitmapForCurrentScope {
    // Release focus image before loading overview so peak memory stays minimal
    _focusMapImage = nil;
    _mapImageView.image = nil;
    NSString *imgName = (_scope == 0) ? @"map_china_base@2x" : @"map_world_base@2x";
    NSString *ip = [[NSBundle mainBundle] pathForResource:imgName ofType:@"png"];
    if (ip) {
        _mapImageView.image = [UIImage imageWithContentsOfFile:ip];
    }
    _bezelTopLine.hidden = YES;
    _bezelBottomLine.hidden = YES;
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
         9.0/255.0, 16.0/255.0, 26.0/255.0, 1.0
    };
    CGFloat locs[2] = {0.0, 1.0};
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGPoint gCenter = CGPointMake(sz.width * 0.50, sz.height * 0.46);
    CGFloat gRadius = hypotf(sz.width * 0.62, sz.height * 0.66);
    CGContextDrawRadialGradient(ctx, grad, gCenter, 0.0, gCenter, gRadius, kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);

    CGFloat ox = _zoomTX + kRRFocusPadX;
    CGFloat oy = _zoomTY + kRRFocusPadY;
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

        // Warm gold tint wash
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
    _bezelBottomLine.hidden = NO;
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
    _filterSeg.selectedSegmentIndex = 0;

    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapScope = target;
    prefs.lastMapRegion = @"";
    prefs.lastMapArea = @"";
    [prefs saveToDisk];

    [self loadScopeAssets:target];
    _selectedArea = (target == 0) ? @"全国" : @"__FEATURED__";
    [self applyMapPosition];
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
        btn.tag = 0;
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
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat yBase = (mapH - kRRMapLogicalH) * 0.5;
    NSArray *regs = [self regionArray];
    for (NSUInteger i = 0; i < [_level1Pills count] && i < [regs count]; i++) {
        UIButton *btn = _level1Pills[i];
        NSDictionary *r = regs[i];
        CGFloat lx = [r[@"lx"] floatValue];
        CGFloat ly = [r[@"ly"] floatValue] + yBase;
        btn.center = CGPointMake(lx, ly);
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
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat yBase = (mapH - kRRMapLogicalH) * 0.5;
    NSDictionary *areas = [self areaDicts];
    for (UIButton *btn in _level2Pills) {
        NSString *k = btn.accessibilityLabel;
        NSDictionary *ad = areas[k];
        if (!ad) continue;
        CGFloat lx = [ad[@"lx"] floatValue];
        CGFloat ly = [ad[@"ly"] floatValue];
        CGFloat sx = lx * _zoomScale + _zoomTX + _panOffset.x;
        CGFloat sy = ly * _zoomScale + _zoomTY + _panOffset.y + yBase;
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
    if (_drawerExpanded) [self toggleDrawerExpanded];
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
    else [self reloadStationsForSelection];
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
    CGFloat pad = 0.78;
    CGFloat maxS = isEurope ? 6.5 : ((_scope == 0) ? 3.2 : 3.6);
    if (_scope == 0 && [region[@"name"] isEqualToString:@"华南"]) maxS = 2.85;
    CGFloat s = MAX(1.35, MIN(maxS, MIN((kRRMapLogicalW * pad) / bw, (kRRMapLogicalH * pad) / bh)));
    CGFloat cx = (x0 + x1) * 0.5;
    CGFloat cy = (y0 + y1) * 0.5;
    _zoomScale = s;
    _zoomTX = kRRMapLogicalW * 0.5 - cx * s;
    _zoomTY = kRRMapLogicalH * 0.5 - cy * s;
}

- (void)applyMapPosition {
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat yBase = (mapH - kRRMapLogicalH) * 0.5;
    if (!_zoomedRegion) {
        _mapImageView.frame = CGRectMake(0, yBase, kRRMapLogicalW, kRRMapLogicalH);
        [self repositionLevel1Pills];
    } else {
        // Pure GPU position shift on the 1:1 baked 360x228 canvas (zero scaling, zero redraw!)
        _mapImageView.bounds = CGRectMake(0, 0, kRRFocusCanvasW, kRRFocusCanvasH);
        _mapImageView.center = CGPointMake(kRRMapLogicalW * 0.5 + _panOffset.x,
                                           mapH * 0.5 + _panOffset.y);
        [self repositionLevel2Pills];
    }
    [self updateBeaconCenter];
}

- (CGPoint)clampedPanOffset:(CGPoint)offset {
    if (!_zoomedRegion) return CGPointZero;
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat limitX = kRRFocusPadX;
    // Vertically, the 228pt baked canvas has extra slack when drawer is expanded (mapH=108)!
    CGFloat limitY = kRRFocusPadY + MAX(0.0, (kRRMapLogicalH - mapH) * 0.5);
    return CGPointMake(MAX(-limitX, MIN(limitX, offset.x)),
                       MAX(-limitY, MIN(limitY, offset.y)));
}

- (void)zoomToRegionNamed:(NSString *)regionName animated:(BOOL)animated {
    NSDictionary *reg = [self regionDictNamed:regionName];
    if (!reg) return;
    _zoomedRegion = [regionName copy];
    _panOffset = CGPointZero;
    [self computeZoomForRegion:reg];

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

    if (_drawerExpanded) {
        [self autoCenterSelectedAreaForExpandedDrawer];
    }

    // Bake 1:1 vector focus image & drop overview bitmap (strict single active!)
    [self refreshFocusImageIfZoomed];
    [self rebuildLevel2PillsForRegion:reg];
    [self reloadStationsForSelection];
    [self applyMapPosition];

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
    [self applyMapPosition];

    _selectedArea = (_scope == 0) ? @"全国" : @"__FEATURED__";
    [self reloadStationsForSelection];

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
    } else {
        if (_drawerExpanded) {
            [self autoCenterSelectedAreaForExpandedDrawer];
        }
        [self refreshFocusImageIfZoomed];
        [self applyMapPosition];
        [self updateLevel2PillSelection];
        [self reloadStationsForSelection];
    }
    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapArea = _selectedArea;
    [prefs saveToDisk];
    [self updateBeaconPositionAndAnimation];
}

#pragma mark - Polygon Hit-Testing & Pan Gestures

- (CGPoint)viewportPointToMapPoint:(CGPoint)vpPt {
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat yBase = (mapH - kRRMapLogicalH) * 0.5;
    CGFloat sy = vpPt.y - yBase;
    if (!_zoomedRegion || _zoomScale <= 1.001) {
        return CGPointMake(vpPt.x, sy);
    }
    CGFloat mx = (vpPt.x - _panOffset.x - _zoomTX) / _zoomScale;
    CGFloat my = (sy - _panOffset.y - _zoomTY) / _zoomScale;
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
    if (_drawerExpanded) {
        [self toggleDrawerExpanded];
        return;
    }
    CGPoint vp = [gr locationInView:_mapViewport];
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

- (void)onMapPan:(UIPanGestureRecognizer *)gr {
    if (!_zoomedRegion) return;
    CGPoint trans = [gr translationInView:_mapViewport];
    if (gr.state == UIGestureRecognizerStateBegan) {
        _panStartOffset = _panOffset;
    } else if (gr.state == UIGestureRecognizerStateChanged) {
        // Pure GPU translation during drag (zero redraw!)
        CGPoint raw = CGPointMake(_panStartOffset.x + trans.x, _panStartOffset.y + trans.y);
        CGPoint clamped = [self clampedPanOffset:raw];
        _panOffset = CGPointMake(clamped.x + (raw.x - clamped.x) * 0.25,
                                 clamped.y + (raw.y - clamped.y) * 0.25);
        [self applyMapPosition];
    } else if (gr.state == UIGestureRecognizerStateEnded || gr.state == UIGestureRecognizerStateCancelled) {
        CGPoint target = [self clampedPanOffset:_panOffset];
        [UIView animateWithDuration:0.20 animations:^{
            self->_panOffset = target;
            [self applyMapPosition];
        }];
    }
}

- (void)simulatePanDelta:(CGPoint)delta ended:(BOOL)ended {
    if (!_zoomedRegion) return;
    CGPoint raw = CGPointMake(_panOffset.x + delta.x, _panOffset.y + delta.y);
    _panOffset = ended ? [self clampedPanOffset:raw] : raw;
    [self applyMapPosition];
}

#pragma mark - Beacon

- (void)updateBeaconCenter {
    RRStation *cur = [RRAudioEngine sharedEngine].currentStation;
    if (!cur || !_mapData) return;
    NSString *key = (_scope == 0) ? cur.province : [cur.countryCode uppercaseString];
    NSDictionary *ad = ([key length] > 0) ? [self areaDicts][key] : nil;
    if (!ad) return;
    CGFloat mapH = _drawerExpanded ? kRRMapCompactH : kRRMapLogicalH;
    CGFloat yBase = (mapH - kRRMapLogicalH) * 0.5;
    CGFloat ax = [ad[@"ax"] floatValue];
    CGFloat ay = [ad[@"ay"] floatValue];
    if (_zoomedRegion) {
        CGFloat sx = ax * _zoomScale + _zoomTX + _panOffset.x;
        CGFloat sy = ay * _zoomScale + _zoomTY + _panOffset.y + yBase;
        _beaconView.center = CGPointMake(sx, sy);
    } else {
        _beaconView.center = CGPointMake(ax, ay + yBase);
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
    _drillChinaBtn.hidden = !showChinaDrill;
    _filterSeg.hidden = showChinaDrill;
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
    _drawerTitleLabel.text = [NSString stringWithFormat:@"%@ · %lu台", prefix, (unsigned long)[_filteredStations count]];
    [_tableView setContentOffset:CGPointZero animated:NO];
    [_tableView reloadData];
}

- (void)onFilterChanged {
    [self selectFilterIndex:_filterSeg.selectedSegmentIndex];
}

- (void)selectFilterIndex:(NSInteger)filterIdx {
    _filterIdx = MAX(0, MIN(3, filterIdx));
    _filterSeg.selectedSegmentIndex = _filterIdx;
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
    NSString *title = _drawerTitleLabel.text ?: @"地图电台";
    [[RRAudioEngine sharedEngine] playStation:st inPlaylist:pool title:title];
    [_tableView reloadData];
}

- (void)onAudioChanged {
    if (_visible) {
        [self updateBeaconPositionAndAnimation];
        [_tableView reloadData];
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
    NSString *title = _drawerTitleLabel.text ?: @"地图电台";
    [[RRAudioEngine sharedEngine] playStation:s inPlaylist:_filteredStations title:title];
    [_tableView reloadData];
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
