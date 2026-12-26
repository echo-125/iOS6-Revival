#import "RRNowPlayingViewController.h"
#import "RRWaveMapViewController.h"
#import "RRTheme.h"
#import "RRLogger.h"
#import "RRLandscapeRadioViewController.h"
#import "RRLandscapeWidgets.h"
#import "RRAudioEngine.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRStreamRelay.h"
#import "RRImageCache.h"
#import <MediaPlayer/MediaPlayer.h>
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>

// Cabinet & dial wheel geometry (292x168 pt)
static const CGFloat kRRCabX = 14.0;
static const CGFloat kRRCabY = 10.0;
static const CGFloat kRRCabW = 292.0;
static const CGFloat kRRCabH = 168.0;
static const CGFloat kRRDialWinX = 10.0;
static const CGFloat kRRDialWinY = 34.0;
static const CGFloat kRRDialWinW = 272.0;
static const CGFloat kRRDialWinH = 106.0;
static const CGFloat kRRSlotW = 52.0;
static const NSInteger kRRMaxSlotPool = 9;

// Meter geometry (relative to meterBezelView, 72x12pt): 4pt side padding, 3pt top/bottom padding
static const CGFloat kRRMeterBezelW = 72.0;
static const CGFloat kRRMeterBezelH = 12.0;
static const CGFloat kRRMeterPadX = 4.0;
static const CGFloat kRRMeterPadY = 3.0;
static const CGFloat kRRMeterGap = 3.0;
static const CGFloat kRRMeterBarW = 10.4; // (72 - 8 - 4*3) / 5
static const CGFloat kRRMeterMaxH = 6.0;  // 12 - 3 - 3

#pragma mark - Reusable Dial Slot View

@interface RRDialSlotView : UIView {
    UIImageView *_scaleView;
    UILabel *_freqLabel;
    UILabel *_locLabel;
    UILabel *_nameLabel;
}
@property (nonatomic, assign) NSInteger slotIndex;
- (void)setScaleTileImage:(UIImage *)tile;
- (void)configureWithStation:(RRStation *)station index:(NSInteger)idx highlighted:(BOOL)hi;
@end

@implementation RRDialSlotView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _scaleView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRSlotW, kRRDialWinH)];
        _scaleView.contentMode = UIViewContentModeScaleToFill;
        [self addSubview:_scaleView];

        _freqLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 6, kRRSlotW - 4, 14)];
        _freqLabel.backgroundColor = [UIColor clearColor];
        _freqLabel.font = [RRTheme monoFontOfSize:10.0 bold:YES];
        _freqLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_freqLabel];

        _locLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 22, kRRSlotW - 4, 13)];
        _locLabel.backgroundColor = [UIColor clearColor];
        _locLabel.font = [UIFont systemFontOfSize:8.5];
        _locLabel.textAlignment = NSTextAlignmentCenter;
        [self addSubview:_locLabel];

        _nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 36, kRRSlotW - 4, 24)];
        _nameLabel.backgroundColor = [UIColor clearColor];
        _nameLabel.font = [UIFont boldSystemFontOfSize:9.0];
        _nameLabel.textAlignment = NSTextAlignmentCenter;
        _nameLabel.numberOfLines = 2;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_nameLabel];
    }
    return self;
}

- (void)setScaleTileImage:(UIImage *)tile {
    _scaleView.image = tile;
}

- (void)configureWithStation:(RRStation *)station index:(NSInteger)idx highlighted:(BOOL)hi {
    self.slotIndex = idx;
    CGFloat freq = 88.1f + fmodf((CGFloat)idx * 0.4f, 19.8f);
    _freqLabel.text = [NSString stringWithFormat:@"%.1f", freq];
    NSString *loc = ([station.province length] > 0) ? station.province
                  : (([station.countryCode length] > 0) ? station.countryCode : @"FM");
    _locLabel.text = loc;
    NSString *shortName = station.name ?: @"电台";
    if ([shortName length] > 8) shortName = [shortName substringToIndex:8];
    _nameLabel.text = shortName;

    if (hi) {
        _freqLabel.textColor = [UIColor colorWithRed:1.0 green:0.86 blue:0.46 alpha:1.0];
        _locLabel.textColor = [UIColor colorWithRed:1.0 green:0.74 blue:0.34 alpha:0.96];
        _nameLabel.textColor = [UIColor whiteColor];
    } else {
        _freqLabel.textColor = [UIColor colorWithRed:0.84 green:0.68 blue:0.40 alpha:0.78];
        _locLabel.textColor = [UIColor colorWithRed:0.74 green:0.60 blue:0.38 alpha:0.68];
        _nameLabel.textColor = [UIColor colorWithRed:0.88 green:0.82 blue:0.70 alpha:0.75];
    }
}

@end

#pragma mark - RRNowPlayingViewController

@interface RRNowPlayingViewController () <UIActionSheetDelegate, UIGestureRecognizerDelegate, UIScrollViewDelegate> {
    UIImageView *_backdropView;

    UIView *_cabinetContainerView;   // (14,10,292,168)
    UIView *_frontRadioView;
    UIView *_backCoverCardView;

    // Front face
    UIImageView *_frontCabinetView;
    UIButton *_bandPillBtn;          // top-left queue/band switcher
    UIImageView *_rxLedView;
    UIView *_meterBezelView;
    NSMutableArray *_signalBars;

    UIView *_dialWindowView;         // (10,34,272,106)
    UIView *_dialWarmOverlay;        // soft amber warm-up veil
    UIScrollView *_dialScrollView;   // horizontal inertial wheel
    UIImageView *_needleView;        // strictly in lower scale zone (y=68..104 in window)
    UIImage *_scaleTileImage;
    NSMutableDictionary *_visibleSlots;
    NSMutableArray *_slotPool;
    NSArray *_boundPlaylist;
    NSInteger _centeredSlotIdx;
    NSInteger _lastTickSlotIdx;
    CFAbsoluteTime _lastTickAt;
    BOOL _syncingScroll;
    BOOL _userDraggingDial;
    NSInteger _dialMidDragSwitchCount;
    NSInteger _dialLockSwitchCount;
    SystemSoundID _tickSoundID;
    BOOL _tickSoundLoaded;

    UIButton *_coverBadgeBtn;        // bottom-left 封面 flip hint
    UIImageView *_coverDotView;
    UIButton *_fullscreenButton;
    UIImageView *_fullscreenIconView;
    UITapGestureRecognizer *_cabinetTapGR;
    BOOL _landscapeSuspended;

    // Back face (292x168)
    UIImageView *_backPlateView;
    UIView *_backCoverFrameView;
    UIImageView *_backCoverImageView;
    UIImageView *_coverGlassView;
    UILabel *_coverSourceLabel;
    UILabel *_coverTitleLabel;
    UILabel *_coverSubtitleLabel;
    UILabel *_coverHintLabel;

    // Telemetry & track
    UIImageView *_ledView;
    UILabel *_signalLabel;        // telemetry line (tag 799)
    UIView *_bufferTrackView;     // 160 x 2.5 (tag 797)
    UIView *_bufferFillView;      // (tag 798)
    UILabel *_trackLabel;
    UIView *_marqueeClip;
    UILabel *_marqueeLabel;

    // Deck
    UIImageView *_deckView;
    UIButton *_timerBtn;
    UIImageView *_timerIcon;
    UILabel *_timerLabel;
    UIButton *_infoBtn;
    UIButton *_prevBtn;
    UIButton *_playBtn;
    UIActivityIndicatorView *_playSpinner;
    UIButton *_nextBtn;
    MPVolumeView *_volumeView;

    // Nav
    UILabel *_navTitleLabel;
    UILabel *_navSubLabel;

    // Visualizer / display link
    CADisplayLink *_displayLink;
    NSInteger _displayTick;
    CGFloat _meterEnergy;
    CGFloat _barLevels[5];
    CGFloat _rxPulse;
    NSInteger _lastPulseCount;
    CFAbsoluteTime _lastTelemetryAt;
    BOOL _appActive;

    RRAudioState _lastWarmState;
    NSString *_lastTrackKey;
    BOOL _showsPlayingLED;
    BOOL _showsPauseIcon;
    BOOL _showingBack;
    BOOL _flipping;
    NSInteger _activeActionSheetKind; // 0=sleep timer, 1=band quick switch
    RRLandscapeRateState _rateState;
    NSString *_rateStationKey;
    BOOL _marqueeActive;
}
@end

@implementation RRNowPlayingViewController

- (BOOL)isShowingPauseIcon { return _showsPauseIcon; }
- (BOOL)isShowingPlayingLED { return _showsPlayingLED; }
- (BOOL)isShowingCoverBack { return _showingBack; }
- (NSInteger)artworkSource { return [RRAudioEngine sharedEngine].artworkSource; }
- (BOOL)isLoading { return [[RRAudioEngine sharedEngine] isLoading]; }
- (NSString *)loadingStageText { return [RRAudioEngine sharedEngine].loadingStageText; }
- (BOOL)isLoadingSpinnerVisible { return (_playSpinner != nil && !_playSpinner.hidden && [_playSpinner isAnimating]); }
- (BOOL)isDisplayLinkPaused { return (_displayLink == nil) ? YES : _displayLink.paused; }
- (NSInteger)dialMidDragSwitchCount { return _dialMidDragSwitchCount; }
- (NSInteger)dialLockSwitchCount { return _dialLockSwitchCount; }
- (BOOL)isCabinetImageLoaded { return (_frontCabinetView != nil && _frontCabinetView.image != nil); }
- (CGRect)cabinetFrame { return _cabinetContainerView ? _cabinetContainerView.frame : CGRectZero; }
- (CGRect)backCardFrame { return _backCoverCardView ? _backCoverCardView.frame : CGRectZero; }
- (CGRect)dialNeedleFrameInWindow { return _needleView ? _needleView.frame : CGRectZero; }
- (CGRect)dialTextZoneInWindow { return CGRectMake(0, 0, kRRDialWinW, 60.0); }
- (UIScrollView *)dialScrollView { return _dialScrollView; }

- (NSString *)artworkSourceLabel {
    NSInteger src = [RRAudioEngine sharedEngine].artworkSource;
    if (src >= 2 && [RRAudioEngine sharedEngine].albumArtwork) return @"ALBUM ART";
    if (src >= 1 && [RRAudioEngine sharedEngine].stationArtwork) return @"STATION COVER";
    return @"RETRO VINYL";
}

- (CGFloat)meterBarHeightAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_signalBars count]) return 0.0;
    UIView *bar = _signalBars[(NSUInteger)index];
    return bar.frame.size.height;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"正在播放";
        _visibleSlots = [NSMutableDictionary dictionary];
        _slotPool = [NSMutableArray array];
        _centeredSlotIdx = -1;
        _lastTickSlotIdx = -1;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _appActive = ([UIApplication sharedApplication].applicationState == UIApplicationStateActive);
    self.view.backgroundColor = [UIColor blackColor];
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"收起"
                                                                           style:UIBarButtonItemStyleBordered
                                                                          target:self
                                                                          action:@selector(onClose)];

    UIBarButtonItem *favItem = [[UIBarButtonItem alloc] initWithTitle:@"收藏"
                                                                style:UIBarButtonItemStyleBordered
                                                               target:self
                                                               action:@selector(onToggleFav)];
    [self applyFavTitleAttributes:favItem favorited:NO];
    self.navigationItem.rightBarButtonItem = favItem;

    UIView *tv = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 180, 38)];
    tv.backgroundColor = [UIColor clearColor];
    _navTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 2, 180, 20)];
    _navTitleLabel.backgroundColor = [UIColor clearColor];
    _navTitleLabel.opaque = NO;
    _navTitleLabel.textAlignment = NSTextAlignmentCenter;
    _navTitleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    _navTitleLabel.textColor = [UIColor whiteColor];
    _navTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [tv addSubview:_navTitleLabel];
    _navSubLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 22, 180, 14)];
    _navSubLabel.backgroundColor = [UIColor clearColor];
    _navSubLabel.opaque = NO;
    _navSubLabel.textAlignment = NSTextAlignmentCenter;
    _navSubLabel.font = [UIFont systemFontOfSize:10.0];
    _navSubLabel.textColor = [UIColor colorWithWhite:0.74 alpha:1.0];
    _navSubLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [tv addSubview:_navSubLabel];
    self.navigationItem.titleView = tv;

    _backdropView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 320, 416)];
    _backdropView.image = [RRTheme nowPlayingBackdropImage];
    [self.view addSubview:_backdropView];

    [self loadTickSound];
    [self buildFlipCabinet];
    [self buildStatusAndTrack];
    [self buildControlDeck];
    [self setupDisplayLink];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineMetadataDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineStationDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineArtworkDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineSleepTimerDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRStationStoreDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(purgeForImmersiveLandscape) name:RRDidEnterImmersiveLandscapeNotification object:nil];
    [nc addObserver:self selector:@selector(onAppResignActive) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onAppBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self refreshUI];
}

- (void)loadTickSound {
    if (_tickSoundLoaded) return;
    NSURL *url = [[NSBundle mainBundle] URLForResource:@"tick" withExtension:@"wav"];
    if (url) {
        AudioServicesCreateSystemSoundID((__bridge CFURLRef)url, &_tickSoundID);
        _tickSoundLoaded = YES;
    }
}

- (void)playThrottledTick {
    if (!_tickSoundLoaded) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _lastTickAt < 0.05) return; // >= 50ms throttle
    _lastTickAt = now;
    AudioServicesPlaySystemSound(_tickSoundID);
}

#pragma mark - Flip Cabinet (292x168 Walnut Dial Wheel)

- (void)buildFlipCabinet {
    _cabinetContainerView = [[UIView alloc] initWithFrame:CGRectMake(kRRCabX, kRRCabY, kRRCabW, kRRCabH)];
    _cabinetContainerView.tag = 780;
    _cabinetContainerView.backgroundColor = [UIColor clearColor];
    [self.view addSubview:_cabinetContainerView];

    // ---------- FRONT FACE ----------
    _frontRadioView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRCabW, kRRCabH)];
    _frontRadioView.tag = 785;
    _frontRadioView.backgroundColor = [UIColor clearColor];
    [_cabinetContainerView addSubview:_frontRadioView];

    _frontCabinetView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRCabW, kRRCabH)];
    _frontCabinetView.image = [RRTheme dialWheelCabinetOfSize:CGSizeMake(kRRCabW, kRRCabH)];
    [_frontRadioView addSubview:_frontCabinetView];

    // Top-left band/queue quick-switch pill (y=8..30 slot)
    _bandPillBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _bandPillBtn.frame = CGRectMake(14, 10, 152, 18);
    [_bandPillBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(152, 18)] forState:UIControlStateNormal];
    _bandPillBtn.titleLabel.font = [UIFont boldSystemFontOfSize:9.5];
    [_bandPillBtn setTitleColor:[UIColor colorWithRed:0.98 green:0.84 blue:0.46 alpha:1.0] forState:UIControlStateNormal];
    [_bandPillBtn setTitle:@"精选电台 ▾" forState:UIControlStateNormal];
    _bandPillBtn.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_bandPillBtn addTarget:self action:@selector(onBandPillTap) forControlEvents:UIControlEventTouchUpInside];
    [_frontRadioView addSubview:_bandPillBtn];

    // RX data-flow pulse LED inside top slot (next to baked RX label)
    _rxLedView = [[UIImageView alloc] initWithFrame:CGRectMake(kRRCabW - 102, 13.5, 11, 11)];
    _rxLedView.tag = 779;
    _rxLedView.image = [RRTheme rxPulseLedImage];
    _rxLedView.backgroundColor = [UIColor clearColor];
    _rxLedView.hidden = YES;
    [_frontRadioView addSubview:_rxLedView];

    // Strictly recessed 5-bar meter bezel in top slot right edge
    _meterBezelView = [[UIView alloc] initWithFrame:CGRectMake(kRRCabW - 86, 13, kRRMeterBezelW, kRRMeterBezelH)];
    _meterBezelView.tag = 796;
    _meterBezelView.backgroundColor = [UIColor colorWithRed:0.18 green:0.10 blue:0.03 alpha:0.90];
    _meterBezelView.layer.cornerRadius = 2.5;
    _meterBezelView.layer.borderWidth = 0.8;
    _meterBezelView.layer.borderColor = [UIColor colorWithRed:0.54 green:0.38 blue:0.16 alpha:0.70].CGColor;
    _meterBezelView.clipsToBounds = YES;
    [_frontRadioView addSubview:_meterBezelView];

    _signalBars = [NSMutableArray array];
    for (NSUInteger i = 0; i < 5; i++) {
        CGFloat x = kRRMeterPadX + (CGFloat)i * (kRRMeterBarW + kRRMeterGap);
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(x, kRRMeterPadY + kRRMeterMaxH, kRRMeterBarW, 0.0)];
        bar.tag = 772 + (NSInteger)i;
        bar.opaque = YES;
        bar.backgroundColor = [UIColor colorWithRed:0.28 green:0.16 blue:0.05 alpha:0.80];
        bar.userInteractionEnabled = NO;
        [_meterBezelView addSubview:bar];
        [_signalBars addObject:bar];
    }

    // Core horizontal inertial dial wheel glass window (10,34,272,106)
    _dialWindowView = [[UIView alloc] initWithFrame:CGRectMake(kRRDialWinX, kRRDialWinY, kRRDialWinW, kRRDialWinH)];
    _dialWindowView.tag = 770;
    _dialWindowView.backgroundColor = [UIColor clearColor];
    _dialWindowView.clipsToBounds = YES;
    [_frontRadioView addSubview:_dialWindowView];

    _dialWarmOverlay = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRDialWinW, kRRDialWinH)];
    _dialWarmOverlay.backgroundColor = [UIColor colorWithRed:0.98 green:0.72 blue:0.24 alpha:0.14];
    _dialWarmOverlay.alpha = 0.25;
    _dialWarmOverlay.userInteractionEnabled = NO;
    [_dialWindowView addSubview:_dialWarmOverlay];

    _scaleTileImage = [RRTheme dialScaleTileOfSize:CGSizeMake(kRRSlotW, kRRDialWinH)];

    _dialScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, kRRDialWinW, kRRDialWinH)];
    _dialScrollView.delegate = self;
    _dialScrollView.showsHorizontalScrollIndicator = NO;
    _dialScrollView.decelerationRate = UIScrollViewDecelerationRateFast;
    _dialScrollView.backgroundColor = [UIColor clearColor];
    CGFloat inset = (kRRDialWinW - kRRSlotW) * 0.5; // 110pt so first/last slot centers under needle
    _dialScrollView.contentInset = UIEdgeInsetsMake(0, inset, 0, inset);
    [_dialWindowView addSubview:_dialScrollView];

    // Fixed orange-red glowing tuning needle strictly in lower scale zone (y=68..104 -> NEVER overlaps text!)
    _needleView = [[UIImageView alloc] initWithFrame:CGRectMake(floorf((kRRDialWinW - 12.0) * 0.5), 68.0, 12.0, 36.0)];
    _needleView.tag = 771;
    _needleView.image = [RRTheme dialWheelNeedleImageOfHeight:36.0];
    _needleView.userInteractionEnabled = NO;
    [_dialWindowView addSubview:_needleView];

    // Bottom-left 封面 tap badge with mini live artwork dot
    _coverBadgeBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _coverBadgeBtn.frame = CGRectMake(14, 144, 58, 18);
    [_coverBadgeBtn setBackgroundImage:[RRTheme mapPillImageSelected:NO size:CGSizeMake(58, 18)] forState:UIControlStateNormal];
    [_coverBadgeBtn addTarget:self action:@selector(onFlipBadgeTap) forControlEvents:UIControlEventTouchUpInside];
    _coverDotView = [[UIImageView alloc] initWithFrame:CGRectMake(5, 3, 12, 12)];
    _coverDotView.layer.cornerRadius = 2.0;
    _coverDotView.clipsToBounds = YES;
    _coverDotView.image = [RRTheme retroVinylArtworkOfSize:12.0];
    _coverDotView.userInteractionEnabled = NO;
    [_coverBadgeBtn addSubview:_coverDotView];
    UILabel *coverTxt = [[UILabel alloc] initWithFrame:CGRectMake(20, 1, 34, 16)];
    coverTxt.backgroundColor = [UIColor clearColor];
    coverTxt.font = [UIFont boldSystemFontOfSize:9.5];
    coverTxt.textColor = [UIColor colorWithRed:0.96 green:0.86 blue:0.64 alpha:1.0];
    coverTxt.text = @"封面";
    coverTxt.userInteractionEnabled = NO;
    [_coverBadgeBtn addSubview:coverTxt];
    [_frontRadioView addSubview:_coverBadgeBtn];

    // Bottom-right fullscreen expand icon: 20x20pt glyph inside a 36x36pt hit zone.
    _fullscreenButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _fullscreenButton.frame = CGRectMake(kRRCabW - 40, kRRCabH - 36, 36, 36);
    _fullscreenButton.tag = 786;
    _fullscreenButton.backgroundColor = [UIColor clearColor];
    _fullscreenButton.showsTouchWhenHighlighted = NO;
    _fullscreenButton.adjustsImageWhenHighlighted = NO;
    [_fullscreenButton addTarget:self action:@selector(onFullscreenTap) forControlEvents:UIControlEventTouchUpInside];
    _fullscreenIconView = [[UIImageView alloc] initWithFrame:CGRectMake(8, 8, 20, 20)];
    _fullscreenIconView.tag = 787;
    _fullscreenIconView.image = [RRTheme fullscreenExpandBadgeImage];
    _fullscreenIconView.backgroundColor = [UIColor clearColor];
    _fullscreenIconView.userInteractionEnabled = NO;
    [_fullscreenButton addSubview:_fullscreenIconView];
    [_frontRadioView addSubview:_fullscreenButton];

    // ---------- BACK FACE (292x168) ----------
    _backCoverCardView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRCabW, kRRCabH)];
    _backCoverCardView.tag = 790;
    _backCoverCardView.backgroundColor = [UIColor clearColor];
    _backCoverCardView.hidden = YES;
    [_cabinetContainerView addSubview:_backCoverCardView];

    _backPlateView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRCabW, kRRCabH)];
    _backPlateView.image = [RRTheme vintageRadioBackplateOfSize:CGSizeMake(kRRCabW, kRRCabH)];
    [_backCoverCardView addSubview:_backPlateView];

    _backCoverFrameView = [[UIView alloc] initWithFrame:CGRectMake(14, 18, 132, 132)];
    _backCoverFrameView.tag = 791;
    _backCoverFrameView.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.85];
    [_backCoverCardView addSubview:_backCoverFrameView];

    _backCoverImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 132, 132)];
    _backCoverImageView.backgroundColor = [UIColor clearColor];
    _backCoverImageView.contentMode = UIViewContentModeScaleToFill;
    _backCoverImageView.image = [RRTheme retroVinylArtworkOfSize:132.0];
    [_backCoverFrameView addSubview:_backCoverImageView];

    _coverGlassView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 132, 132)];
    _coverGlassView.image = [RRTheme coverGlassOverlayOfSize:132.0];
    _coverGlassView.backgroundColor = [UIColor clearColor];
    [_backCoverFrameView addSubview:_coverGlassView];

    _coverSourceLabel = [[UILabel alloc] initWithFrame:CGRectMake(158, 22, 120, 14)];
    _coverSourceLabel.tag = 792;
    _coverSourceLabel.backgroundColor = [UIColor clearColor];
    _coverSourceLabel.font = [UIFont boldSystemFontOfSize:10.0];
    _coverSourceLabel.textColor = [UIColor colorWithRed:0.98 green:0.76 blue:0.30 alpha:1.0];
    _coverSourceLabel.text = @"RETRO VINYL";
    [_backCoverCardView addSubview:_coverSourceLabel];

    _coverTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(158, 40, 120, 40)];
    _coverTitleLabel.tag = 793;
    _coverTitleLabel.backgroundColor = [UIColor clearColor];
    _coverTitleLabel.font = [UIFont boldSystemFontOfSize:14.0];
    _coverTitleLabel.textColor = [UIColor whiteColor];
    _coverTitleLabel.numberOfLines = 2;
    _coverTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_backCoverCardView addSubview:_coverTitleLabel];

    _coverSubtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(158, 84, 120, 38)];
    _coverSubtitleLabel.tag = 794;
    _coverSubtitleLabel.backgroundColor = [UIColor clearColor];
    _coverSubtitleLabel.font = [UIFont systemFontOfSize:11.0];
    _coverSubtitleLabel.textColor = [UIColor colorWithRed:0.80 green:0.79 blue:0.76 alpha:1.0];
    _coverSubtitleLabel.numberOfLines = 2;
    _coverSubtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_backCoverCardView addSubview:_coverSubtitleLabel];

    _coverHintLabel = [[UILabel alloc] initWithFrame:CGRectMake(158, 134, 120, 14)];
    _coverHintLabel.tag = 795;
    _coverHintLabel.backgroundColor = [UIColor clearColor];
    _coverHintLabel.font = [UIFont systemFontOfSize:10.0];
    _coverHintLabel.textColor = [UIColor colorWithRed:0.80 green:0.58 blue:0.22 alpha:0.95];
    _coverHintLabel.text = @"轻点翻回调谐滚轮";
    [_backCoverCardView addSubview:_coverHintLabel];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onCabinetTap:)];
    tap.numberOfTapsRequired = 1;
    tap.cancelsTouchesInView = YES;
    tap.delegate = self;
    _cabinetTapGR = tap;
    [_cabinetContainerView addGestureRecognizer:tap];
}

#pragma mark - Dial Wheel Reuse Pool & Zero-Mid-Drag Switching

- (RRDialSlotView *)dequeueSlot {
    RRDialSlotView *slot = nil;
    if ([_slotPool count] > 0) {
        slot = [_slotPool lastObject];
        [_slotPool removeLastObject];
    } else {
        slot = [[RRDialSlotView alloc] initWithFrame:CGRectMake(0, 0, kRRSlotW, kRRDialWinH)];
    }
    if (!_scaleTileImage) {
        _scaleTileImage = [RRTheme dialScaleTileOfSize:CGSizeMake(kRRSlotW, kRRDialWinH)];
    }
    [slot setScaleTileImage:_scaleTileImage];
    return slot;
}

- (NSInteger)nearestSlotIndexForOffsetX:(CGFloat)offsetX {
    if ([_boundPlaylist count] == 0) return 0;
    CGFloat centerX = offsetX + kRRDialWinW * 0.5;
    NSInteger idx = (NSInteger)lround((centerX - kRRSlotW * 0.5) / kRRSlotW);
    return MAX(0, MIN((NSInteger)[_boundPlaylist count] - 1, idx));
}

- (CGFloat)offsetXForSlotIndex:(NSInteger)idx {
    return (CGFloat)idx * kRRSlotW - _dialScrollView.contentInset.left;
}

- (void)layoutVisibleDialSlots {
    NSUInteger count = [_boundPlaylist count];
    if (count == 0) return;
    NSInteger centerIdx = [self nearestSlotIndexForOffsetX:_dialScrollView.contentOffset.x];
    NSInteger minIdx = MAX(0, centerIdx - 3);
    NSInteger maxIdx = MIN((NSInteger)count - 1, centerIdx + 3);

    NSMutableArray *toRemove = [NSMutableArray array];
    for (NSNumber *k in _visibleSlots) {
        NSInteger idx = [k integerValue];
        if (idx < minIdx || idx > maxIdx) [toRemove addObject:k];
    }
    for (NSNumber *k in toRemove) {
        RRDialSlotView *slot = _visibleSlots[k];
        [slot removeFromSuperview];
        [_visibleSlots removeObjectForKey:k];
        if ([_slotPool count] < kRRMaxSlotPool) [_slotPool addObject:slot];
    }

    for (NSInteger idx = minIdx; idx <= maxIdx; idx++) {
        RRDialSlotView *slot = _visibleSlots[@(idx)];
        if (!slot) {
            slot = [self dequeueSlot];
            [_dialScrollView addSubview:slot];
            _visibleSlots[@(idx)] = slot;
        }
        slot.frame = CGRectMake((CGFloat)idx * kRRSlotW, 0, kRRSlotW, kRRDialWinH);
        [slot configureWithStation:_boundPlaylist[(NSUInteger)idx] index:idx highlighted:(idx == centerIdx)];
    }

    if (centerIdx != _centeredSlotIdx) {
        _centeredSlotIdx = centerIdx;
        if (_userDraggingDial && centerIdx != _lastTickSlotIdx) {
            _lastTickSlotIdx = centerIdx;
            [self playThrottledTick];
        }
    }
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    (void)scrollView;
    _userDraggingDial = YES;
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    (void)scrollView;
    // STRICT zero-jank rule: NEVER call AVPlayer / playStation: inside scrollViewDidScroll!
    [self layoutVisibleDialSlots];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    (void)scrollView;
    if (!decelerate) {
        [self snapAndLockDialSelection];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    (void)scrollView;
    [self snapAndLockDialSelection];
}

- (void)snapAndLockDialSelection {
    _userDraggingDial = NO;
    if ([_boundPlaylist count] == 0) return;
    NSInteger idx = [self nearestSlotIndexForOffsetX:_dialScrollView.contentOffset.x];
    CGFloat targetX = [self offsetXForSlotIndex:idx];
    _syncingScroll = YES;
    [_dialScrollView setContentOffset:CGPointMake(targetX, 0) animated:YES];
    _syncingScroll = NO;
    [self layoutVisibleDialSlots];

    RRStation *want = _boundPlaylist[(NSUInteger)idx];
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if (!e.currentStation || ![[e.currentStation normalizedURLKey] isEqualToString:[want normalizedURLKey]]) {
        _dialLockSwitchCount++;
        [e playStation:want inPlaylist:_boundPlaylist];
    }
}

- (void)resetDialCounters {
    _dialMidDragSwitchCount = 0;
    _dialLockSwitchCount = 0;
}

- (void)simulateDialScrollBySlots:(NSInteger)slotDelta lockOnEnd:(BOOL)lock {
    if ([_boundPlaylist count] < 2) return;
    NSInteger startIdx = [self nearestSlotIndexForOffsetX:_dialScrollView.contentOffset.x];
    NSInteger targetIdx = MAX(0, MIN((NSInteger)[_boundPlaylist count] - 1, startIdx + slotDelta));
    NSInteger beforeSwitches = _dialLockSwitchCount;
    _userDraggingDial = YES;
    NSInteger steps = (slotDelta >= 0) ? slotDelta : -slotDelta;
    CGFloat startX = [self offsetXForSlotIndex:startIdx];
    CGFloat endX = [self offsetXForSlotIndex:targetIdx];
    for (NSInteger i = 1; i <= steps; i++) {
        CGFloat t = (steps > 0) ? ((CGFloat)i / (CGFloat)steps) : 1.0;
        CGFloat x = startX + (endX - startX) * t;
        [_dialScrollView setContentOffset:CGPointMake(x, 0) animated:NO];
        [self layoutVisibleDialSlots];
    }
    _dialMidDragSwitchCount += (_dialLockSwitchCount - beforeSwitches);
    if (lock) {
        [self snapAndLockDialSelection];
    } else {
        _userDraggingDial = NO;
    }
}

- (void)syncNeedleToStation {
    NSArray *list = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    BOOL listChanged = ([list count] != [_boundPlaylist count]);
    if (!listChanged && [list count] > 0) {
        NSString *k0 = [((RRStation *)list[0]) normalizedURLKey];
        NSString *b0 = [((RRStation *)_boundPlaylist[0]) normalizedURLKey];
        if (![k0 isEqualToString:b0]) listChanged = YES;
    }
    if (listChanged) {
        _boundPlaylist = [list copy];
        for (NSNumber *k in _visibleSlots) {
            UIView *v = _visibleSlots[k];
            [v removeFromSuperview];
        }
        [_visibleSlots removeAllObjects];
        CGFloat cw = ([_boundPlaylist count] > 0) ? ((CGFloat)[_boundPlaylist count] * kRRSlotW) : kRRSlotW;
        _dialScrollView.contentSize = CGSizeMake(cw, kRRDialWinH);
    }

    RRStation *st = [RRAudioEngine sharedEngine].currentStation;
    if (!_userDraggingDial && [_boundPlaylist count] > 0 && st) {
        NSString *key = [st normalizedURLKey];
        for (NSUInteger i = 0; i < [_boundPlaylist count]; i++) {
            if ([[((RRStation *)_boundPlaylist[i]) normalizedURLKey] isEqualToString:key]) {
                CGFloat ox = [self offsetXForSlotIndex:(NSInteger)i];
                if (fabsf(_dialScrollView.contentOffset.x - ox) > 1.0) {
                    _syncingScroll = YES;
                    [_dialScrollView setContentOffset:CGPointMake(ox, 0) animated:NO];
                    _syncingScroll = NO;
                }
                break;
            }
        }
    }
    [self layoutVisibleDialSlots];

    // Update top-left band/queue pill title
    NSString *pt = [RRAudioEngine sharedEngine].playlistTitle;
    if ([pt length] == 0) pt = @"精选电台";
    if ([pt rangeOfString:@"台"].location == NSNotFound) {
        [_bandPillBtn setTitle:[NSString stringWithFormat:@"%@ · %lu台 ▾", pt, (unsigned long)[_boundPlaylist count]] forState:UIControlStateNormal];
    } else {
        [_bandPillBtn setTitle:[NSString stringWithFormat:@"%@ ▾", pt] forState:UIControlStateNormal];
    }
}

#pragma mark - Cabinet Gestures & Transitions

- (void)onBandPillTap {
    _activeActionSheetKind = 1;
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"快速切换调谐队列"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:@"精选电台", @"国家总台", @"华语音乐", @"全球精选", @"我的收藏", nil];
    [sheet showInView:self.view];
}

- (void)onFlipBadgeTap {
    if (!_flipping) [self flipCoverCardAnimated:YES];
}

- (void)onCabinetTap:(UITapGestureRecognizer *)gr {
    if (_flipping) return;
    if (_showingBack) {
        [self flipCoverCardAnimated:YES];
        return;
    }
    CGPoint p = [gr locationInView:_frontRadioView];
    [self handleCabinetTapAtPoint:p];
}

- (void)handleCabinetTapAtPoint:(CGPoint)pointInFrontView {
    if (_flipping) return;
    if (_showingBack) {
        [self flipCoverCardAnimated:YES];
        return;
    }
    if (_fullscreenButton && CGRectContainsPoint(_fullscreenButton.frame, pointInFrontView)) return;
    if (_bandPillBtn && CGRectContainsPoint(_bandPillBtn.frame, pointInFrontView)) return;
    if (_dialWindowView && CGRectContainsPoint(_dialWindowView.frame, pointInFrontView)) return;
    [self flipCoverCardAnimated:YES];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    if (gestureRecognizer == _cabinetTapGR && !_showingBack) {
        CGPoint p = [touch locationInView:_frontRadioView];
        if (_fullscreenButton && CGRectContainsPoint(_fullscreenButton.frame, p)) return NO;
        if (_bandPillBtn && CGRectContainsPoint(_bandPillBtn.frame, p)) return NO;
        if (_coverBadgeBtn && CGRectContainsPoint(_coverBadgeBtn.frame, p)) return NO;
        if (_dialWindowView && CGRectContainsPoint(_dialWindowView.frame, p)) return NO;
    }
    return YES;
}

- (void)onFullscreenTap {
    if (self.presentedViewController || _flipping) return;
    RRLandscapeRadioViewController *vc = [[RRLandscapeRadioViewController alloc] init];
    [RRLandscapeRadioViewController setLandscapeActive:YES];
    [self suspendDisplayLinkForLandscape];
    [self presentViewController:vc animated:YES completion:nil];
}

- (void)suspendDisplayLinkForLandscape {
    _landscapeSuspended = YES;
    if (_displayLink) _displayLink.paused = YES;
}

- (void)resumeDisplayLinkAfterLandscape {
    _landscapeSuspended = NO;
    [self updateDisplayLinkState];
}

- (BOOL)isDisplayLinkSuspended { return _landscapeSuspended; }

- (NSUInteger)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (void)flipCoverCardAnimated:(BOOL)animated {
    if (_flipping) return;
    BOOL toBack = !_showingBack;
    if (!animated) {
        _frontRadioView.hidden = toBack;
        _backCoverCardView.hidden = !toBack;
        _showingBack = toBack;
        if (toBack) {
            if (_displayLink) _displayLink.paused = YES;
            [self refreshCoverBackContent];
        } else {
            [self updateDisplayLinkState];
        }
        return;
    }
    _flipping = YES;
    if (toBack && _displayLink) _displayLink.paused = YES;
    UIViewAnimationOptions opt = toBack ? UIViewAnimationOptionTransitionFlipFromLeft
                                        : UIViewAnimationOptionTransitionFlipFromRight;
    [UIView transitionWithView:_cabinetContainerView
                      duration:0.55
                       options:opt | UIViewAnimationOptionCurveEaseInOut
                    animations:^{
                        self->_frontRadioView.hidden = toBack;
                        self->_backCoverCardView.hidden = !toBack;
                    }
                    completion:^(BOOL finished) {
                        (void)finished;
                        self->_showingBack = toBack;
                        self->_flipping = NO;
                        if (toBack) {
                            if (self->_displayLink) self->_displayLink.paused = YES;
                            [self refreshCoverBackContent];
                        }
                        [self updateDisplayLinkState];
                    }];
}

- (void)refreshCoverBackContent {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    NSInteger src = e.artworkSource;
    UIImage *art = nil;
    if (src >= 2 && e.albumArtwork) art = e.albumArtwork;
    else if (src >= 1 && e.stationArtwork) art = e.stationArtwork;
    else art = [RRTheme retroVinylArtworkOfSize:132.0];
    _backCoverImageView.image = art;
    _coverDotView.image = art;
    _coverSourceLabel.text = [self artworkSourceLabel];
    NSString *title = ([e.currentStreamTitle length] > 0) ? e.currentStreamTitle : (st.name ?: @"RetroRadio");
    _coverTitleLabel.text = title;
    if (st) {
        _coverSubtitleLabel.text = [NSString stringWithFormat:@"%@\n%@", st.name ?: @"", [st subtitleSummary] ?: @""];
    } else {
        _coverSubtitleLabel.text = @"";
    }
}

#pragma mark - Status, Telemetry & Track

- (void)buildStatusAndTrack {
    _ledView = [[UIImageView alloc] initWithFrame:CGRectMake(60, 184, 10, 10)];
    _ledView.tag = 783;
    _ledView.image = [RRTheme ledImageForState:3];
    [self.view addSubview:_ledView];

    _signalLabel = [[UILabel alloc] initWithFrame:CGRectMake(78, 180, 288, 18)];
    _signalLabel.tag = 799;
    _signalLabel.backgroundColor = [UIColor clearColor];
    _signalLabel.opaque = NO;
    _signalLabel.font = [RRTheme monoFontOfSize:10.0 bold:YES];
    _signalLabel.textColor = [RRTheme amberGlowColor];
    _signalLabel.textAlignment = NSTextAlignmentLeft;
    _signalLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.view addSubview:_signalLabel];

    _bufferTrackView = [[UIView alloc] initWithFrame:CGRectMake(80, 200.5, 160, 2.5)];
    _bufferTrackView.tag = 797;
    _bufferTrackView.backgroundColor = [UIColor colorWithRed:0.14 green:0.15 blue:0.18 alpha:0.92];
    _bufferTrackView.layer.cornerRadius = 1.25;
    _bufferTrackView.clipsToBounds = YES;
    _bufferTrackView.userInteractionEnabled = NO;
    [self.view addSubview:_bufferTrackView];

    _bufferFillView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 0, 2.5)];
    _bufferFillView.tag = 798;
    _bufferFillView.backgroundColor = [UIColor colorWithRed:0.22 green:0.86 blue:0.38 alpha:0.95];
    [_bufferTrackView addSubview:_bufferFillView];

    _trackLabel = [[UILabel alloc] initWithFrame:CGRectMake(18, 206, 284, 32)];
    _trackLabel.tag = 768;
    _trackLabel.backgroundColor = [UIColor clearColor];
    _trackLabel.opaque = NO;
    _trackLabel.font = [UIFont boldSystemFontOfSize:14.0];
    _trackLabel.textColor = [UIColor whiteColor];
    _trackLabel.textAlignment = NSTextAlignmentCenter;
    _trackLabel.numberOfLines = 2;
    _trackLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.view addSubview:_trackLabel];

    _marqueeClip = [[UIView alloc] initWithFrame:CGRectMake(18, 206, 284, 32)];
    _marqueeClip.tag = 769;
    _marqueeClip.backgroundColor = [UIColor clearColor];
    _marqueeClip.clipsToBounds = YES;
    _marqueeClip.hidden = YES;
    _marqueeLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 284, 32)];
    _marqueeLabel.tag = 767;
    _marqueeLabel.font = [UIFont boldSystemFontOfSize:14.0];
    _marqueeLabel.textColor = [UIColor whiteColor];
    _marqueeLabel.backgroundColor = [UIColor clearColor];
    _marqueeLabel.lineBreakMode = NSLineBreakByClipping;
    [_marqueeClip addSubview:_marqueeLabel];
    [self.view addSubview:_marqueeClip];
}

- (void)layoutStatusRowWithText:(NSString *)text color:(UIColor *)color ledState:(NSInteger)ledState {
    _ledView.image = [RRTheme ledImageForState:ledState];
    _signalLabel.text = text ?: @"";
    _signalLabel.textColor = color;
    CGSize sz = [_signalLabel.text sizeWithFont:_signalLabel.font];
    CGFloat clampedW = MIN(sz.width + 2.0, 286.0);
    CGFloat totalW = 10.0 + 6.0 + clampedW;
    CGFloat startX = floorf((320.0 - totalW) * 0.5);
    _ledView.frame = CGRectMake(startX, 184.0, 10.0, 10.0);
    _signalLabel.frame = CGRectMake(startX + 16.0, 180.0, clampedW, 18.0);
}

- (void)setBufferFillFraction:(CGFloat)frac color:(UIColor *)color {
    CGFloat f = MAX(0.0, MIN(1.0, frac));
    _bufferFillView.backgroundColor = color;
    _bufferFillView.frame = CGRectMake(0, 0, 160.0 * f, 2.5);
}

- (void)updateTelemetry {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if (![e isLivePlaying]) return;
    RRStation *st = e.currentStation;
    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    NSString *key = st ? ([st normalizedURLKey] ?: @"") : @"";
    if (![_rateStationKey isEqualToString:key]) {
        RRLandscapeRateStateReset(&_rateState);
        _rateStationKey = [key copy];
    }
    double smoothed = RRLandscapeRateStateStep(&_rateState, CFAbsoluteTimeGetCurrent(),
                                               relay.totalBytesForwarded, st ? st.bitrate : 0);
    double kbps = (smoothed > 0.05) ? smoothed : [e currentTransferKBps];
    if (kbps < 0.1) {
        kbps = (st && st.bitrate > 0) ? ((double)st.bitrate / 8.0) : 0.1;
    }
    NSTimeInterval ahead = [e bufferedAheadSeconds];
    NSString *bufStr = (ahead < 0) ? @"流畅" : [NSString stringWithFormat:@"%.1fs", ahead];
    NSString *icy = (relay.lastMetaint > 0) ? @" · ICY" : @"";
    double latencyMs = e.lastStartLatencyMs;
    NSString *latStr = @"--";
    if (latencyMs >= 1.0) {
        latStr = (latencyMs >= 1000.0) ? [NSString stringWithFormat:@"%.1fs", latencyMs / 1000.0]
                                       : [NSString stringWithFormat:@"%.0fms", latencyMs];
    }
    NSString *txt = [NSString stringWithFormat:@"LIVE · 延迟 %@ · %.1fKB/s · 缓冲 %@%@", latStr, kbps, bufStr, icy];
    [self layoutStatusRowWithText:txt color:[UIColor colorWithRed:0.42 green:0.95 blue:0.55 alpha:1.0] ledState:0];
    UIColor *green = [UIColor colorWithRed:0.22 green:0.86 blue:0.38 alpha:0.95];
    UIColor *amber = [UIColor colorWithRed:0.99 green:0.72 blue:0.20 alpha:0.95];
    if (ahead < 0) [self setBufferFillFraction:1.0 color:green];
    else if (ahead < 0.5) [self setBufferFillFraction:0.22 + (ahead / 0.5) * 0.30 color:amber];
    else [self setBufferFillFraction:MIN(1.0, 0.35 + (ahead / 3.0) * 0.65) color:green];
}

#pragma mark - Control Deck (172 pt)

- (void)buildControlDeck {
    _deckView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 244, 320, 172)];
    _deckView.tag = 781;
    _deckView.image = [RRTheme controlDeckBackgroundOfSize:CGSizeMake(320, 172)];
    _deckView.userInteractionEnabled = YES;
    [self.view addSubview:_deckView];

    _timerBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _timerBtn.frame = CGRectMake(14, 12, 136, 28);
    [_timerBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:NO size:CGSizeMake(136, 28)] forState:UIControlStateNormal];
    [_timerBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:YES size:CGSizeMake(136, 28)] forState:UIControlStateHighlighted];
    _timerIcon = [[UIImageView alloc] initWithFrame:CGRectMake(14, 7, 14, 14)];
    _timerIcon.image = [RRTheme capsuleClockIconHighlighted:NO];
    [_timerBtn addSubview:_timerIcon];
    _timerLabel = [[UILabel alloc] initWithFrame:CGRectMake(34, 5, 96, 18)];
    _timerLabel.backgroundColor = [UIColor clearColor];
    _timerLabel.font = [UIFont boldSystemFontOfSize:12.5];
    _timerLabel.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    _timerLabel.text = @"定时停播";
    [_timerBtn addSubview:_timerLabel];
    [_timerBtn addTarget:self action:@selector(onSleepTap) forControlEvents:UIControlEventTouchUpInside];
    [_deckView addSubview:_timerBtn];

    _infoBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _infoBtn.frame = CGRectMake(170, 12, 136, 28);
    [_infoBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:NO size:CGSizeMake(136, 28)] forState:UIControlStateNormal];
    [_infoBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:YES size:CGSizeMake(136, 28)] forState:UIControlStateHighlighted];
    UIImageView *infoIcon = [[UIImageView alloc] initWithFrame:CGRectMake(14, 7, 14, 14)];
    infoIcon.image = [RRTheme capsuleWaveIcon];
    [_infoBtn addSubview:infoIcon];
    UILabel *infoLabel = [[UILabel alloc] initWithFrame:CGRectMake(34, 5, 96, 18)];
    infoLabel.backgroundColor = [UIColor clearColor];
    infoLabel.font = [UIFont boldSystemFontOfSize:12.5];
    infoLabel.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    infoLabel.text = @"流信息";
    [_infoBtn addSubview:infoLabel];
    [_infoBtn addTarget:self action:@selector(onInfoTap) forControlEvents:UIControlEventTouchUpInside];
    [_deckView addSubview:_infoBtn];

    _prevBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _prevBtn.frame = CGRectMake(28, 52, 48, 44);
    [_prevBtn setImage:[RRTheme transportSkipImageNext:NO size:44.0] forState:UIControlStateNormal];
    [_prevBtn addTarget:self action:@selector(onPrev) forControlEvents:UIControlEventTouchUpInside];
    [_deckView addSubview:_prevBtn];

    _playBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _playBtn.frame = CGRectMake(131, 46, 58, 58);
    _playBtn.tag = 782;
    [_playBtn setImage:[RRTheme transportPlayImagePlaying:NO size:58.0] forState:UIControlStateNormal];
    [_playBtn addTarget:self action:@selector(onTogglePlay) forControlEvents:UIControlEventTouchUpInside];
    [_deckView addSubview:_playBtn];

    _playSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _playSpinner.frame = CGRectMake((58.0 - 37.0) * 0.5, (58.0 - 37.0) * 0.5, 37.0, 37.0);
    _playSpinner.hidesWhenStopped = YES;
    _playSpinner.hidden = YES;
    _playSpinner.userInteractionEnabled = NO;
    [_playBtn addSubview:_playSpinner];

    _nextBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _nextBtn.frame = CGRectMake(244, 52, 48, 44);
    [_nextBtn setImage:[RRTheme transportSkipImageNext:YES size:44.0] forState:UIControlStateNormal];
    [_nextBtn addTarget:self action:@selector(onNext) forControlEvents:UIControlEventTouchUpInside];
    [_deckView addSubview:_nextBtn];

    UIImageView *spMin = [[UIImageView alloc] initWithFrame:CGRectMake(14, 128, 20, 20)];
    spMin.image = [RRTheme volumeSpeakerIconSmall:YES];
    [_deckView addSubview:spMin];
    _volumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(40, 124, 240, 28)];
    _volumeView.backgroundColor = [UIColor clearColor];
    [_deckView addSubview:_volumeView];
    UIImageView *spMax = [[UIImageView alloc] initWithFrame:CGRectMake(286, 128, 20, 20)];
    spMax.image = [RRTheme volumeSpeakerIconSmall:NO];
    [_deckView addSubview:spMax];
}

#pragma mark - CADisplayLink Visualizer & Mutex Purge

- (void)setupDisplayLink {
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onDisplayTick)];
    _displayLink.frameInterval = 3; // ~20 FPS on iPhone 4s
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    _displayLink.paused = YES;
    _lastPulseCount = [RRStreamRelay sharedRelay].rxPulseCount;
}

- (void)updateDisplayLinkState {
    if (!_displayLink) return;
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    BOOL visible = (self.view.window != nil);
    BOOL active = visible && _appActive && !_showingBack && !_flipping && !_landscapeSuspended && ([e isLivePlaying] || [e isLoading]);
    _displayLink.paused = !active;
    if (!active) {
        [self zeroMeterBars];
        _rxLedView.hidden = YES;
        _rxPulse = 0;
    }
}

- (void)purgeForImmersiveLandscape {
    if (_displayLink) _displayLink.paused = YES;
    _frontCabinetView.image = nil;
    _backPlateView.image = nil;
    _backCoverImageView.image = nil;
    _coverDotView.image = nil;
    _scaleTileImage = nil;
    for (NSNumber *k in _visibleSlots) {
        [_visibleSlots[k] setScaleTileImage:nil];
    }
    for (RRDialSlotView *s in _slotPool) {
        [s setScaleTileImage:nil];
    }
    [RRTheme purgeM2TransientCaches];
    [[RRLogger sharedLogger] logLine:@"NowPlaying purged dial cabinet, cover & tile caches for landscape"];
}

- (void)restoreCabinetAssetsIfNeeded {
    if (!_frontCabinetView.image) {
        _frontCabinetView.image = [RRTheme dialWheelCabinetOfSize:CGSizeMake(kRRCabW, kRRCabH)];
    }
    if (!_backPlateView.image) {
        _backPlateView.image = [RRTheme vintageRadioBackplateOfSize:CGSizeMake(kRRCabW, kRRCabH)];
    }
    if (!_scaleTileImage) {
        _scaleTileImage = [RRTheme dialScaleTileOfSize:CGSizeMake(kRRSlotW, kRRDialWinH)];
        for (NSNumber *k in _visibleSlots) {
            [_visibleSlots[k] setScaleTileImage:_scaleTileImage];
        }
    }
    if (!_needleView.image) {
        _needleView.image = [RRTheme dialWheelNeedleImageOfHeight:36.0];
    }
}

- (void)onAppResignActive {
    _appActive = NO;
    if (_displayLink) _displayLink.paused = YES;
}

- (void)onAppBecomeActive {
    _appActive = YES;
    [self updateDisplayLinkState];
}

- (void)zeroMeterBars {
    for (NSUInteger i = 0; i < [_signalBars count]; i++) {
        UIView *bar = _signalBars[i];
        bar.frame = CGRectMake(bar.frame.origin.x, kRRMeterPadY + kRRMeterMaxH, kRRMeterBarW, 0.0);
        bar.backgroundColor = [UIColor colorWithRed:0.28 green:0.16 blue:0.05 alpha:0.80];
        _barLevels[i] = 0.0;
    }
    _meterEnergy = 0.0;
}

- (void)applyBarAtIndex:(NSUInteger)i height:(CGFloat)h color:(UIColor *)color {
    if (i >= [_signalBars count]) return;
    CGFloat clamped = MAX(0.0, MIN(kRRMeterMaxH, h));
    UIView *bar = _signalBars[i];
    bar.frame = CGRectMake(kRRMeterPadX + (CGFloat)i * (kRRMeterBarW + kRRMeterGap),
                           kRRMeterPadY + (kRRMeterMaxH - clamped),
                           kRRMeterBarW, clamped);
    bar.backgroundColor = color;
}

- (void)renderMusicMeter {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    CGFloat raw = [e currentAudioEnergy];
    if (raw > _meterEnergy) _meterEnergy += (raw - _meterEnergy) * 0.55f;
    else _meterEnergy += (raw - _meterEnergy) * 0.12f;

    static const float sens[5] = {0.68f, 0.84f, 1.00f, 1.18f, 1.38f};
    static const float phase[5] = {0.0f, 0.95f, 1.9f, 2.85f, 3.8f};
    UIColor *green = [UIColor colorWithRed:0.22 green:0.86 blue:0.38 alpha:0.98];
    UIColor *lime = [UIColor colorWithRed:0.72 green:0.92 blue:0.28 alpha:0.98];
    UIColor *amber = [UIColor colorWithRed:1.00 green:0.58 blue:0.16 alpha:0.99];

    for (NSUInteger i = 0; i < 5; i++) {
        float wobble = 0.72f + 0.28f * sinf(_displayTick * 0.31f + phase[i] + raw * 5.0f);
        float target = _meterEnergy * sens[i] * wobble;
        if (target < 0.0f) target = 0.0f;
        if (target > 1.0f) target = 1.0f;
        if (target > _barLevels[i]) _barLevels[i] += (target - _barLevels[i]) * 0.62f;
        else _barLevels[i] += (target - _barLevels[i]) * 0.085f;
        if (_barLevels[i] < 0.015f) _barLevels[i] = 0.0f;
        CGFloat h = _barLevels[i] * kRRMeterMaxH;
        if (h < 0.35) h = 0.0;
        UIColor *col = green;
        if (_barLevels[i] > 0.72f) col = amber;
        else if (_barLevels[i] > 0.38f) col = lime;
        [self applyBarAtIndex:i height:h color:col];
    }
}

- (void)renderLoadingSweep {
    double cycle = 1.6;
    double phase = fmod((double)_displayTick / 20.0, cycle) / cycle;
    double pos = ((phase < 0.5) ? (phase * 2.0) : ((1.0 - phase) * 2.0)) * 4.0;
    UIColor *amber = [UIColor colorWithRed:1.0 green:0.72 blue:0.22 alpha:0.98];
    for (NSUInteger i = 0; i < 5; i++) {
        float d = (float)i - (float)pos;
        float g = expf(-(d * d) / 0.85f);
        CGFloat h = 1.2 + 4.8 * (CGFloat)g;
        [self applyBarAtIndex:i height:h color:amber];
    }
}

- (void)updateRxLed {
    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    NSInteger cur = relay.rxPulseCount;
    if (cur > _lastPulseCount) {
        _rxPulse = 1.0;
        _lastPulseCount = cur;
    } else {
        _rxPulse *= 0.84;
    }
    if (_rxPulse < 0.03) {
        _rxLedView.hidden = YES;
    } else {
        _rxLedView.hidden = NO;
        _rxLedView.alpha = MIN(1.0, 0.35 + 0.65 * _rxPulse);
    }
}

- (void)onDisplayTick {
    _displayTick++;
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if ([e isLoading]) {
        [self renderLoadingSweep];
        _dialWarmOverlay.alpha = 0.42 + 0.20 * (0.5 + 0.5 * sinf(_displayTick * 0.16f));
        _ledView.alpha = 0.45 + 0.55 * (0.5 + 0.5 * sinf(_displayTick * 0.52f));
    } else if ([e isLivePlaying]) {
        [self renderMusicMeter];
        _dialWarmOverlay.alpha = MIN(1.0, _dialWarmOverlay.alpha + 0.05);
        _ledView.alpha = 1.0;
    } else {
        [self zeroMeterBars];
    }
    [self updateRxLed];
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if ([e isLivePlaying] && now - _lastTelemetryAt >= 0.45) {
        _lastTelemetryAt = now;
        [self updateTelemetry];
    }
}

#pragma mark - Lifecycle

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _appActive = ([UIApplication sharedApplication].applicationState == UIApplicationStateActive);
    [self restoreCabinetAssetsIfNeeded];
    [self refreshCoverBackContent];
    [self syncNeedleToStation];
    _lastPulseCount = [RRStreamRelay sharedRelay].rxPulseCount;
    [self ensureTrackMarqueeAnimating];
    [self updateDisplayLinkState];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_landscapeSuspended) [self updateDisplayLinkState];
    [self ensureTrackMarqueeAnimating];
    UIApplication *app = [UIApplication sharedApplication];
    if (![RRLandscapeRadioViewController isLandscapeActive] && app.statusBarOrientation != UIInterfaceOrientationPortrait) {
        [app setStatusBarOrientation:UIInterfaceOrientationPortrait animated:NO];
        [UIViewController attemptRotationToDeviceOrientation];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (_displayLink) _displayLink.paused = YES;
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (!_landscapeSuspended && _displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)dealloc {
    [[RRLogger sharedLogger] logLine:@"RRNowPlaying dealloc"];
    if (_tickSoundLoaded) {
        AudioServicesDisposeSystemSoundID(_tickSoundID);
        _tickSoundLoaded = NO;
    }
    [_displayLink invalidate];
    _displayLink = nil;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Track Marquee & Refresh

- (void)startMarqueeAnimationWithWidth:(CGFloat)labelW {
    [_marqueeLabel.layer removeAllAnimations];
    // Animate presentation layer ONLY via transform.translation.x so the model
    // frame stays inside _marqueeClip (both live UI and renderInContext: stay visible!).
    _marqueeLabel.frame = CGRectMake(0.0, 0.0, labelW, 32.0);
    CGFloat travel = labelW - 284.0 + 36.0;
    if (travel < 24.0) travel = 24.0;
    CABasicAnimation *scroll = [CABasicAnimation animationWithKeyPath:@"transform.translation.x"];
    scroll.fromValue = @(0.0);
    scroll.toValue = @(-travel);
    scroll.duration = MAX(5.0, (labelW + 284.0) / 34.0);
    scroll.beginTime = CACurrentMediaTime() + 0.55;
    scroll.autoreverses = YES;
    scroll.repeatCount = HUGE_VALF;
    scroll.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    scroll.removedOnCompletion = NO;
    [_marqueeLabel.layer addAnimation:scroll forKey:@"RRNowPlayingMarqueeScroll"];
}

- (void)ensureTrackMarqueeAnimating {
    if (_marqueeActive && !_marqueeClip.hidden && [_marqueeLabel.text length] > 0) {
        if (![_marqueeLabel.layer animationForKey:@"RRNowPlayingMarqueeScroll"]) {
            CGFloat w = [_marqueeLabel.text sizeWithFont:_marqueeLabel.font].width;
            [self startMarqueeAnimationWithWidth:w + 24.0];
        }
    }
}

- (void)applyTrackText:(NSString *)text {
    NSString *safe = (text ?: @"");
    if ([safe isEqualToString:_lastTrackKey]) {
        [self ensureTrackMarqueeAnimating];
        return;
    }
    _lastTrackKey = [safe copy];
    CGFloat w = [safe sizeWithFont:_trackLabel.font].width;
    if ([safe length] > 18 && w > 268.0) {
        _marqueeActive = YES;
        _trackLabel.hidden = YES;
        _marqueeClip.hidden = NO;
        _marqueeClip.alpha = 1.0;
        _marqueeLabel.hidden = NO;
        _marqueeLabel.alpha = 1.0;
        _marqueeLabel.text = safe;
        [self startMarqueeAnimationWithWidth:w + 24.0];
    } else {
        _marqueeActive = NO;
        [_marqueeLabel.layer removeAllAnimations];
        _marqueeClip.hidden = YES;
        _trackLabel.hidden = NO;
        _trackLabel.alpha = 1.0;
        _trackLabel.text = safe;
    }
}

- (void)animateWarmupForState:(RRAudioState)state {
    if (state == _lastWarmState) return;
    BOOL wasPlaying = (_lastWarmState == RRAudioStatePlaying);
    _lastWarmState = state;
    BOOL playing = (state == RRAudioStatePlaying);
    if (playing && !wasPlaying) {
        _dialWarmOverlay.alpha = 0.30;
        _ledView.alpha = 1.0;
    } else if (!playing) {
        _dialWarmOverlay.alpha = 0.22;
        _ledView.alpha = 0.78;
    }
}

- (void)applyFavTitleAttributes:(UIBarButtonItem *)item favorited:(BOOL)fav {
    if (!item) return;
    [item setTitleTextAttributes:@{
        UITextAttributeFont: [UIFont boldSystemFontOfSize:12.5],
        UITextAttributeTextColor: fav ? [RRTheme amberGlowColor] : [UIColor colorWithWhite:0.94 alpha:1.0],
        UITextAttributeTextShadowColor: [UIColor colorWithWhite:0.0 alpha:0.55],
        UITextAttributeTextShadowOffset: [NSValue valueWithCGSize:CGSizeMake(0, -1)]
    } forState:UIControlStateNormal];
}

- (void)refreshUI {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;

    _navTitleLabel.text = st ? st.name : @"RetroRadio";
    _navSubLabel.text = st ? [st subtitleSummary] : @"准备就绪";

    _showsPlayingLED = [e isLivePlaying];
    _showsPauseIcon = [e isTransportPlaying];
    BOOL loading = [e isLoading];
    BOOL playing = _showsPlayingLED;

    if (loading) {
        RRLandscapeRateStateReset(&_rateState);
        _rateStationKey = nil;
        NSString *stage = ([e.loadingStageText length] > 0) ? e.loadingStageText : @"正在建立连接…";
        [self layoutStatusRowWithText:stage color:[RRTheme amberGlowColor] ledState:1];
        if (e.state == RRAudioStateReconnecting) {
            [self setBufferFillFraction:0.08 color:[UIColor colorWithRed:0.90 green:0.25 blue:0.20 alpha:0.95]];
        } else {
            [self setBufferFillFraction:0.25 color:[UIColor colorWithRed:0.99 green:0.72 blue:0.20 alpha:0.95]];
        }
        [_playBtn setImage:nil forState:UIControlStateNormal];
        _playSpinner.hidden = NO;
        [_playSpinner startAnimating];
    } else if (playing) {
        [_playSpinner stopAnimating];
        _playSpinner.hidden = YES;
        [_playBtn setImage:[RRTheme transportPlayImagePlaying:YES size:58.0] forState:UIControlStateNormal];
        [self updateTelemetry];
    } else if (e.state == RRAudioStatePaused) {
        [_playSpinner stopAnimating];
        _playSpinner.hidden = YES;
        [_playBtn setImage:[RRTheme transportPlayImagePlaying:NO size:58.0] forState:UIControlStateNormal];
        [self layoutStatusRowWithText:@"Paused" color:[UIColor colorWithWhite:0.75 alpha:1.0] ledState:3];
        [self setBufferFillFraction:0.15 color:[UIColor colorWithWhite:0.55 alpha:0.85]];
    } else if (e.state == RRAudioStateFailed) {
        [_playSpinner stopAnimating];
        _playSpinner.hidden = YES;
        [_playBtn setImage:[RRTheme transportPlayImagePlaying:NO size:58.0] forState:UIControlStateNormal];
        [self layoutStatusRowWithText:(e.lastErrorMessage ?: @"连接失败") color:[UIColor colorWithRed:1.0 green:0.48 blue:0.42 alpha:1.0] ledState:2];
        [self setBufferFillFraction:0.08 color:[UIColor colorWithRed:0.90 green:0.25 blue:0.20 alpha:0.95]];
    } else {
        [_playSpinner stopAnimating];
        _playSpinner.hidden = YES;
        [_playBtn setImage:[RRTheme transportPlayImagePlaying:NO size:58.0] forState:UIControlStateNormal];
        [self layoutStatusRowWithText:[e stateDisplayText] color:[UIColor colorWithWhite:0.75 alpha:1.0] ledState:3];
        [self setBufferFillFraction:0.0 color:[UIColor colorWithWhite:0.45 alpha:0.85]];
    }

    NSString *trackTxt = nil;
    if ([e.currentStreamTitle length] > 0) trackTxt = e.currentStreamTitle;
    else if (st) trackTxt = ([st.tags length] > 0) ? [NSString stringWithFormat:@"%@ · %@", st.name, st.tags] : st.name;
    else trackTxt = @"请选择一个电台开始收听 · 左右拨动滚轮选台";
    [self applyTrackText:trackTxt];
    [self animateWarmupForState:e.state];
    [self syncNeedleToStation];

    BOOL fav = (st && [[RRStationStore sharedStore] isFavorite:st]);
    UIBarButtonItem *favItem = self.navigationItem.rightBarButtonItem;
    if (favItem) {
        favItem.title = fav ? @"已收藏" : @"收藏";
        [self applyFavTitleAttributes:favItem favorited:fav];
    }

    NSInteger rem = e.sleepTimerRemainingSeconds;
    BOOL timerOn = (rem > 0);
    _timerIcon.image = [RRTheme capsuleClockIconHighlighted:timerOn];
    _timerLabel.text = timerOn
        ? [NSString stringWithFormat:@"定时 %ld:%02ld", (long)(rem / 60), (long)(rem % 60)]
        : @"定时停播";
    _timerLabel.textColor = timerOn ? [RRTheme amberGlowColor] : [UIColor colorWithWhite:0.88 alpha:1.0];

    [self refreshCoverBackContent];
    [self updateDisplayLinkState];
}

#pragma mark - Actions

- (void)onClose { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)onToggleFav {
    RRStation *st = [RRAudioEngine sharedEngine].currentStation;
    if (!st) return;
    [[RRStationStore sharedStore] toggleFavorite:st];
}

- (void)onSleepTap {
    _activeActionSheetKind = 0;
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"定时停播"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:@"关闭定时"
                                              otherButtonTitles:@"15 分钟", @"30 分钟", @"45 分钟", @"60 分钟", nil];
    [sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    (void)actionSheet;
    if (_activeActionSheetKind == 1) {
        RRStationStore *store = [RRStationStore sharedStore];
        NSArray *list = nil;
        NSString *title = nil;
        if (buttonIndex == 0) { list = store.seedStations; title = @"精选电台"; }
        else if (buttonIndex == 1) { list = store.nationalStations; title = @"国家总台"; }
        else if (buttonIndex == 2) { list = [store chineseStationsForCategory:@"音乐"]; title = @"华语音乐"; }
        else if (buttonIndex == 3) { list = [store worldFeaturedStations]; title = @"全球精选"; }
        else if (buttonIndex == 4) { list = store.favorites; title = @"我的收藏"; }
        if (list && [list count] > 0) {
            [[RRAudioEngine sharedEngine] playStation:list[0] inPlaylist:list title:title];
        }
        return;
    }
    if (buttonIndex == 0) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:0];
    else if (buttonIndex == 1) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:15];
    else if (buttonIndex == 2) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:30];
    else if (buttonIndex == 3) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:45];
    else if (buttonIndex == 4) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:60];
}

- (void)onInfoTap {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    RRStreamRelay *r = [RRStreamRelay sharedRelay];
    NSString *artSrc = [self artworkSourceLabel];
    NSString *msg = [NSString stringWithFormat:
        @"电台: %@\n协议: %@\n码率: %@\nICY 间隔: %ld\n起播延迟: %.0f ms\n已转发: %.1f KB\n封面: %@\n地址: %@",
        st.name ?: @"-",
        st.hls ? @"HLS (.m3u8)" : ([st.streamURL hasPrefix:@"https://"] ? @"HTTPS TLS 1.2+" : @"HTTP/ICY"),
        [st qualitySummary],
        (long)r.lastMetaint,
        e.lastStartLatencyMs,
        (double)r.totalBytesForwarded / 1024.0,
        artSrc,
        st.streamURL ?: @"-"];
    UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"流信息" message:msg delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
    [av show];
}

- (void)onPrev { [[RRAudioEngine sharedEngine] playPrevious]; }
- (void)onNext { [[RRAudioEngine sharedEngine] playNext]; }
- (void)onTogglePlay { [[RRAudioEngine sharedEngine] togglePlayPause]; }

@end
