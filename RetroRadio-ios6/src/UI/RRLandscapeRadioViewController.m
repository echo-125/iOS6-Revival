#import "RRLandscapeRadioViewController.h"
#import "RRWaveMapViewController.h"
#import "RRLandscapeSkinRenderer.h"
#import "RRLandscapeWidgets.h"
#import "RRNowPlayingViewController.h"
#import "RRAudioEngine.h"
#import "RRStreamRelay.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRPreferences.h"
#import "RRTheme.h"
#import "RRLogger.h"
#import "RRImageCache.h"
#import <AudioToolbox/AudioToolbox.h>
#import <QuartzCore/QuartzCore.h>

static BOOL sRRLandscapeActive = NO;

static NSString *RRLandscapeRateText(double kbps) {
    if (kbps < 0.0) return @"--.- KB/s";
    if (kbps < 0.1) kbps = 0.1;
    return [NSString stringWithFormat:@"%.1f KB/s", kbps];
}

@interface RRLandscapeRadioViewController () <UIActionSheetDelegate, UIGestureRecognizerDelegate> {
    UIView *_topBarView;
    UIImageView *_topLedView;
    UILabel *_topStationLabel;
    UILabel *_topMetaLabel;
    UIView *_skinGroupView;
    NSArray *_skinButtons;
    UIButton *_exitButton;
    UIImage *_segSelectedBlue;
    UIImage *_segSelectedAmber;

    UIImageView *_skinImageView;
    UIView *_chassisView;
    UIView *_coverPreviewView;
    UIImageView *_previewImageView;
    UILabel *_previewTitleLabel;
    UILabel *_previewHintLabel;

    CADisplayLink *_displayLink;
    NSInteger _displayTick;
    BOOL _visible;
    BOOL _appActive;
    BOOL _exiting;
    BOOL _teardownDone;
    BOOL _trimmedImageMemoryForLandscape;
    NSInteger _skinStyle;
    __weak RRNowPlayingViewController *_nowPlaying;

    // active (current skin) references
    UIButton *_activePlayButton;
    UIActivityIndicatorView *_activePlaySpinner;
    UIImageView *_activePlayGlyphView;
    BOOL _activePlayUsesButtonImage;
    RRLandscapeBarMeterView *_activeMeterView;
    RRLandscapeBufferView *_activeBufferView;
    RRLandscapeMarqueeView *_activeTrackMarquee;
    UIImageView *_activeRxLedView;
    MPVolumeView *_volumeView;

    // skin 0 Marantz
    UIImageView *_vuBgView;
    UIImageView *_vuScaleView;
    UIImageView *_vuNeedleView;
    UIImageView *_marantzTunerNeedle;
    RRLandscapeScanDotsView *_marantzScanDots;
    UILabel *_marantzStereoLabel;
    UIImageView *_marantzRxLed;
    RRLandscapeMarqueeView *_marantzTrack;
    UILabel *_marantzRateLabel;
    RRLandscapeBufferView *_marantzBuffer;
    UIButton *_marantzFavButton;
    UIButton *_marantzTimerButton;
    UIButton *_marantzCoverButton;
    UIButton *_marantzInfoButton;
    UIButton *_marantzPrevButton;
    UIButton *_marantzPlayButton;
    UIButton *_marantzNextButton;
    UILabel *_marantzFavLabel;
    UILabel *_marantzTimerLabel;
    UILabel *_marantzCoverLabel;
    UILabel *_marantzInfoLabel;
    UIImageView *_marantzFavLed;
    UIImageView *_marantzTimerLed;
    UIView *_marantzCoverOverlay;
    UIImageView *_marantzCoverImage;
    UILabel *_marantzCoverTitle;
    UILabel *_marantzCoverSubtitle;
    UIView *_marantzTunerTouch;
    UIView *_marantzGyroTouch;
    BOOL _marantzCoverShown;

    // skin 1 WalnutTube
    UIImageView *_walnutContentImageView;
    UIImageView *_walnutTubeGlowView;
    UIImageView *_walnutCoverGlassView;
    UIButton *_walnutWindowButton;
    RRLandscapeBarMeterView *_walnutMeter;
    UIImageView *_walnutRxLed;
    UILabel *_walnutRateLabel;
    RRLandscapeBufferView *_walnutBuffer;
    RRLandscapeMarqueeView *_walnutTrack;
    UIImageView *_walnutDialGlow;
    UIImageView *_walnutDialPointer;
    UIView *_walnutDialTouch;
    UIButton *_walnutPlayButton;
    UIButton *_walnutPrevButton;
    UIButton *_walnutNextButton;
    UIActivityIndicatorView *_walnutPlaySpinner;
    UIButton *_walnutFavButton;
    UIButton *_walnutTimerButton;
    UIButton *_walnutInfoButton;
    UILabel *_walnutFavLabel;
    UILabel *_walnutTimerLabel;
    UILabel *_walnutInfoLabel;
    UIImageView *_walnutFavLed;
    UIImageView *_walnutTimerLed;
    BOOL _walnutShowTube;
    BOOL _walnutUserToggled;
    UIImage *_walnutCoverBaked;
    NSString *_lastArtworkKey;

    // skin 2 Braun
    UIButton *_braunCoverButton;
    UIImageView *_braunCoverImageView;
    UIImageView *_braunRxLed;
    RRLandscapeMarqueeView *_braunTrack;
    UILabel *_braunTelemetryLabel;
    UIImageView *_braunTunerPointer;
    UIView *_braunTunerTouch;
    RRLandscapeBarMeterView *_braunMeter;
    RRLandscapeBufferView *_braunBuffer;
    UIButton *_braunDiscButton;
    UIImageView *_braunDiscGlyph;
    UIActivityIndicatorView *_braunSpinner;
    UIButton *_braunPrevButton;
    UIButton *_braunNextButton;
    UIButton *_braunFavButton;
    UIButton *_braunTimerButton;
    UIButton *_braunInfoButton;
    UIButton *_braunCoverKeyButton;

    // skin 3 Shortwave
    UIButton *_swCoverButton;
    UIImageView *_swCoverImageView;
    UIImageView *_swRxLed;
    UIImageView *_swOnAirLed;
    UILabel *_swRateLabel;
    UILabel *_swLatencyLabel;
    RRLandscapeSevenSegView *_swSevenSeg;
    RRLandscapeBarMeterView *_swMeter;
    RRLandscapeMarqueeView *_swTrack;
    RRLandscapeBufferView *_swBuffer;
    RRLandscapeLCDStatusView *_swStatusView;
    UIView *_swLcdDimView;
    UIButton *_swFavButton;
    UIButton *_swTimerButton;
    UIButton *_swInfoButton;
    UILabel *_swFavLabel;
    UILabel *_swTimerLabel;
    UILabel *_swInfoLabel;
    UIImageView *_swFavLed;
    UIImageView *_swTimerLed;
    UIButton *_swPrevButton;
    UIButton *_swPlayButton;
    UIButton *_swNextButton;
    UIImageView *_swPlayGlyph;
    UIActivityIndicatorView *_swSpinner;
    UIView *_swJogTouch;
    NSArray *_mKeyStations;
    NSMutableArray *_mKeyButtons;
    NSMutableArray *_mKeyLeds;
    NSMutableArray *_mKeyNameLabels;

    // transient dynamic state
    CGFloat _rxPulse;
    NSInteger _lastRxPulseCount;
    CGFloat _vuEnergy;
    CGFloat _vuAngleDeg;
    UIImage *_vuGlowPlayingImage;
    UIImage *_vuGlowPausedImage;
    NSString *_sevenSegmentDisplayText;
    NSTimeInterval _lastTelemetryAt;
    CGFloat _dialAccum;
    CGFloat _lastAngle;
    NSInteger _lastStep;
    NSInteger _dragStartIndex;
    CGFloat _gyroAccum;
    NSInteger _gyroLastStep;

    // Shortwave HLS 4s byte-window smoother + bitrate fallback.
    RRLandscapeRateState _swRateState;
    NSString *_swRateStationKey;
}

- (void)buildTopBar;
- (void)buildSkinCanvas;
- (void)buildCoverPreview;
- (void)applySkinStyle:(NSInteger)style persist:(BOOL)persist;
- (void)destroySkinViews;
- (void)buildSkinViewsForStyle:(NSInteger)style;
- (void)buildMarantzViews;
- (void)buildWalnutViews;
- (void)buildBraunViews;
- (void)buildShortwaveViews;
- (void)refreshUI;
- (void)refreshActivePlayState;
- (void)refreshActiveControls;
- (void)refreshActiveTrack;
- (void)refreshActiveArtwork;
- (void)refreshTelemetry;
- (void)refreshShortwaveMKeyBindings;
- (void)updateShortwaveMKeyStates;
- (void)updateSevenSegmentDisplay;
- (void)syncTunerPointers;
- (void)applyWalnutWindowContent;
- (void)updateMarantzCoverOverlayContent;
- (void)updateSkinButtonSelection;
- (void)startDisplayLink;
- (void)stopDisplayLink;
- (void)finalizeTeardown;
- (void)restorePortraitAfterDismissal;
- (CGFloat)bufferFraction;
- (CGFloat)stationProgress;
- (NSInteger)currentSeedIndex;
- (void)stepStationBy:(NSInteger)delta;
- (void)onDisplayTick;
- (UILabel *)makeLabelWithFrame:(CGRect)frame text:(NSString *)text font:(UIFont *)font color:(UIColor *)color alignment:(NSTextAlignment)alignment;
- (UIButton *)makeButtonWithFrame:(CGRect)frame tag:(NSInteger)tag action:(SEL)action;
- (UIActivityIndicatorView *)spinnerInButton:(UIButton *)button style:(UIActivityIndicatorViewStyle)style;
- (UIImage *)bakedCurrentArtworkSize:(CGFloat)size radius:(CGFloat)radius;
- (NSString *)engineArtworkSourceLabel;
- (void)layoutTopBarLabels;

@end

@interface RRVolumeView : MPVolumeView
@property (nonatomic, assign) NSInteger rrSkinStyle;
@end

@interface RRVolumeView () {
    BOOL _rrApplyingArtwork;
    NSInteger _rrStyledStyle;
}
@end

@implementation RRVolumeView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _rrStyledStyle = -2;
        _rrApplyingArtwork = NO;
    }
    return self;
}

- (NSInteger)rr_applyArtworkToSlidersInView:(UIView *)view
                               minimumImage:(UIImage *)minimumImage
                               maximumImage:(UIImage *)maximumImage
                                  thumbImage:(UIImage *)thumbImage {
    NSInteger count = 0;
    if ([view isKindOfClass:[UISlider class]]) {
        UISlider *slider = (UISlider *)view;
        NSUInteger states[4] = {UIControlStateNormal, UIControlStateHighlighted,
                                UIControlStateDisabled, UIControlStateSelected};
        for (NSUInteger i = 0; i < 4; i++) {
            [slider setMinimumTrackImage:minimumImage forState:states[i]];
            [slider setMaximumTrackImage:maximumImage forState:states[i]];
            [slider setThumbImage:thumbImage forState:states[i]];
        }
        count++;
    }
    NSArray *children = [view.subviews copy];
    for (UIView *child in children) {
        count += [self rr_applyArtworkToSlidersInView:child
                                          minimumImage:minimumImage
                                          maximumImage:maximumImage
                                             thumbImage:thumbImage];
    }
    return count;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (_rrApplyingArtwork || _rrStyledStyle == self.rrSkinStyle || self.rrSkinStyle < 0) return;
    _rrApplyingArtwork = YES;
    @autoreleasepool {
        UIImage *minTrack = [RRLandscapeSkinRenderer volumeMinimumTrackForSkin:self.rrSkinStyle];
        UIImage *maxTrack = [RRLandscapeSkinRenderer volumeMaximumTrackForSkin:self.rrSkinStyle];
        UIImage *thumb = [RRLandscapeSkinRenderer volumeThumbForSkin:self.rrSkinStyle];
        UIEdgeInsets caps = UIEdgeInsetsMake(0.0, 5.0, 0.0, 5.0);
        NSInteger applied = [self rr_applyArtworkToSlidersInView:self
                                                    minimumImage:[minTrack resizableImageWithCapInsets:caps]
                                                    maximumImage:[maxTrack resizableImageWithCapInsets:caps]
                                                       thumbImage:thumb];
        if (applied > 0) _rrStyledStyle = self.rrSkinStyle;
    }
    _rrApplyingArtwork = NO;
}

@end

@implementation RRLandscapeRadioViewController

+ (BOOL)isLandscapeActive { return sRRLandscapeActive; }
+ (void)setLandscapeActive:(BOOL)active { sRRLandscapeActive = active; }

- (instancetype)init {
    self = [super init];
    if (self) {
        NSInteger saved = [RRPreferences sharedPreferences].landscapeSkinStyle;
        _skinStyle = MAX(0, MIN(3, saved));
        _appActive = ([UIApplication sharedApplication].applicationState == UIApplicationStateActive);
        _walnutShowTube = NO;
        _walnutUserToggled = NO;
        self.wantsFullScreenLayout = YES;
    }
    return self;
}

- (void)loadView {
    UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRLandscapeWidth, kRRLandscapeHeight)];
    v.backgroundColor = [UIColor colorWithRed:9.0/255.0 green:10.0/255.0 blue:12.0/255.0 alpha:1.0];
    v.autoresizingMask = UIViewAutoresizingNone;
    v.clipsToBounds = YES;
    self.view = v;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:9.0/255.0 green:10.0/255.0 blue:12.0/255.0 alpha:1.0];
    self.view.clipsToBounds = YES;

    _segSelectedBlue = [RRLandscapeSkinRenderer segmentCapsuleSelectedAccentBlue:YES];
    _segSelectedAmber = [RRLandscapeSkinRenderer segmentCapsuleSelectedAccentBlue:NO];

    [self buildSkinCanvas];
    [self buildCoverPreview];
    [self buildTopBar];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineMetadataDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineStationDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineArtworkDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineSleepTimerDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(refreshUI) name:RRStationStoreDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(onAppResignActive) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onAppBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self applySkinStyle:_skinStyle persist:NO];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    _appActive = ([UIApplication sharedApplication].applicationState == UIApplicationStateActive);
    [[UIApplication sharedApplication] setStatusBarHidden:YES withAnimation:UIStatusBarAnimationFade];
    [self refreshUI];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_trimmedImageMemoryForLandscape) {
        _trimmedImageMemoryForLandscape = YES;
        // Post mutex notification so WaveMap, BlindBox, NowPlaying & ImageCache release offscreen bitmaps
        [[NSNotificationCenter defaultCenter] postNotificationName:RRDidEnterImmersiveLandscapeNotification object:self];
        [[RRImageCache sharedCache] clearMemoryCache];
    }
    if ([self.presentingViewController isKindOfClass:[RRNowPlayingViewController class]]) {
        _nowPlaying = (RRNowPlayingViewController *)self.presentingViewController;
    }
    [self startDisplayLink];
    [self refreshUI];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [self stopDisplayLink];
    [[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationFade];
    [RRLandscapeRadioViewController setLandscapeActive:NO];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self finalizeTeardown];
}

- (BOOL)shouldAutorotate {
    return YES;
}

- (NSUInteger)supportedInterfaceOrientations {
    // Must intersect AppDelegate's Landscape-only window mask while presented;
    // without this override UIKit's default controller mask has no landscape
    // common orientation and throws UIApplicationInvalidInterfaceOrientation
    // as soon as a device-orientation notification is delivered.
    return UIInterfaceOrientationMaskLandscape;
}

- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    return UIInterfaceOrientationLandscapeRight;
}

- (void)startDisplayLink {
    if (_displayLink) {
        _displayLink.paused = !(_visible && _appActive);
        return;
    }
    _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onDisplayTick)];
    _displayLink.frameInterval = 3; // ~20 FPS on iPhone 4s (iOS 6 API; never preferredFramesPerSecond)
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    _displayLink.paused = !(_visible && _appActive);
    _lastRxPulseCount = [RRStreamRelay sharedRelay].rxPulseCount;
}

- (void)stopDisplayLink {
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)finalizeTeardown {
    if (_teardownDone) return;
    _teardownDone = YES;
    [self stopDisplayLink];
    if (_activePlaySpinner) [_activePlaySpinner stopAnimating];
    _skinImageView.image = nil;
    [RRLandscapeSkinRenderer releaseCachedImage];
    [RRLandscapeRadioViewController setLandscapeActive:NO];
    [[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationFade];
    if (_nowPlaying) {
        [_nowPlaying resumeDisplayLinkAfterLandscape];
    }
    __weak RRLandscapeRadioViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        RRLandscapeRadioViewController *ss = weakSelf;
        if (ss && ![RRLandscapeRadioViewController isLandscapeActive]) {
            [ss restorePortraitAfterDismissal];
        }
    });
}

- (void)restorePortraitAfterDismissal {
    UIApplication *app = [UIApplication sharedApplication];
    [app setStatusBarHidden:NO withAnimation:UIStatusBarAnimationFade];
    if (app.statusBarOrientation != UIInterfaceOrientationPortrait) {
        [app setStatusBarOrientation:UIInterfaceOrientationPortrait animated:NO];
    }
    [UIViewController attemptRotationToDeviceOrientation];
    // Second nudge after UIKit finishes committing the modal dismissal.
    dispatch_async(dispatch_get_main_queue(), ^{
        UIApplication *app2 = [UIApplication sharedApplication];
        if (app2.statusBarOrientation != UIInterfaceOrientationPortrait) {
            [app2 setStatusBarOrientation:UIInterfaceOrientationPortrait animated:NO];
        }
        [UIViewController attemptRotationToDeviceOrientation];
    });
}

- (void)exitLandscape {
    if (_exiting) return;
    _exiting = YES;
    [self stopDisplayLink];
    [[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationFade];
    [RRLandscapeRadioViewController setLandscapeActive:NO];
    UIViewController *presenter = self.presentingViewController;
    if (presenter) {
        __weak RRLandscapeRadioViewController *weakSelf = self;
        [presenter dismissViewControllerAnimated:YES completion:^{
            [weakSelf finalizeTeardown];
            [weakSelf restorePortraitAfterDismissal];
        }];
    } else {
        [self finalizeTeardown];
    }
}

- (void)onAppResignActive {
    _appActive = NO;
    if (_displayLink) _displayLink.paused = YES;
}

- (void)onAppBecomeActive {
    _appActive = YES;
    if (_displayLink) _displayLink.paused = !_visible;
    [self refreshUI];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    // Hard memory rule: immediately drop the single cached @2x skin bitmap.
    _skinImageView.image = nil;
    [RRLandscapeSkinRenderer releaseCachedImage];
    [[RRLogger sharedLogger] logFormat:@"LANDSCAPE memory warning -> skin bitmap released rss=%.2fMB", RRMegabytesRSS()];
}

- (void)dealloc {
    [[RRLogger sharedLogger] logLine:@"RRLandscape dealloc"];
    [self stopDisplayLink];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [RRLandscapeSkinRenderer releaseCachedImage];
}

#pragma mark - Canvas & top bar

- (UILabel *)makeLabelWithFrame:(CGRect)frame text:(NSString *)text font:(UIFont *)font color:(UIColor *)color alignment:(NSTextAlignment)alignment {
    UILabel *l = [[UILabel alloc] initWithFrame:frame];
    l.backgroundColor = [UIColor clearColor];
    l.opaque = NO;
    l.text = text;
    l.font = font;
    l.textColor = color;
    l.textAlignment = alignment;
    l.lineBreakMode = NSLineBreakByTruncatingTail;
    l.userInteractionEnabled = NO;
    return l;
}

- (UIButton *)makeButtonWithFrame:(CGRect)frame tag:(NSInteger)tag action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    b.tag = tag;
    b.backgroundColor = [UIColor clearColor];
    b.adjustsImageWhenHighlighted = NO;
    b.showsTouchWhenHighlighted = NO;
    if (action) [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

- (UIActivityIndicatorView *)spinnerInButton:(UIButton *)button style:(UIActivityIndicatorViewStyle)style {
    UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:style];
    sp.hidesWhenStopped = YES;
    sp.hidden = YES;
    sp.userInteractionEnabled = NO;
    CGFloat side = (style == UIActivityIndicatorViewStyleWhiteLarge) ? 37.0 : 20.0;
    CGSize bs = button.bounds.size;
    sp.frame = CGRectMake(floorf((bs.width - side) * 0.5f), floorf((bs.height - side) * 0.5f), side, side);
    [button addSubview:sp];
    return sp;
}

- (void)buildTopBar {
    _topBarView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kRRLandscapeWidth, 26.0)];
    _topBarView.tag = 810;
    _topBarView.backgroundColor = [UIColor clearColor];
    _topBarView.userInteractionEnabled = YES;
    [self.view addSubview:_topBarView];

    _topLedView = [[UIImageView alloc] initWithFrame:CGRectMake(10.0, 10.0, 6.0, 6.0)];
    _topLedView.tag = 820;
    _topLedView.image = [RRTheme ledImageForState:3];
    _topLedView.contentMode = UIViewContentModeScaleAspectFit;
    _topLedView.userInteractionEnabled = NO;
    [_topBarView addSubview:_topLedView];

    _topStationLabel = [self makeLabelWithFrame:CGRectMake(20.0, 4.0, 128.0, 18.0)
                                           text:@"RetroRadio"
                                           font:[UIFont boldSystemFontOfSize:11.0]
                                          color:[UIColor colorWithRed:0.941 green:0.949 blue:0.961 alpha:1.0]
                                      alignment:NSTextAlignmentLeft];
    _topStationLabel.tag = 821;
    _topStationLabel.clipsToBounds = YES;
    [_topBarView addSubview:_topStationLabel];

    _topMetaLabel = [self makeLabelWithFrame:CGRectMake(154.0, 4.0, 60.0, 18.0)
                                        text:@""
                                        font:[UIFont systemFontOfSize:10.0]
                                       color:[UIColor colorWithRed:0.541 green:0.573 blue:0.620 alpha:1.0]
                                   alignment:NSTextAlignmentLeft];
    _topMetaLabel.tag = 822;
    _topMetaLabel.clipsToBounds = YES;
    [_topBarView addSubview:_topMetaLabel];

    _skinGroupView = [[UIView alloc] initWithFrame:CGRectMake(242.0, 3.0, 164.0, 20.0)];
    _skinGroupView.backgroundColor = [UIColor clearColor];
    _skinGroupView.tag = 823;
    NSMutableArray *arr = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        UIButton *b = [self makeButtonWithFrame:CGRectMake((CGFloat)i * 41.0, 0.0, 41.0, 20.0)
                                            tag:811 + i
                                         action:@selector(onSkinButtonTap:)];
        [b setTitle:[RRLandscapeSkinRenderer displayNameForSkin:i] forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:10.0];
        [b setTitleColor:[UIColor colorWithRed:0.541 green:0.573 blue:0.620 alpha:1.0] forState:UIControlStateNormal];
        [_skinGroupView addSubview:b];
        [arr addObject:b];
    }
    _skinButtons = [arr copy];
    [_topBarView addSubview:_skinGroupView];

    _exitButton = [self makeButtonWithFrame:CGRectMake(414.0, 3.0, 58.0, 20.0)
                                        tag:815
                                     action:@selector(onExitButton)];
    [_exitButton setBackgroundImage:[RRLandscapeSkinRenderer exitButtonImageHighlighted:NO] forState:UIControlStateNormal];
    [_exitButton setBackgroundImage:[RRLandscapeSkinRenderer exitButtonImageHighlighted:YES] forState:UIControlStateHighlighted];
    UILabel *exitLabel = [self makeLabelWithFrame:CGRectMake(19.0, 2.0, 35.0, 16.0)
                                              text:@"竖屏"
                                              font:[UIFont systemFontOfSize:10.0]
                                             color:[UIColor whiteColor]
                                         alignment:NSTextAlignmentCenter];
    [_exitButton addSubview:exitLabel];
    [_topBarView addSubview:_exitButton];
    [self.view bringSubviewToFront:_topBarView];
}

- (void)buildSkinCanvas {
    _skinImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRLandscapeWidth, kRRLandscapeHeight)];
    _skinImageView.opaque = YES;
    _skinImageView.backgroundColor = [UIColor colorWithRed:9.0/255.0 green:10.0/255.0 blue:12.0/255.0 alpha:1.0];
    _skinImageView.userInteractionEnabled = NO;
    _skinImageView.tag = 849;
    [self.view addSubview:_skinImageView];

    _chassisView = [[UIView alloc] initWithFrame:kRRLandscapeChassisFrame];
    _chassisView.tag = 850;
    _chassisView.backgroundColor = [UIColor clearColor];
    _chassisView.userInteractionEnabled = YES;
    [self.view addSubview:_chassisView];
}

- (void)buildCoverPreview {
    _coverPreviewView = [[UIView alloc] initWithFrame:kRRLandscapeChassisFrame];
    _coverPreviewView.tag = 855;
    _coverPreviewView.backgroundColor = [UIColor colorWithRed:0.015 green:0.020 blue:0.028 alpha:0.975];
    _coverPreviewView.hidden = YES;
    _coverPreviewView.userInteractionEnabled = YES;
    [self.view addSubview:_coverPreviewView];

    _previewHintLabel = [self makeLabelWithFrame:CGRectMake(16.0, 8.0, 432.0, 16.0)
                                            text:@"轻点任意处关闭预览"
                                            font:[UIFont systemFontOfSize:10.0]
                                           color:[UIColor colorWithRed:0.902 green:0.663 blue:0.235 alpha:0.95]
                                       alignment:NSTextAlignmentCenter];
    [_coverPreviewView addSubview:_previewHintLabel];

    _previewImageView = [[UIImageView alloc] initWithFrame:CGRectMake(114.0, 24.0, 236.0, 236.0)];
    _previewImageView.contentMode = UIViewContentModeScaleAspectFill;
    _previewImageView.clipsToBounds = YES;
    _previewImageView.backgroundColor = [UIColor clearColor];
    [_coverPreviewView addSubview:_previewImageView];

    _previewTitleLabel = [self makeLabelWithFrame:CGRectMake(16.0, 262.0, 432.0, 18.0)
                                             text:@""
                                             font:[UIFont boldSystemFontOfSize:11.0]
                                            color:[UIColor whiteColor]
                                        alignment:NSTextAlignmentCenter];
    [_coverPreviewView addSubview:_previewTitleLabel];

    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onCoverPreviewTap:)];
    tap.numberOfTapsRequired = 1;
    [_coverPreviewView addGestureRecognizer:tap];
}

- (void)updateSkinButtonSelection {
    for (UIButton *b in _skinButtons) {
        NSInteger idx = b.tag - 811;
        BOOL sel = (idx == _skinStyle);
        UIImage *bg = sel ? ((_skinStyle == 0) ? _segSelectedBlue : _segSelectedAmber) : nil;
        [b setBackgroundImage:bg forState:UIControlStateNormal];
        [b setBackgroundImage:bg forState:UIControlStateHighlighted];
        UIColor *tc = sel ? [UIColor whiteColor] : [UIColor colorWithRed:0.541 green:0.573 blue:0.620 alpha:1.0];
        [b setTitleColor:tc forState:UIControlStateNormal];
        b.titleLabel.font = sel ? [UIFont boldSystemFontOfSize:10.0] : [UIFont systemFontOfSize:10.0];
    }
}

- (void)onSkinButtonTap:(UIButton *)sender {
    NSInteger style = sender.tag - 811;
    [self selectSkin:style animated:YES];
}

- (void)selectSkin:(NSInteger)style animated:(BOOL)animated {
    (void)animated;
    NSInteger st = MAX(0, MIN(3, style));
    if (![self isViewLoaded]) {
        _skinStyle = st;
        return;
    }
    if (st == _skinStyle && _skinImageView.image != nil) {
        [self updateSkinButtonSelection];
        return;
    }
    [self applySkinStyle:st persist:YES];
}

- (void)applySkinStyle:(NSInteger)style persist:(BOOL)persist {
    NSInteger st = MAX(0, MIN(3, style));
    NSInteger old = _skinStyle;
    _skinStyle = st;
    if (persist) {
        [RRPreferences sharedPreferences].landscapeSkinStyle = st;
        [[RRPreferences sharedPreferences] saveToDisk];
    }
    if (![self isViewLoaded]) return;

    // Single-live-skin bitmap rule: drop old image/view refs before baking the new skin.
    _skinImageView.image = nil;
    [RRLandscapeSkinRenderer releaseCachedImage];
    [self destroySkinViews];
    _coverPreviewView.hidden = YES;

    [self buildSkinViewsForStyle:st];
    UIImage *skinImage = [RRLandscapeSkinRenderer imageForSkin:st];
    _skinImageView.image = skinImage;
    [self updateSkinButtonSelection];
    [self refreshUI];
    [self refreshTelemetry];

    [[RRLogger sharedLogger] logFormat:@"LANDSCAPE skin=%ld (%@) rendered=%@ cache=%ld view=%@ rss=%.2fMB",
        (long)st, [RRLandscapeSkinRenderer displayNameForSkin:st],
        skinImage ? @"yes" : @"no", (long)[RRLandscapeSkinRenderer activeSkinCacheCount],
        NSStringFromCGRect(self.view.bounds), RRMegabytesRSS()];
    if (old != st) {
        _chassisView.alpha = 0.0;
        [UIView animateWithDuration:0.16 animations:^{
            self->_chassisView.alpha = 1.0;
        }];
    }
}

- (void)buildSkinViewsForStyle:(NSInteger)style {
    _lastArtworkKey = nil;
    switch (style) {
        case RRLandscapeSkinMarantz: [self buildMarantzViews]; break;
        case RRLandscapeSkinWalnutTube: [self buildWalnutViews]; break;
        case RRLandscapeSkinBraun: [self buildBraunViews]; break;
        case RRLandscapeSkinShortwave: [self buildShortwaveViews]; break;
        default: [self buildMarantzViews]; break;
    }
}

- (void)destroySkinViews {
    if (_activePlaySpinner) {
        [_activePlaySpinner stopAnimating];
    }
    if (_chassisView) {
        NSArray *subs = [_chassisView.subviews copy];
        for (UIView *v in subs) [v removeFromSuperview];
    }
    // Active references
    _activePlayButton = nil;
    _activePlaySpinner = nil;
    _activePlayGlyphView = nil;
    _activePlayUsesButtonImage = NO;
    _activeMeterView = nil;
    _activeBufferView = nil;
    _activeTrackMarquee = nil;
    _activeRxLedView = nil;
    _volumeView = nil;

    // Marantz
    _vuBgView = nil; _vuScaleView = nil; _vuNeedleView = nil;
    _marantzTunerNeedle = nil; _marantzScanDots = nil; _marantzStereoLabel = nil;
    _marantzRxLed = nil; _marantzTrack = nil; _marantzRateLabel = nil; _marantzBuffer = nil;
    _marantzFavButton = nil; _marantzTimerButton = nil; _marantzCoverButton = nil; _marantzInfoButton = nil;
    _marantzFavLabel = nil; _marantzTimerLabel = nil; _marantzCoverLabel = nil; _marantzInfoLabel = nil;
    _marantzFavLed = nil; _marantzTimerLed = nil;
    _marantzCoverOverlay = nil; _marantzCoverImage = nil; _marantzCoverTitle = nil; _marantzCoverSubtitle = nil;
    _marantzTunerTouch = nil; _marantzGyroTouch = nil; _marantzCoverShown = NO;

    // Walnut
    _walnutContentImageView = nil; _walnutTubeGlowView = nil; _walnutCoverGlassView = nil;
    _walnutWindowButton = nil; _walnutMeter = nil; _walnutRxLed = nil; _walnutRateLabel = nil;
    _walnutBuffer = nil; _walnutTrack = nil; _walnutDialGlow = nil; _walnutDialPointer = nil;
    _walnutDialTouch = nil; _walnutPlayButton = nil; _walnutPrevButton = nil; _walnutNextButton = nil;
    _walnutPlaySpinner = nil;
    _walnutFavButton = nil; _walnutTimerButton = nil; _walnutInfoButton = nil;
    _walnutFavLabel = nil; _walnutTimerLabel = nil; _walnutInfoLabel = nil;
    _walnutFavLed = nil; _walnutTimerLed = nil;
    _walnutCoverBaked = nil; _walnutShowTube = NO; _walnutUserToggled = NO;

    // Braun
    _braunCoverButton = nil; _braunCoverImageView = nil; _braunRxLed = nil;
    _braunTrack = nil; _braunTelemetryLabel = nil; _braunTunerPointer = nil; _braunTunerTouch = nil;
    _braunMeter = nil; _braunBuffer = nil; _braunDiscButton = nil; _braunDiscGlyph = nil; _braunSpinner = nil;
    _braunPrevButton = nil; _braunNextButton = nil; _braunFavButton = nil; _braunTimerButton = nil;
    _braunInfoButton = nil; _braunCoverKeyButton = nil;

    // Shortwave
    _swCoverButton = nil; _swCoverImageView = nil; _swRxLed = nil; _swOnAirLed = nil;
    _swRateLabel = nil; _swLatencyLabel = nil; _swSevenSeg = nil; _swMeter = nil; _swTrack = nil;
    _swBuffer = nil; _swStatusView = nil; _swLcdDimView = nil;
    _swFavButton = nil; _swTimerButton = nil; _swInfoButton = nil;
    _swFavLabel = nil; _swTimerLabel = nil; _swInfoLabel = nil; _swFavLed = nil; _swTimerLed = nil;
    _swPrevButton = nil; _swPlayButton = nil; _swNextButton = nil; _swPlayGlyph = nil; _swSpinner = nil;
    _swJogTouch = nil;
    _mKeyStations = nil; _mKeyButtons = nil; _mKeyLeds = nil; _mKeyNameLabels = nil;

    _lastArtworkKey = nil;
    _rxPulse = 0.0;
    _vuGlowPlayingImage = nil;
    _vuGlowPausedImage = nil;
    _vuEnergy = 0.0;
    _vuAngleDeg = 0.0;
    _sevenSegmentDisplayText = nil;
    _lastTelemetryAt = 0.0;
    RRLandscapeRateStateReset(&_swRateState);
    _swRateStationKey = nil;
}

#pragma mark - Skin 0: Marantz blue-face receiver

- (void)buildMarantzViews {
    // --- analog VU meter (inside glass window at 36,26,88,64) ---
    CGRect vuRect = CGRectMake(36.0, 26.0, 88.0, 64.0);
    _vuBgView = [[UIImageView alloc] initWithFrame:vuRect];
    _vuBgView.tag = 860;
    _vuBgView.image = [RRLandscapeSkinRenderer marantzVUGlowImagePlaying:NO];
    _vuBgView.userInteractionEnabled = NO;
    [_chassisView addSubview:_vuBgView];

    _vuScaleView = [[UIImageView alloc] initWithFrame:vuRect];
    _vuScaleView.tag = 861;
    _vuScaleView.image = [RRLandscapeSkinRenderer marantzVUScaleImage];
    _vuScaleView.userInteractionEnabled = NO;
    [_chassisView addSubview:_vuScaleView];

    _vuNeedleView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 8.0, 36.0)];
    _vuNeedleView.tag = 862;
    _vuNeedleView.image = [RRLandscapeSkinRenderer marantzVUNeedleImage];
    _vuNeedleView.userInteractionEnabled = NO;
    _vuNeedleView.layer.anchorPoint = CGPointMake(0.5, 1.0);
    _vuNeedleView.center = CGPointMake(vuRect.origin.x + 44.0, vuRect.origin.y + 60.0);
    // Image points up (-90°); logical scale angle -128°..-50° needs +90°.
    _vuNeedleView.transform = CGAffineTransformMakeRotation((CGFloat)((-128.0 + 90.0) * M_PI / 180.0));
    [_chassisView addSubview:_vuNeedleView];

    _marantzStereoLabel = [self makeLabelWithFrame:CGRectMake(148.0, 28.0, 50.0, 14.0)
                                               text:@"STEREO"
                                               font:[UIFont boldSystemFontOfSize:8.5]
                                              color:[UIColor colorWithRed:0.949 green:0.706 blue:0.427 alpha:0.98]
                                          alignment:NSTextAlignmentCenter];
    _marantzStereoLabel.tag = 869;
    [_chassisView addSubview:_marantzStereoLabel];

    _marantzRxLed = [[UIImageView alloc] initWithFrame:CGRectMake(414.5, 30.0, 6.0, 6.0)];
    _marantzRxLed.image = [RRTheme ledImageForState:0];
    _marantzRxLed.hidden = YES;
    [_chassisView addSubview:_marantzRxLed];

    _marantzTunerNeedle = [[UIImageView alloc] initWithFrame:CGRectMake(143.0, 62.0, 10.0, 24.0)];
    _marantzTunerNeedle.tag = 863;
    _marantzTunerNeedle.image = [RRLandscapeSkinRenderer marantzTunerNeedleImage];
    _marantzTunerNeedle.userInteractionEnabled = NO;
    [_chassisView addSubview:_marantzTunerNeedle];

    _marantzScanDots = [[RRLandscapeScanDotsView alloc] initWithFrame:CGRectMake(148.0, 74.0, 266.0, 8.0)];
    _marantzScanDots.tag = 864;
    _marantzScanDots.hidden = YES;
    [_chassisView addSubview:_marantzScanDots];

    // --- fluorescence info slot (36,96,392,26) ---
    _marantzTrack = [[RRLandscapeMarqueeView alloc] initWithFrame:CGRectMake(40.0, 99.0, 254.0, 21.0)];
    _marantzTrack.tag = 866;
    _marantzTrack.textAlignment = NSTextAlignmentLeft;
    [_chassisView addSubview:_marantzTrack];

    _marantzRateLabel = [self makeLabelWithFrame:CGRectMake(298.0, 99.0, 126.0, 14.0)
                                            text:@"0.0 KB/s"
                                            font:[UIFont systemFontOfSize:10.0]
                                           color:[UIColor colorWithRed:0.435 green:0.729 blue:0.839 alpha:1.0]
                                       alignment:NSTextAlignmentRight];
    _marantzRateLabel.tag = 867;
    [_chassisView addSubview:_marantzRateLabel];

    _marantzBuffer = [[RRLandscapeBufferView alloc] initWithFrame:CGRectMake(300.0, 116.0, 124.0, 2.0) segments:0];
    _marantzBuffer.tag = 868;
    _marantzBuffer.trackColor = [UIColor colorWithRed:0.04 green:0.10 blue:0.14 alpha:0.95];
    [_chassisView addSubview:_marantzBuffer];

    // --- 4 micro-concave brushed silver capsule keys (y=146,h=24,w=82,gap=14) ---
    NSArray *keyFrames = @[
        [NSValue valueWithCGRect:CGRectMake(47.0, 146.0, 82.0, 24.0)],
        [NSValue valueWithCGRect:CGRectMake(143.0, 146.0, 82.0, 24.0)],
        [NSValue valueWithCGRect:CGRectMake(239.0, 146.0, 82.0, 24.0)],
        [NSValue valueWithCGRect:CGRectMake(335.0, 146.0, 82.0, 24.0)]
    ];
    NSArray *titles = @[@"收藏", @"定时", @"封面", @"流信息"];
    NSArray *actions = @[@"onFavTap", @"onTimerTap", @"onMarantzCoverTap", @"onInfoTap"];
    NSMutableArray *allBtns = [NSMutableArray array];
    for (NSInteger i = 0; i < 4; i++) {
        CGRect f = [keyFrames[(NSUInteger)i] CGRectValue];
        UIButton *b = [self makeButtonWithFrame:f tag:870 + i action:NSSelectorFromString(actions[(NSUInteger)i])];
        [b setBackgroundImage:[RRLandscapeSkinRenderer marantzCapsuleKeyHighlighted:NO] forState:UIControlStateNormal];
        [b setBackgroundImage:[RRLandscapeSkinRenderer marantzCapsuleKeyHighlighted:YES] forState:UIControlStateHighlighted];
        BOOL withLed = (i == 0 || i == 1);
        UILabel *lab = [self makeLabelWithFrame:CGRectMake(withLed ? 12.0 : 0.0, 3.0, withLed ? 64.0 : 82.0, 18.0)
                                           text:titles[(NSUInteger)i]
                                           font:[UIFont boldSystemFontOfSize:10.0]
                                          color:[UIColor colorWithRed:0.17 green:0.18 blue:0.20 alpha:1.0]
                                      alignment:NSTextAlignmentCenter];
        [b addSubview:lab];
        [allBtns addObject:lab];
        if (withLed) {
            UIImageView *led = [[UIImageView alloc] initWithFrame:CGRectMake(6.0, 9.0, 6.0, 6.0)];
            led.image = [RRTheme ledImageForState:1];
            led.hidden = YES;
            [b addSubview:led];
            if (i == 0) _marantzFavLed = led; else _marantzTimerLed = led;
        }
        [_chassisView addSubview:b];
        if (i == 0) { _marantzFavButton = b; _marantzFavLabel = lab; }
        else if (i == 1) { _marantzTimerButton = b; _marantzTimerLabel = lab; }
        else if (i == 2) { _marantzCoverButton = b; _marantzCoverLabel = lab; }
        else { _marantzInfoButton = b; _marantzInfoLabel = lab; }
    }

    // --- core transport row: prev (34), play (54), next (34) ---
    _marantzPrevButton = [self makeButtonWithFrame:CGRectMake(207.0, 200.0, 34.0, 34.0) tag:852 action:@selector(onPrevTap)];
    [_marantzPrevButton setImage:[RRLandscapeSkinRenderer metalSkipGlyphNext:NO size:34.0 brass:NO] forState:UIControlStateNormal];
    [_chassisView addSubview:_marantzPrevButton];

    _marantzPlayButton = [self makeButtonWithFrame:CGRectMake(247.0, 190.0, 54.0, 54.0) tag:851 action:@selector(onPlayTap)];
    [_marantzPlayButton setImage:[RRLandscapeSkinRenderer marantzPlayImagePlaying:NO] forState:UIControlStateNormal];
    [_chassisView addSubview:_marantzPlayButton];
    _activePlayButton = _marantzPlayButton;
    _activePlayUsesButtonImage = YES;
    _activePlayGlyphView = nil;
    _activePlaySpinner = [self spinnerInButton:_marantzPlayButton style:UIActivityIndicatorViewStyleWhiteLarge];

    _marantzNextButton = [self makeButtonWithFrame:CGRectMake(307.0, 200.0, 34.0, 34.0) tag:853 action:@selector(onNextTap)];
    [_marantzNextButton setImage:[RRLandscapeSkinRenderer metalSkipGlyphNext:YES size:34.0 brass:NO] forState:UIControlStateNormal];
    [_chassisView addSubview:_marantzNextButton];

    // native MPVolumeView (98,210,96,22)
    RRVolumeView *volume = [[RRVolumeView alloc] initWithFrame:CGRectMake(98.0, 210.0, 96.0, 22.0)];
    volume.rrSkinStyle = RRLandscapeSkinMarantz;
    _volumeView = volume;
    _volumeView.backgroundColor = [UIColor clearColor];
    _volumeView.tag = 854;
    [_chassisView addSubview:_volumeView];

    // gyro-touch horizontal knurled wheel gesture zone (356,196,72,44)
    _marantzGyroTouch = [[UIView alloc] initWithFrame:CGRectMake(356.0, 196.0, 72.0, 44.0)];
    _marantzGyroTouch.backgroundColor = [UIColor clearColor];
    _marantzGyroTouch.tag = 875;
    UIPanGestureRecognizer *gyroPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onMarantzGyroPan:)];
    [_marantzGyroTouch addGestureRecognizer:gyroPan];
    [_chassisView addSubview:_marantzGyroTouch];

    // transparent tuner drag overlay (134,26,294,64) must be last above tuner markings
    _marantzTunerTouch = [[UIView alloc] initWithFrame:CGRectMake(134.0, 26.0, 294.0, 64.0)];
    _marantzTunerTouch.backgroundColor = [UIColor clearColor];
    _marantzTunerTouch.tag = 865;
    UIPanGestureRecognizer *tunerPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onMarantzTunerPan:)];
    [_marantzTunerTouch addGestureRecognizer:tunerPan];
    [_chassisView addSubview:_marantzTunerTouch];

    // --- Marantz glass cover overlay (hidden until 封面 pressed) ---
    _marantzCoverOverlay = [[UIView alloc] initWithFrame:CGRectMake(26.0, 14.0, 412.0, 116.0)];
    _marantzCoverOverlay.tag = 874;
    _marantzCoverOverlay.backgroundColor = [UIColor clearColor];
    _marantzCoverOverlay.hidden = YES;
    UIImageView *ovBg = [[UIImageView alloc] initWithFrame:_marantzCoverOverlay.bounds];
    ovBg.image = [RRLandscapeSkinRenderer marantzCoverOverlayBackground];
    ovBg.userInteractionEnabled = NO;
    [_marantzCoverOverlay addSubview:ovBg];
    _marantzCoverImage = [[UIImageView alloc] initWithFrame:CGRectMake(24.0, 14.0, 88.0, 88.0)];
    _marantzCoverImage.contentMode = UIViewContentModeScaleAspectFill;
    _marantzCoverImage.clipsToBounds = YES;
    _marantzCoverImage.backgroundColor = [UIColor clearColor];
    [_marantzCoverOverlay addSubview:_marantzCoverImage];
    _marantzCoverTitle = [self makeLabelWithFrame:CGRectMake(128.0, 24.0, 260.0, 40.0)
                                              text:@""
                                              font:[UIFont boldSystemFontOfSize:15.0]
                                             color:[UIColor whiteColor]
                                         alignment:NSTextAlignmentLeft];
    _marantzCoverTitle.numberOfLines = 2;
    [_marantzCoverOverlay addSubview:_marantzCoverTitle];
    _marantzCoverSubtitle = [self makeLabelWithFrame:CGRectMake(128.0, 68.0, 260.0, 20.0)
                                                 text:@""
                                                 font:[UIFont systemFontOfSize:11.0]
                                                color:[UIColor colorWithRed:0.80 green:0.82 blue:0.86 alpha:1.0]
                                            alignment:NSTextAlignmentLeft];
    [_marantzCoverOverlay addSubview:_marantzCoverSubtitle];
    UILabel *hint = [self makeLabelWithFrame:CGRectMake(128.0, 93.0, 260.0, 14.0)
                                        text:@"轻点收起封面卡"
                                        font:[UIFont systemFontOfSize:9.0]
                                       color:[UIColor colorWithRed:0.98 green:0.76 blue:0.30 alpha:0.95]
                                   alignment:NSTextAlignmentLeft];
    [_marantzCoverOverlay addSubview:hint];
    UITapGestureRecognizer *ovTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onMarantzCoverOverlayTap:)];
    [_marantzCoverOverlay addGestureRecognizer:ovTap];
    [_chassisView addSubview:_marantzCoverOverlay];

    _activeMeterView = nil;
    _activeBufferView = _marantzBuffer;
    _activeTrackMarquee = _marantzTrack;
    _activeRxLedView = _marantzRxLed;
    _activePlayGlyphView = nil;
}

#pragma mark - Skin 1: Walnut tube console

- (void)buildWalnutViews {
    _walnutUserToggled = NO;
    _walnutShowTube = NO;

    // central 146x146 brass window content (cover / tube flip modes)
    CGRect contentRect = CGRectMake(60.0, 35.0, 146.0, 146.0);
    _walnutContentImageView = [[UIImageView alloc] initWithFrame:contentRect];
    _walnutContentImageView.tag = 876;
    _walnutContentImageView.backgroundColor = [UIColor colorWithRed:0.03 green:0.02 blue:0.015 alpha:1.0];
    _walnutContentImageView.contentMode = UIViewContentModeScaleAspectFill;
    _walnutContentImageView.clipsToBounds = YES;
    _walnutContentImageView.image = [RRTheme retroVinylArtworkOfSize:146.0];
    [_chassisView addSubview:_walnutContentImageView];

    _walnutTubeGlowView = [[UIImageView alloc] initWithFrame:contentRect];
    _walnutTubeGlowView.image = [RRLandscapeSkinRenderer walnutTubeGlowImage];
    _walnutTubeGlowView.alpha = 0.25;
    _walnutTubeGlowView.hidden = YES;
    _walnutTubeGlowView.userInteractionEnabled = NO;
    [_chassisView addSubview:_walnutTubeGlowView];

    _walnutCoverGlassView = [[UIImageView alloc] initWithFrame:contentRect];
    _walnutCoverGlassView.image = [RRLandscapeSkinRenderer walnutCoverGlassImage];
    _walnutCoverGlassView.hidden = YES;
    _walnutCoverGlassView.userInteractionEnabled = NO;
    [_chassisView addSubview:_walnutCoverGlassView];

    _walnutWindowButton = [self makeButtonWithFrame:contentRect tag:877 action:@selector(toggleWalnutWindowMode)];
    [_chassisView addSubview:_walnutWindowButton];

    // left-bottom instrument slot (26,196,214,64)
    _walnutMeter = [[RRLandscapeBarMeterView alloc] initWithFrame:CGRectMake(34.0, 202.0, 128.0, 22.0)
                                                           barCount:7
                                                              style:RRLandscapeMeterStyleGradient];
    _walnutMeter.tag = 878;
    [_chassisView addSubview:_walnutMeter];

    _walnutRxLed = [[UIImageView alloc] initWithFrame:CGRectMake(182.0, 201.0, 8.0, 8.0)];
    _walnutRxLed.tag = 885;
    _walnutRxLed.image = [RRTheme ledImageForState:0];
    _walnutRxLed.hidden = YES;
    [_chassisView addSubview:_walnutRxLed];

    _walnutRateLabel = [self makeLabelWithFrame:CGRectMake(194.0, 199.0, 44.0, 15.0)
                                           text:@"0.0 KB/s"
                                           font:[RRTheme monoFontOfSize:8.0 bold:YES]
                                          color:[UIColor colorWithRed:0.91 green:0.76 blue:0.48 alpha:1.0]
                                      alignment:NSTextAlignmentLeft];
    _walnutRateLabel.tag = 879;
    [_chassisView addSubview:_walnutRateLabel];

    _walnutBuffer = [[RRLandscapeBufferView alloc] initWithFrame:CGRectMake(34.0, 228.0, 198.0, 2.0) segments:0];
    _walnutBuffer.tag = 880;
    _walnutBuffer.trackColor = [UIColor colorWithRed:0.06 green:0.10 blue:0.06 alpha:0.95];
    [_chassisView addSubview:_walnutBuffer];

    _walnutTrack = [[RRLandscapeMarqueeView alloc] initWithFrame:CGRectMake(34.0, 232.0, 198.0, 22.0)];
    _walnutTrack.tag = 881;
    _walnutTrack.textAlignment = NSTextAlignmentCenter;
    [_chassisView addSubview:_walnutTrack];

    // right-side 136x136 circular brass tuning dial (287,24)
    CGRect dialRect = CGRectMake(287.0, 24.0, 136.0, 136.0);
    _walnutDialGlow = [[UIImageView alloc] initWithFrame:dialRect];
    _walnutDialGlow.tag = 882;
    _walnutDialGlow.image = [RRLandscapeSkinRenderer walnutDialGlowImage];
    _walnutDialGlow.alpha = 0.10;
    _walnutDialGlow.userInteractionEnabled = NO;
    [_chassisView addSubview:_walnutDialGlow];

    _walnutDialPointer = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, 10.0, 44.0)];
    _walnutDialPointer.tag = 883;
    _walnutDialPointer.image = [RRLandscapeSkinRenderer walnutDialPointerImage];
    _walnutDialPointer.userInteractionEnabled = NO;
    _walnutDialPointer.layer.anchorPoint = CGPointMake(0.5, 1.0);
    _walnutDialPointer.center = CGPointMake(CGRectGetMidX(dialRect), CGRectGetMidY(dialRect));
    [_chassisView addSubview:_walnutDialPointer];

    _walnutDialTouch = [[UIView alloc] initWithFrame:dialRect];
    _walnutDialTouch.tag = 884;
    _walnutDialTouch.backgroundColor = [UIColor clearColor];
    UIPanGestureRecognizer *dialPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onWalnutDialPan:)];
    [_walnutDialTouch addGestureRecognizer:dialPan];
    [_chassisView addSubview:_walnutDialTouch];

    // main transport controls: prev 30, play 42, next 30
    _walnutPrevButton = [self makeButtonWithFrame:CGRectMake(296.0, 176.0, 30.0, 30.0) tag:852 action:@selector(onPrevTap)];
    [_walnutPrevButton setImage:[RRLandscapeSkinRenderer metalSkipGlyphNext:NO size:30.0 brass:YES] forState:UIControlStateNormal];
    [_chassisView addSubview:_walnutPrevButton];

    _walnutPlayButton = [self makeButtonWithFrame:CGRectMake(334.0, 170.0, 42.0, 42.0) tag:851 action:@selector(onPlayTap)];
    [_walnutPlayButton setImage:[RRLandscapeSkinRenderer walnutPlayImagePlaying:NO] forState:UIControlStateNormal];
    [_chassisView addSubview:_walnutPlayButton];
    _activePlayButton = _walnutPlayButton;
    _activePlayUsesButtonImage = YES;
    _activePlayGlyphView = nil;
    _walnutPlaySpinner = [self spinnerInButton:_walnutPlayButton style:UIActivityIndicatorViewStyleWhite];
    _activePlaySpinner = _walnutPlaySpinner;

    _walnutNextButton = [self makeButtonWithFrame:CGRectMake(384.0, 176.0, 30.0, 30.0) tag:853 action:@selector(onNextTap)];
    [_walnutNextButton setImage:[RRLandscapeSkinRenderer metalSkipGlyphNext:YES size:30.0 brass:YES] forState:UIControlStateNormal];
    [_chassisView addSubview:_walnutNextButton];

    // three brass micro-capsules y=218, 56x22
    NSArray *frames = @[
        [NSValue valueWithCGRect:CGRectMake(267.0, 216.0, 56.0, 22.0)],
        [NSValue valueWithCGRect:CGRectMake(328.0, 216.0, 56.0, 22.0)],
        [NSValue valueWithCGRect:CGRectMake(389.0, 216.0, 56.0, 22.0)]
    ];
    NSArray *titles = @[@"收藏", @"定时", @"信息"];
    NSArray *actions = @[@"onFavTap", @"onTimerTap", @"onInfoTap"];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [self makeButtonWithFrame:[frames[(NSUInteger)i] CGRectValue] tag:886 + i action:NSSelectorFromString(actions[(NSUInteger)i])];
        [b setBackgroundImage:[RRLandscapeSkinRenderer walnutCapsuleKeyHighlighted:NO] forState:UIControlStateNormal];
        [b setBackgroundImage:[RRLandscapeSkinRenderer walnutCapsuleKeyHighlighted:YES] forState:UIControlStateHighlighted];
        BOOL withLed = (i < 2);
        UILabel *lab = [self makeLabelWithFrame:CGRectMake(withLed ? 10.0 : 0.0, 3.0, withLed ? 44.0 : 56.0, 16.0)
                                           text:titles[(NSUInteger)i]
                                           font:[UIFont boldSystemFontOfSize:9.0]
                                          color:[UIColor colorWithRed:0.16 green:0.10 blue:0.04 alpha:1.0]
                                      alignment:NSTextAlignmentCenter];
        [b addSubview:lab];
        if (withLed) {
            UIImageView *led = [[UIImageView alloc] initWithFrame:CGRectMake(4.0, 8.0, 5.0, 5.0)];
            led.image = [RRTheme ledImageForState:1];
            led.hidden = YES;
            [b addSubview:led];
            if (i == 0) _walnutFavLed = led; else _walnutTimerLed = led;
        }
        [_chassisView addSubview:b];
        if (i == 0) { _walnutFavButton = b; _walnutFavLabel = lab; }
        else if (i == 1) { _walnutTimerButton = b; _walnutTimerLabel = lab; }
        else { _walnutInfoButton = b; _walnutInfoLabel = lab; }
    }

    // bottom native MPVolumeView (w=166,h=22) with baked warm-gold speaker glyph
    RRVolumeView *volume = [[RRVolumeView alloc] initWithFrame:CGRectMake(280.0, 246.0, 166.0, 22.0)];
    volume.rrSkinStyle = RRLandscapeSkinWalnutTube;
    _volumeView = volume;
    _volumeView.backgroundColor = [UIColor clearColor];
    _volumeView.tag = 854;
    [_chassisView addSubview:_volumeView];

    _activeMeterView = _walnutMeter;
    _activeBufferView = _walnutBuffer;
    _activeTrackMarquee = _walnutTrack;
    _activeRxLedView = _walnutRxLed;
    _activePlayGlyphView = nil;
}

#pragma mark - Skin 2: Braun ivory industrial

- (void)buildBraunViews {
    _braunRxLed = [[UIImageView alloc] initWithFrame:CGRectMake(216.0, 22.0, 6.0, 6.0)];
    _braunRxLed.tag = 905;
    _braunRxLed.image = [RRTheme ledImageForState:0];
    _braunRxLed.hidden = YES;
    [_chassisView addSubview:_braunRxLed];

    // 46x46 white-framed cover (tap for enlarged preview)
    _braunCoverButton = [self makeButtonWithFrame:CGRectMake(18.0, 216.0, 46.0, 46.0) tag:900 action:@selector(toggleCoverPreview)];
    [_chassisView addSubview:_braunCoverButton];
    _braunCoverImageView = [[UIImageView alloc] initWithFrame:CGRectMake(3.0, 3.0, 40.0, 40.0)];
    _braunCoverImageView.backgroundColor = [UIColor clearColor];
    _braunCoverImageView.contentMode = UIViewContentModeScaleAspectFill;
    _braunCoverImageView.clipsToBounds = YES;
    _braunCoverImageView.image = [RRTheme retroVinylArtworkOfSize:40.0];
    _braunCoverImageView.userInteractionEnabled = NO;
    [_braunCoverButton addSubview:_braunCoverImageView];
    UIImageView *coverHairline = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, 46.0, 46.0)];
    coverHairline.image = [RRLandscapeSkinRenderer braunCoverHairlineImage];
    coverHairline.userInteractionEnabled = NO;
    coverHairline.backgroundColor = [UIColor clearColor];
    [_braunCoverButton addSubview:coverHairline];

    _braunTrack = [[RRLandscapeMarqueeView alloc] initWithFrame:CGRectMake(74.0, 216.0, 152.0, 22.0)];
    _braunTrack.tag = 906;
    _braunTrack.textAlignment = NSTextAlignmentLeft;
    _braunTrack.truncateWithEllipsis = YES;
    _braunTrack.hidden = NO;
    [_chassisView addSubview:_braunTrack];

    _braunTelemetryLabel = [self makeLabelWithFrame:CGRectMake(74.0, 240.0, 152.0, 18.0)
                                               text:@"LIVE · 0.0 KB/s"
                                               font:[UIFont systemFontOfSize:10.0]
                                              color:[UIColor colorWithRed:0.463 green:0.451 blue:0.424 alpha:1.0]
                                          alignment:NSTextAlignmentLeft];
    _braunTelemetryLabel.tag = 907;
    [_chassisView addSubview:_braunTelemetryLabel];

    // pure black tuner window dynamics: 10-block meter, 2pt buffer, orange pointer
    _braunMeter = [[RRLandscapeBarMeterView alloc] initWithFrame:CGRectMake(254.0, 54.0, 180.0, 12.0)
                                                           barCount:10
                                                              style:RRLandscapeMeterStyleWarmBlocks];
    _braunMeter.tag = 903;
    [_chassisView addSubview:_braunMeter];

    _braunBuffer = [[RRLandscapeBufferView alloc] initWithFrame:CGRectMake(254.0, 74.0, 180.0, 3.0) segments:0];
    _braunBuffer.tag = 904;
    _braunBuffer.trackColor = [UIColor colorWithRed:0.16 green:0.16 blue:0.15 alpha:0.95];
    [_chassisView addSubview:_braunBuffer];

    _braunTunerPointer = [[UIImageView alloc] initWithFrame:CGRectMake(251.0, 42.0, 6.0, 11.0)];
    _braunTunerPointer.tag = 901;
    _braunTunerPointer.image = [RRLandscapeSkinRenderer braunPointerImage];
    _braunTunerPointer.userInteractionEnabled = NO;
    [_chassisView addSubview:_braunTunerPointer];

    _braunTunerTouch = [[UIView alloc] initWithFrame:CGRectMake(242.0, 18.0, 204.0, 68.0)];
    _braunTunerTouch.tag = 902;
    _braunTunerTouch.backgroundColor = [UIColor clearColor];
    UIPanGestureRecognizer *tunerPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onBraunTunerPan:)];
    [_braunTunerTouch addGestureRecognizer:tunerPan];
    [_chassisView addSubview:_braunTunerTouch];

    // 92x92 frosted light-gray concave main dial / flywheel
    _braunDiscButton = [self makeButtonWithFrame:CGRectMake(350.0, 106.0, 92.0, 92.0) tag:851 action:@selector(onPlayTap)];
    [_braunDiscButton setBackgroundImage:[RRLandscapeSkinRenderer braunDiscImage] forState:UIControlStateNormal];
    [_braunDiscButton setBackgroundImage:[RRLandscapeSkinRenderer braunDiscImage] forState:UIControlStateHighlighted];
    UIPanGestureRecognizer *discPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onBraunDiscPan:)];
    [_braunDiscButton addGestureRecognizer:discPan];
    [_chassisView addSubview:_braunDiscButton];

    _braunDiscGlyph = [[UIImageView alloc] initWithFrame:CGRectMake(31.0, 31.0, 30.0, 30.0)];
    _braunDiscGlyph.backgroundColor = [UIColor clearColor];
    _braunDiscGlyph.userInteractionEnabled = NO;
    _braunDiscGlyph.image = [RRLandscapeSkinRenderer glyphImagePlaying:NO color:[UIColor colorWithRed:37.0/255.0 green:37.0/255.0 blue:34.0/255.0 alpha:1.0] size:30.0];
    [_braunDiscButton addSubview:_braunDiscGlyph];

    _activePlayButton = _braunDiscButton;
    _activePlayUsesButtonImage = NO;
    _activePlayGlyphView = _braunDiscGlyph;
    _braunSpinner = [self spinnerInButton:_braunDiscButton style:UIActivityIndicatorViewStyleGray];
    _activePlaySpinner = _braunSpinner;

    // 2 x 3 Braun classic color-dot mechanical keys (28pt diameter)
    _braunPrevButton = [self makeButtonWithFrame:CGRectMake(262.0, 110.0, 28.0, 28.0) tag:852 action:@selector(onPrevTap)];
    [_braunPrevButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:0] forState:UIControlStateNormal];
    [_chassisView addSubview:_braunPrevButton];

    _braunNextButton = [self makeButtonWithFrame:CGRectMake(310.0, 110.0, 28.0, 28.0) tag:853 action:@selector(onNextTap)];
    [_braunNextButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:1] forState:UIControlStateNormal];
    [_chassisView addSubview:_braunNextButton];

    _braunFavButton = [self makeButtonWithFrame:CGRectMake(262.0, 154.0, 28.0, 28.0) tag:908 action:@selector(onFavTap)];
    [_braunFavButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:2] forState:UIControlStateNormal];
    [_chassisView addSubview:_braunFavButton];

    _braunTimerButton = [self makeButtonWithFrame:CGRectMake(310.0, 154.0, 28.0, 28.0) tag:909 action:@selector(onTimerTap)];
    [_braunTimerButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:4] forState:UIControlStateNormal];
    [_chassisView addSubview:_braunTimerButton];

    _braunInfoButton = [self makeButtonWithFrame:CGRectMake(262.0, 198.0, 28.0, 28.0) tag:910 action:@selector(onInfoTap)];
    [_braunInfoButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:5] forState:UIControlStateNormal];
    [_chassisView addSubview:_braunInfoButton];

    _braunCoverKeyButton = [self makeButtonWithFrame:CGRectMake(310.0, 198.0, 28.0, 28.0) tag:911 action:@selector(toggleCoverPreview)];
    [_braunCoverKeyButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:6] forState:UIControlStateNormal];
    [_chassisView addSubview:_braunCoverKeyButton];

    // bottom native MPVolumeView (204x24 row at 242,242)
    RRVolumeView *volume = [[RRVolumeView alloc] initWithFrame:CGRectMake(258.0, 243.0, 180.0, 22.0)];
    volume.rrSkinStyle = RRLandscapeSkinBraun;
    _volumeView = volume;
    _volumeView.backgroundColor = [UIColor clearColor];
    _volumeView.tag = 854;
    [_chassisView addSubview:_volumeView];

    _activeMeterView = _braunMeter;
    _activeBufferView = _braunBuffer;
    _activeTrackMarquee = _braunTrack;
    _activeRxLedView = _braunRxLed;
}

#pragma mark - Skin 3: Shortwave black-gold communications receiver

- (void)buildShortwaveViews {
    // LCD active-area dim layer (added first so dynamic dark-ink elements draw above it)
    _swLcdDimView = [[UIView alloc] initWithFrame:CGRectMake(186.0, 22.0, 256.0, 132.0)];
    _swLcdDimView.tag = 930;
    _swLcdDimView.backgroundColor = [UIColor blackColor];
    _swLcdDimView.alpha = 0.0;
    _swLcdDimView.userInteractionEnabled = NO;
    [_chassisView addSubview:_swLcdDimView];

    _swStatusView = [[RRLandscapeLCDStatusView alloc] initWithFrame:CGRectMake(190.0, 22.0, 248.0, 14.0)];
    _swStatusView.tag = 925;
    [_chassisView addSubview:_swStatusView];

    _swSevenSeg = [[RRLandscapeSevenSegView alloc] initWithFrame:CGRectMake(190.0, 40.0, 248.0, 46.0)];
    _swSevenSeg.tag = 926;
    _swSevenSeg.displayText = @"88.10";
    [_chassisView addSubview:_swSevenSeg];

    _swMeter = [[RRLandscapeBarMeterView alloc] initWithFrame:CGRectMake(190.0, 92.0, 248.0, 24.0)
                                                           barCount:10
                                                              style:RRLandscapeMeterStyleLCDBlocks];
    _swMeter.tag = 927;
    [_chassisView addSubview:_swMeter];

    _swTrack = [[RRLandscapeMarqueeView alloc] initWithFrame:CGRectMake(190.0, 122.0, 248.0, 20.0)];
    _swTrack.tag = 928;
    _swTrack.textAlignment = NSTextAlignmentLeft;
    [_chassisView addSubview:_swTrack];

    _swBuffer = [[RRLandscapeBufferView alloc] initWithFrame:CGRectMake(190.0, 148.0, 248.0, 3.0) segments:20];
    _swBuffer.tag = 929;
    _swBuffer.trackColor = [UIColor colorWithRed:0.086 green:0.133 blue:0.071 alpha:0.16];
    [_chassisView addSubview:_swBuffer];

    // RX / ON AIR grille LEDs
    _swRxLed = [[UIImageView alloc] initWithFrame:CGRectMake(118.0, 20.5, 5.0, 5.0)];
    _swRxLed.tag = 921;
    _swRxLed.image = [RRTheme ledImageForState:0];
    _swRxLed.hidden = YES;
    [_chassisView addSubview:_swRxLed];

    _swOnAirLed = [[UIImageView alloc] initWithFrame:CGRectMake(151.0, 20.5, 5.0, 5.0)];
    _swOnAirLed.tag = 922;
    _swOnAirLed.image = [RRTheme ledImageForState:2];
    _swOnAirLed.alpha = 0.22;
    [_chassisView addSubview:_swOnAirLed];

    // 48x48 dark-framed tactical cover thumbnail (tap for preview)
    _swCoverButton = [self makeButtonWithFrame:CGRectMake(18.0, 110.0, 48.0, 48.0) tag:920 action:@selector(toggleCoverPreview)];
    [_chassisView addSubview:_swCoverButton];
    _swCoverImageView = [[UIImageView alloc] initWithFrame:CGRectMake(2.0, 2.0, 44.0, 44.0)];
    _swCoverImageView.backgroundColor = [UIColor colorWithRed:0.03 green:0.035 blue:0.04 alpha:1.0];
    _swCoverImageView.contentMode = UIViewContentModeScaleAspectFill;
    _swCoverImageView.clipsToBounds = YES;
    _swCoverImageView.image = [RRTheme retroVinylArtworkOfSize:44.0];
    _swCoverImageView.userInteractionEnabled = NO;
    [_swCoverButton addSubview:_swCoverImageView];

    _swRateLabel = [self makeLabelWithFrame:CGRectMake(70.0, 110.0, 96.0, 15.0)
                                      text:@"0.0 KB/s"
                                      font:[RRTheme monoFontOfSize:9.0 bold:YES]
                                     color:[UIColor colorWithRed:0.624 green:0.878 blue:0.541 alpha:1.0]
                                 alignment:NSTextAlignmentLeft];
    _swRateLabel.tag = 923;
    [_chassisView addSubview:_swRateLabel];

    _swLatencyLabel = [self makeLabelWithFrame:CGRectMake(70.0, 127.0, 96.0, 31.0)
                                           text:@"延迟 -- · 缓冲 --"
                                           font:[RRTheme monoFontOfSize:8.0 bold:NO]
                                          color:[UIColor colorWithRed:0.659 green:0.698 blue:0.749 alpha:1.0]
                                      alignment:NSTextAlignmentLeft];
    _swLatencyLabel.numberOfLines = 2;
    _swLatencyLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _swLatencyLabel.tag = 924;
    [_chassisView addSubview:_swLatencyLabel];

    // M1..M6 physical direct-favorite keys (2 rows x 3 columns, 70x29, 7pt gap)
    _mKeyButtons = [NSMutableArray array];
    _mKeyLeds = [NSMutableArray array];
    _mKeyNameLabels = [NSMutableArray array];
    for (NSInteger i = 0; i < 6; i++) {
        NSInteger col = i % 3;
        NSInteger row = i / 3;
        CGRect f = CGRectMake(16.0 + (CGFloat)col * 77.0, 170.0 + (CGFloat)row * 36.0, 70.0, 29.0);
        UIButton *b = [self makeButtonWithFrame:f tag:890 + i action:@selector(onMKeyTap:)];
        [b setBackgroundImage:[RRLandscapeSkinRenderer shortwaveMKeyImage] forState:UIControlStateNormal];
        [b setBackgroundImage:[RRLandscapeSkinRenderer shortwaveMKeyImage] forState:UIControlStateHighlighted];
        UIImageView *led = [[UIImageView alloc] initWithFrame:CGRectMake(5.0, 4.0, 4.0, 4.0)];
        led.image = [RRTheme ledImageForState:1];
        led.hidden = YES;
        [b addSubview:led];
        UILabel *ml = [self makeLabelWithFrame:CGRectMake(12.0, 2.0, 30.0, 9.0)
                                          text:[NSString stringWithFormat:@"M%ld", (long)(i + 1)]
                                          font:[UIFont boldSystemFontOfSize:7.0]
                                         color:[UIColor colorWithRed:0.612 green:0.643 blue:0.682 alpha:1.0]
                                     alignment:NSTextAlignmentLeft];
        [b addSubview:ml];
        UILabel *nl = [self makeLabelWithFrame:CGRectMake(3.0, 12.0, 64.0, 14.0)
                                           text:@""
                                           font:[UIFont systemFontOfSize:8.0]
                                          color:[UIColor colorWithRed:0.902 green:0.910 blue:0.922 alpha:1.0]
                                      alignment:NSTextAlignmentCenter];
        [b addSubview:nl];
        [_chassisView addSubview:b];
        [_mKeyButtons addObject:b];
        [_mKeyLeds addObject:led];
        [_mKeyNameLabels addObject:nl];
    }

    // top row 3 flat tactical keys (32x22) at (252/288/324,170)
    NSArray *frames = @[
        [NSValue valueWithCGRect:CGRectMake(252.0, 170.0, 32.0, 22.0)],
        [NSValue valueWithCGRect:CGRectMake(288.0, 170.0, 32.0, 22.0)],
        [NSValue valueWithCGRect:CGRectMake(324.0, 170.0, 32.0, 22.0)]
    ];
    NSArray *titles = @[@"收藏", @"定时", @"信息"];
    NSArray *actions = @[@"onFavTap", @"onTimerTap", @"onInfoTap"];
    for (NSInteger i = 0; i < 3; i++) {
        UIButton *b = [self makeButtonWithFrame:[frames[(NSUInteger)i] CGRectValue] tag:931 + i action:NSSelectorFromString(actions[(NSUInteger)i])];
        [b setBackgroundImage:[RRLandscapeSkinRenderer shortwaveTacticalButtonWithSize:CGSizeMake(32.0, 22.0) orangeBorder:NO] forState:UIControlStateNormal];
        [b setBackgroundImage:[RRLandscapeSkinRenderer shortwaveTacticalButtonWithSize:CGSizeMake(32.0, 22.0) orangeBorder:NO] forState:UIControlStateHighlighted];
        UILabel *lab = [self makeLabelWithFrame:CGRectMake(1.0, 3.0, 30.0, 16.0)
                                           text:titles[(NSUInteger)i]
                                           font:[UIFont boldSystemFontOfSize:8.0]
                                          color:[UIColor colorWithRed:0.85 green:0.87 blue:0.90 alpha:1.0]
                                      alignment:NSTextAlignmentCenter];
        [b addSubview:lab];
        if (i < 2) {
            UIImageView *led = [[UIImageView alloc] initWithFrame:CGRectMake(2.5, 2.5, 4.0, 4.0)];
            led.image = [RRTheme ledImageForState:1];
            led.hidden = YES;
            [b addSubview:led];
            if (i == 0) _swFavLed = led; else _swTimerLed = led;
        }
        [_chassisView addSubview:b];
        if (i == 0) { _swFavButton = b; _swFavLabel = lab; }
        else if (i == 1) { _swTimerButton = b; _swTimerLabel = lab; }
        else { _swInfoButton = b; _swInfoLabel = lab; }
    }

    // bottom hardware transport: prev 28x36, orange-bordered play 40x40, next 28x36
    _swPrevButton = [self makeButtonWithFrame:CGRectMake(252.0, 200.0, 28.0, 36.0) tag:852 action:@selector(onPrevTap)];
    [_swPrevButton setBackgroundImage:[RRLandscapeSkinRenderer shortwaveTacticalButtonWithSize:CGSizeMake(28.0, 36.0) orangeBorder:NO] forState:UIControlStateNormal];
    UIImageView *prevGlyph = [[UIImageView alloc] initWithFrame:CGRectMake(6.0, 10.0, 16.0, 16.0)];
    prevGlyph.contentMode = UIViewContentModeScaleAspectFit;
    prevGlyph.image = [RRTheme transportSkipImageNext:NO size:14.0];
    [_swPrevButton addSubview:prevGlyph];
    [_chassisView addSubview:_swPrevButton];

    _swPlayButton = [self makeButtonWithFrame:CGRectMake(284.0, 198.0, 40.0, 40.0) tag:851 action:@selector(onPlayTap)];
    [_swPlayButton setBackgroundImage:[RRLandscapeSkinRenderer shortwaveTacticalButtonWithSize:CGSizeMake(40.0, 40.0) orangeBorder:YES] forState:UIControlStateNormal];
    [_swPlayButton setBackgroundImage:[RRLandscapeSkinRenderer shortwaveTacticalButtonWithSize:CGSizeMake(40.0, 40.0) orangeBorder:YES] forState:UIControlStateHighlighted];
    _swPlayGlyph = [[UIImageView alloc] initWithFrame:CGRectMake(11.0, 11.0, 18.0, 18.0)];
    _swPlayGlyph.image = [RRLandscapeSkinRenderer glyphImagePlaying:NO color:[UIColor whiteColor] size:18.0];
    _swPlayGlyph.userInteractionEnabled = NO;
    [_swPlayButton addSubview:_swPlayGlyph];
    [_chassisView addSubview:_swPlayButton];
    _activePlayButton = _swPlayButton;
    _activePlayUsesButtonImage = NO;
    _activePlayGlyphView = _swPlayGlyph;
    _swSpinner = [self spinnerInButton:_swPlayButton style:UIActivityIndicatorViewStyleWhite];
    _activePlaySpinner = _swSpinner;

    _swNextButton = [self makeButtonWithFrame:CGRectMake(328.0, 200.0, 28.0, 36.0) tag:853 action:@selector(onNextTap)];
    [_swNextButton setBackgroundImage:[RRLandscapeSkinRenderer shortwaveTacticalButtonWithSize:CGSizeMake(28.0, 36.0) orangeBorder:NO] forState:UIControlStateNormal];
    UIImageView *nextGlyph = [[UIImageView alloc] initWithFrame:CGRectMake(6.0, 10.0, 16.0, 16.0)];
    nextGlyph.contentMode = UIViewContentModeScaleAspectFit;
    nextGlyph.image = [RRTheme transportSkipImageNext:YES size:14.0];
    [_swNextButton addSubview:nextGlyph];
    [_chassisView addSubview:_swNextButton];

    // bottom-left native MPVolumeView (224x22 row at 16,244)
    RRVolumeView *volume = [[RRVolumeView alloc] initWithFrame:CGRectMake(32.0, 244.0, 208.0, 22.0)];
    volume.rrSkinStyle = RRLandscapeSkinShortwave;
    _volumeView = volume;
    _volumeView.backgroundColor = [UIColor clearColor];
    _volumeView.tag = 854;
    [_chassisView addSubview:_volumeView];

    // jog dial gesture overlay (366,170,82,82)
    _swJogTouch = [[UIView alloc] initWithFrame:CGRectMake(366.0, 170.0, 82.0, 82.0)];
    _swJogTouch.tag = 934;
    _swJogTouch.backgroundColor = [UIColor clearColor];
    UIPanGestureRecognizer *jogPan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onShortwaveJogPan:)];
    [_swJogTouch addGestureRecognizer:jogPan];
    [_chassisView addSubview:_swJogTouch];

    _activeMeterView = _swMeter;
    _activeBufferView = _swBuffer;
    _activeTrackMarquee = _swTrack;
    _activeRxLedView = _swRxLed;
}

#pragma mark - Refresh & data binding

- (UIImage *)bakedCurrentArtworkSize:(CGFloat)size radius:(CGFloat)radius {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    UIImage *src = nil;
    if (e.artworkSource >= 2 && e.albumArtwork) src = e.albumArtwork;
    else if (e.artworkSource >= 1 && e.stationArtwork) src = e.stationArtwork;
    if (!src) return [RRTheme retroVinylArtworkOfSize:size];
    UIImage *b = [RRTheme bakeRoundedArtwork:src size:size radius:radius glossy:NO];
    return b ?: src;
}

- (NSString *)engineArtworkSourceLabel {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if (e.artworkSource >= 2 && e.albumArtwork) return @"ALBUM ART";
    if (e.artworkSource >= 1 && e.stationArtwork) return @"STATION COVER";
    return @"RETRO VINYL";
}

- (void)applyWalnutWindowContent {
    if (!_walnutContentImageView) return;
    if (_walnutShowTube) {
        _walnutContentImageView.image = [RRLandscapeSkinRenderer walnutTubeModeImage];
        _walnutTubeGlowView.hidden = NO;
        _walnutCoverGlassView.hidden = YES;
    } else {
        _walnutContentImageView.image = _walnutCoverBaked ?: [RRTheme retroVinylArtworkOfSize:146.0];
        _walnutTubeGlowView.hidden = YES;
        _walnutCoverGlassView.hidden = NO;
    }
}

- (void)updateMarantzCoverOverlayContent {
    if (!_marantzCoverOverlay) return;
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    _marantzCoverImage.image = [self bakedCurrentArtworkSize:88.0 radius:4.0];
    _marantzCoverTitle.text = ([e.currentStreamTitle length] > 0) ? e.currentStreamTitle : (st.name ?: @"RetroRadio");
    _marantzCoverSubtitle.text = [NSString stringWithFormat:@"%@ · %@", [self engineArtworkSourceLabel], st.name ?: @"未播放"];
}

- (void)refreshActiveArtwork {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    NSString *key = [NSString stringWithFormat:@"%ld|%d|%d|%@|%@",
                     (long)e.artworkSource, e.albumArtwork ? 1 : 0, e.stationArtwork ? 1 : 0,
                     e.currentStreamTitle ?: @"", st.stationUUID ?: @""];
    if ([_lastArtworkKey isEqualToString:key]) return;
    _lastArtworkKey = [key copy];

    BOOL hasArt = (e.albumArtwork != nil || e.stationArtwork != nil);
    if (_walnutContentImageView) {
        _walnutCoverBaked = [self bakedCurrentArtworkSize:146.0 radius:4.0];
        if (!_walnutUserToggled) _walnutShowTube = !hasArt;
        [self applyWalnutWindowContent];
    }
    if (_braunCoverImageView) _braunCoverImageView.image = [self bakedCurrentArtworkSize:40.0 radius:1.5];
    if (_swCoverImageView) _swCoverImageView.image = [self bakedCurrentArtworkSize:44.0 radius:2.0];
    if (_marantzCoverImage) _marantzCoverImage.image = [self bakedCurrentArtworkSize:88.0 radius:4.0];
    if (_previewImageView && _coverPreviewView && !_coverPreviewView.hidden) {
        _previewImageView.image = [self bakedCurrentArtworkSize:236.0 radius:6.0];
    }
}

- (void)refreshActivePlayState {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if (!_activePlayButton) return;
    BOOL loading = [e isLoading];
    BOOL transport = [e isTransportPlaying];

    if (_activePlaySpinner) {
        if (loading) {
            _activePlaySpinner.hidden = NO;
            [_activePlaySpinner startAnimating];
        } else {
            [_activePlaySpinner stopAnimating];
            _activePlaySpinner.hidden = YES;
        }
    }
    if (_activePlayUsesButtonImage) {
        if (loading) {
            [_activePlayButton setImage:nil forState:UIControlStateNormal];
        } else if (_skinStyle == RRLandscapeSkinMarantz) {
            [_activePlayButton setImage:[RRLandscapeSkinRenderer marantzPlayImagePlaying:transport] forState:UIControlStateNormal];
        } else if (_skinStyle == RRLandscapeSkinWalnutTube) {
            [_activePlayButton setImage:[RRLandscapeSkinRenderer walnutPlayImagePlaying:transport] forState:UIControlStateNormal];
        }
    } else if (_activePlayGlyphView) {
        _activePlayGlyphView.hidden = loading;
        if (!loading) {
            if (_skinStyle == RRLandscapeSkinBraun) {
                _activePlayGlyphView.image = [RRLandscapeSkinRenderer glyphImagePlaying:transport
                                                                                 color:[UIColor colorWithRed:0.12 green:0.12 blue:0.11 alpha:1.0]
                                                                                  size:30.0];
            } else {
                _activePlayGlyphView.image = [RRLandscapeSkinRenderer glyphImagePlaying:transport
                                                                                 color:[UIColor whiteColor]
                                                                                  size:18.0];
            }
        }
    }
}

- (void)refreshActiveControls {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    RRStationStore *store = [RRStationStore sharedStore];
    BOOL fav = (st != nil && [store isFavorite:st]);
    NSInteger rem = e.sleepTimerRemainingSeconds;
    BOOL live = [e isLivePlaying];
    UIColor *darkInk = [UIColor colorWithRed:0.17 green:0.18 blue:0.20 alpha:1.0];
    UIColor *amberInk = [UIColor colorWithRed:0.56 green:0.31 blue:0.02 alpha:1.0];
    UIColor *brassInk = [UIColor colorWithRed:0.16 green:0.10 blue:0.04 alpha:1.0];
    UIColor *brassHot = [UIColor colorWithRed:0.44 green:0.22 blue:0.02 alpha:1.0];
    UIColor *swInk = [UIColor colorWithRed:0.85 green:0.87 blue:0.90 alpha:1.0];
    UIColor *swHot = [UIColor colorWithRed:1.0 green:0.78 blue:0.34 alpha:1.0];

    if (_skinStyle == RRLandscapeSkinMarantz) {
        _marantzFavLabel.text = fav ? @"已收藏" : @"收藏";
        _marantzFavLabel.textColor = fav ? amberInk : darkInk;
        _marantzFavLed.hidden = !fav;
        _marantzTimerLabel.text = (rem > 0) ? [NSString stringWithFormat:@"%ld:%02ld", (long)(rem / 60), (long)(rem % 60)] : @"定时";
        _marantzTimerLabel.textColor = (rem > 0) ? amberInk : darkInk;
        _marantzTimerLed.hidden = (rem <= 0);
        _marantzStereoLabel.textColor = live ? [UIColor colorWithRed:1.0 green:0.30 blue:0.24 alpha:1.0]
                                             : [UIColor colorWithRed:0.48 green:0.29 blue:0.16 alpha:1.0];
    } else if (_skinStyle == RRLandscapeSkinWalnutTube) {
        _walnutFavLabel.text = fav ? @"已收藏" : @"收藏";
        _walnutFavLabel.textColor = fav ? brassHot : brassInk;
        _walnutFavLed.hidden = !fav;
        _walnutTimerLabel.text = (rem > 0) ? [NSString stringWithFormat:@"%ld:%02ld", (long)(rem / 60), (long)(rem % 60)] : @"定时";
        _walnutTimerLabel.textColor = (rem > 0) ? brassHot : brassInk;
        _walnutTimerLed.hidden = (rem <= 0);
    } else if (_skinStyle == RRLandscapeSkinBraun) {
        [_braunFavButton setBackgroundImage:[RRLandscapeSkinRenderer braunKeyImageForType:(fav ? 3 : 2)]
                                   forState:UIControlStateNormal];
    } else if (_skinStyle == RRLandscapeSkinShortwave) {
        _swFavLabel.text = fav ? @"已收藏" : @"收藏";
        _swFavLabel.textColor = fav ? swHot : swInk;
        _swFavLed.hidden = !fav;
        _swTimerLabel.text = (rem > 0) ? [NSString stringWithFormat:@"%ld:%02ld", (long)(rem / 60), (long)(rem % 60)] : @"定时";
        _swTimerLabel.textColor = (rem > 0) ? swHot : swInk;
        _swTimerLed.hidden = (rem <= 0);
        _swStatusView.playing = live;
        _swStatusView.hasICY = ([RRStreamRelay sharedRelay].lastMetaint > 0);
        _swStatusView.sleepSeconds = rem;
        _swOnAirLed.alpha = live ? 1.0 : 0.22;
    }
}

- (void)refreshActiveTrack {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    BOOL loading = [e isLoading];
    NSString *text = nil;
    if (loading) {
        text = (e.loadingStageText.length > 0) ? e.loadingStageText : @"正在建立连接…";
    } else if (e.currentStreamTitle.length > 0) {
        text = e.currentStreamTitle;
    } else if (st) {
        text = (st.tags.length > 0) ? [NSString stringWithFormat:@"%@ · %@", st.name, st.tags] : st.name;
    } else {
        text = @"请选择一个电台开始收听";
    }

    if (_skinStyle == RRLandscapeSkinMarantz && _marantzTrack) {
        UIColor *c = loading ? [UIColor colorWithRed:1.0 green:0.79 blue:0.31 alpha:1.0]
                             : [UIColor colorWithRed:0.847 green:0.973 blue:1.0 alpha:1.0];
        [_marantzTrack setText:text font:[UIFont boldSystemFontOfSize:12.0] color:c alignment:NSTextAlignmentLeft];
    } else if (_skinStyle == RRLandscapeSkinWalnutTube && _walnutTrack) {
        UIColor *c = loading ? [UIColor colorWithRed:1.0 green:0.79 blue:0.31 alpha:1.0]
                             : [UIColor colorWithRed:0.96 green:0.91 blue:0.81 alpha:1.0];
        [_walnutTrack setText:text font:[UIFont boldSystemFontOfSize:11.0] color:c alignment:NSTextAlignmentCenter];
    } else if (_skinStyle == RRLandscapeSkinBraun && _braunTrack) {
        // Explicit deep charcoal #1E1E1C so the title stays legible on ivory.
        UIColor *c = [UIColor colorWithRed:30.0/255.0 green:30.0/255.0 blue:28.0/255.0 alpha:1.0];
        _braunTrack.hidden = NO;
        [_braunTrack setText:text font:[UIFont boldSystemFontOfSize:12.0] color:c alignment:NSTextAlignmentLeft];
    } else if (_skinStyle == RRLandscapeSkinShortwave && _swTrack) {
        UIColor *c = [UIColor colorWithRed:0.086 green:0.133 blue:0.071 alpha:1.0];
        [_swTrack setText:text font:[RRTheme monoFontOfSize:10.5 bold:YES] color:c alignment:NSTextAlignmentLeft];
    }
}

- (void)refreshUI {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    NSString *topTitle = st.name.length > 0 ? st.name : @"RetroRadio";
    NSString *topMeta = st ? [NSString stringWithFormat:@"· %@", [st qualitySummary]] : @"· 待机";
    [self layoutTopBarWithTitle:topTitle metaText:topMeta];
    NSInteger ledState = 3;
    if ([e isLoading]) ledState = 1;
    else if ([e isLivePlaying]) ledState = 0;
    else if (e.state == RRAudioStateFailed) ledState = 2;
    _topLedView.image = [RRTheme ledImageForState:ledState];

    [self refreshActivePlayState];
    [self refreshActiveControls];
    [self refreshActiveTrack];
    [self refreshActiveArtwork];
    [self refreshTelemetry];
    [self syncTunerPointers];

    if (_skinStyle == RRLandscapeSkinShortwave) {
        [self refreshShortwaveMKeyBindings];
        [self updateSevenSegmentDisplay];
    }
    if (_marantzCoverOverlay && !_marantzCoverOverlay.hidden) {
        [self updateMarantzCoverOverlayContent];
    }

    BOOL live = [e isLivePlaying];
    BOOL loading = [e isLoading];
    if (_vuBgView) {
        if (!_vuGlowPlayingImage) {
            _vuGlowPlayingImage = [RRLandscapeSkinRenderer marantzVUGlowImagePlaying:YES];
            _vuGlowPausedImage = [RRLandscapeSkinRenderer marantzVUGlowImagePlaying:NO];
        }
        UIImage *want = live ? _vuGlowPlayingImage : _vuGlowPausedImage;
        if (_vuBgView.image != want) _vuBgView.image = want;
    }
    if (_walnutDialGlow) {
        _walnutDialGlow.alpha = loading ? 0.26 : (live ? 0.40 : 0.10);
    }
    if (_swLcdDimView) {
        _swLcdDimView.alpha = live ? 0.0 : (e.state == RRAudioStatePaused ? 0.38 : 0.16);
    }
}

- (void)layoutTopBarWithTitle:(NSString *)title metaText:(NSString *)metaText {
    if (!_topStationLabel || !_topMetaLabel) return;
    _topStationLabel.text = title.length > 0 ? title : @"RetroRadio";
    _topMetaLabel.text = metaText ?: @"· 待机";
    const CGFloat x0 = 20.0;
    const CGFloat groupX = 242.0;
    const CGFloat rightSafety = 10.0;
    const CGFloat gap = 6.0;
    const CGFloat available = groupX - rightSafety - x0;
    const CGFloat titleMax = 128.0;
    const CGFloat metaMax = 84.0;
    UIFont *titleFont = _topStationLabel.font;
    UIFont *metaFont = _topMetaLabel.font;
    CGFloat metaNatural = ceilf([_topMetaLabel.text sizeWithFont:metaFont].width) + 2.0;
    CGFloat metaW = MAX(0.0, MIN(metaMax, metaNatural));
    CGFloat titleBudget = MIN(titleMax, available - gap - metaW);
    CGFloat fullTitleW = ceilf([_topStationLabel.text sizeWithFont:titleFont].width);
    CGFloat titleW = MIN(fullTitleW, titleBudget);
    _topStationLabel.frame = CGRectMake(x0, 4.0, titleW, 18.0);
    _topMetaLabel.frame = CGRectMake(x0 + titleW + gap, 4.0, metaW, 18.0);
}

- (void)layoutTopBarLabels {
    [self layoutTopBarWithTitle:_topStationLabel.text metaText:_topMetaLabel.text];
}

#pragma mark - Telemetry, tuning & LCD helpers

- (CGFloat)bufferFraction {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if ([e isLoading]) {
        return (e.state == RRAudioStateReconnecting) ? 0.08 : 0.25;
    }
    if (![e isLivePlaying]) return 0.15;
    NSTimeInterval ahead = [e bufferedAheadSeconds];
    if (ahead < 0) return 1.0;
    if (ahead < 0.5) return (CGFloat)(0.22 + (ahead / 0.5) * 0.30);
    return (CGFloat)MIN(1.0, 0.35 + (ahead / 3.0) * 0.65);
}

- (void)refreshTelemetry {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    double kbps = [e currentTransferKBps];
    BOOL icy = (relay.lastMetaint > 0);
    CGFloat bf = [self bufferFraction];
    BOOL live = [e isLivePlaying];
    BOOL loading = [e isLoading];
    RRStation *st = e.currentStation;

    if (_marantzRateLabel) {
        _marantzRateLabel.text = [NSString stringWithFormat:@"%.1f KB/s%@", kbps, icy ? @" · ICY" : @""];
        [_marantzBuffer updateFraction:bf color:[UIColor colorWithRed:0.22 green:0.86 blue:0.95 alpha:0.95]];
    }
    if (_walnutRateLabel) {
        _walnutRateLabel.text = [NSString stringWithFormat:@"%.1f KB/s", kbps];
        [_walnutBuffer updateFraction:bf color:[UIColor colorWithRed:0.38 green:0.84 blue:0.38 alpha:0.95]];
    }
    if (_braunTelemetryLabel) {
        if (loading) {
            _braunTelemetryLabel.text = (e.loadingStageText.length > 0) ? e.loadingStageText : @"正在建立连接…";
        } else if (live) {
            _braunTelemetryLabel.text = [NSString stringWithFormat:@"LIVE · %.1f KB/s", kbps];
        } else {
            _braunTelemetryLabel.text = [e stateDisplayText];
        }
        [_braunBuffer updateFraction:bf color:[UIColor colorWithRed:0.23 green:0.62 blue:0.32 alpha:0.95]];
    }
    if (_swRateLabel) {
        NSString *displayRate = nil;
        if (live && st && st.hls) {
            NSString *key = [st normalizedURLKey] ?: @"";
            if (![_swRateStationKey isEqualToString:key]) {
                RRLandscapeRateStateReset(&_swRateState);
                _swRateStationKey = [key copy];
            }
            double smoothed = RRLandscapeRateStateStep(&_swRateState, CFAbsoluteTimeGetCurrent(),
                                                       relay.totalBytesForwarded, st.bitrate);
            displayRate = RRLandscapeRateText(smoothed);
        } else if (st.hls && loading) {
            RRLandscapeRateStateReset(&_swRateState);
            _swRateStationKey = nil;
            displayRate = @"--.- KB/s";
        } else {
            RRLandscapeRateStateReset(&_swRateState);
            _swRateStationKey = nil;
            displayRate = [NSString stringWithFormat:@"%.1f KB/s", kbps];
        }
        _swRateLabel.text = displayRate;
        double lat = e.lastStartLatencyMs;
        NSString *latStr = @"--";
        if (lat >= 1.0) latStr = (lat >= 1000.0) ? [NSString stringWithFormat:@"%.1fs", lat / 1000.0]
                                                  : [NSString stringWithFormat:@"%.0fms", lat];
        NSTimeInterval ahead = [e bufferedAheadSeconds];
        NSString *bufStr = (ahead < 0) ? @"流畅" : [NSString stringWithFormat:@"%.1fs", ahead];
        if (loading) bufStr = @"缓冲中";
        _swLatencyLabel.text = [NSString stringWithFormat:@"延迟 %@\n缓冲 %@", latStr, bufStr];
        [_swBuffer updateFraction:bf color:[UIColor colorWithRed:0.086 green:0.133 blue:0.071 alpha:0.96]];
    }
}

- (void)updateShortwaveMKeyStates {
    if (!_mKeyStations || !_mKeyButtons || _mKeyButtons.count < 6) return;
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *cur = e.currentStation;
    NSString *curKey = cur ? [cur normalizedURLKey] : @"";
    for (NSInteger i = 0; i < 6; i++) {
        RRStation *s = (i < (NSInteger)_mKeyStations.count) ? _mKeyStations[(NSUInteger)i] : nil;
        UILabel *nl = _mKeyNameLabels[(NSUInteger)i];
        nl.text = s ? (s.name ?: @"—") : @"—";
        UIImageView *led = _mKeyLeds[(NSUInteger)i];
        BOOL lit = (s != nil && [curKey length] > 0 && [[s normalizedURLKey] isEqualToString:curKey]);
        led.hidden = !lit;
    }
}

- (void)refreshShortwaveMKeyBindings {
    if (!_mKeyButtons || [_mKeyButtons count] < 6) return;
    RRStationStore *store = [RRStationStore sharedStore];
    NSMutableArray *arr = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (RRStation *s in store.favorites) {
        NSString *k = [s normalizedURLKey];
        if ([k length] > 0 && ![seen containsObject:k]) {
            [seen addObject:k];
            [arr addObject:s];
        }
        if ([arr count] >= 6) break;
    }
    if ([arr count] < 6) {
        for (RRStation *s in store.seedStations) {
            NSString *k = [s normalizedURLKey];
            if ([k length] > 0 && ![seen containsObject:k]) {
                [seen addObject:k];
                [arr addObject:s];
            }
            if ([arr count] >= 6) break;
        }
    }
    _mKeyStations = [arr copy];
    [self updateShortwaveMKeyStates];
}

- (void)updateSevenSegmentDisplay {
    if (!_swSevenSeg) return;
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if ([e isLoading]) {
        _sevenSegmentDisplayText = @"---.--";
        _swSevenSeg.loading = YES;
        _swSevenSeg.displayText = @"---.--";
        return;
    }
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    NSInteger idx = [self currentSeedIndex];
    CGFloat progress = (seeds.count > 1 && idx != NSNotFound) ? ((CGFloat)idx / (CGFloat)(seeds.count - 1)) : 0.0f;
    CGFloat freq = 88.10f + progress * 19.80f;
    NSString *txt = [NSString stringWithFormat:@"%.2f", freq];
    _sevenSegmentDisplayText = [txt copy];
    _swSevenSeg.loading = NO;
    _swSevenSeg.displayText = txt;
}

- (NSInteger)currentSeedIndex {
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    RRStation *st = [RRAudioEngine sharedEngine].currentStation;
    if (!st || [seeds count] == 0) return NSNotFound;
    NSString *key = [st normalizedURLKey];
    for (NSUInteger i = 0; i < [seeds count]; i++) {
        if ([[((RRStation *)seeds[i]) normalizedURLKey] isEqualToString:key]) return (NSInteger)i;
    }
    return NSNotFound;
}

- (CGFloat)stationProgress {
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if ([seeds count] < 2) return 0.0f;
    NSInteger idx = [self currentSeedIndex];
    if (idx == NSNotFound) return 0.0f;
    return (CGFloat)idx / (CGFloat)([seeds count] - 1);
}

- (void)syncTunerPointers {
    CGFloat p = [self stationProgress];
    if (_marantzTunerNeedle) {
        CGFloat cx = 148.0f + p * 266.0f;
        CGRect f = _marantzTunerNeedle.frame;
        f.origin.x = cx - 5.0f;
        f.origin.y = 62.0f;
        _marantzTunerNeedle.frame = f;
    }
    if (_braunTunerPointer) {
        CGFloat cx = 254.0f + p * 180.0f;
        CGRect f = _braunTunerPointer.frame;
        f.origin.x = cx - 3.0f;
        f.origin.y = 42.0f;
        _braunTunerPointer.frame = f;
    }
    if (_walnutDialPointer) {
        CGFloat deg = 225.0f + p * 270.0f;
        _walnutDialPointer.transform = CGAffineTransformMakeRotation((CGFloat)(deg * M_PI / 180.0));
    }
}

- (void)stepStationBy:(NSInteger)delta {
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if ([seeds count] < 2 || delta == 0) return;
    NSInteger idx = [self currentSeedIndex];
    if (idx == NSNotFound) {
        idx = [RRAudioEngine sharedEngine].currentPlaylistIndex;
        if (idx < 0) idx = 0;
    }
    NSInteger target = idx + delta;
    if (target < 0) target = 0;
    if (target >= (NSInteger)[seeds count]) target = (NSInteger)[seeds count] - 1;
    if (target == idx) return;
    [[RRAudioEngine sharedEngine] playStation:seeds[(NSUInteger)target] inPlaylist:seeds];
    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
}

#pragma mark - 20 FPS CADisplayLink / live motion

- (void)onDisplayTick {
    if (!_visible) return;
    _displayTick++;
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    BOOL loading = [e isLoading];
    BOOL live = [e isLivePlaying];
    CGFloat raw = [e currentAudioEnergy];

    // RX data pulse envelope
    NSInteger cur = relay.rxPulseCount;
    if (cur > _lastRxPulseCount) {
        _rxPulse = 1.0f;
        _lastRxPulseCount = cur;
    } else {
        _rxPulse *= 0.84f;
        if (_rxPulse < 0.03f) _rxPulse = 0.0f;
    }
    if (_activeRxLedView) {
        _activeRxLedView.hidden = NO;
        CGFloat floorA = (live || loading) ? 0.18f : 0.10f;
        _activeRxLedView.alpha = MIN(1.0f, floorA + (1.0f - floorA) * _rxPulse);
    }

    // active skin audio meter (7/10 bar)
    if (_activeMeterView) {
        [_activeMeterView updateEnergy:raw loading:loading tick:_displayTick];
    }

    // Marantz physical VU needle follows the -130..-50 deg printed arc.
    if (_vuNeedleView) {
        CGFloat angle = -128.0f;
        if (loading) {
            angle = -89.0f + 34.0f * sinf((float)_displayTick * 0.23f);
        } else if (live) {
            CGFloat target = MAX(0.0f, MIN(1.0f, raw));
            if (target > _vuEnergy) _vuEnergy += (target - _vuEnergy) * 0.55f;
            else _vuEnergy += (target - _vuEnergy) * 0.12f;
            angle = -128.0f + _vuEnergy * 78.0f;
        } else {
            _vuEnergy *= 0.86f;
            angle = -128.0f + _vuEnergy * 78.0f;
        }
        angle = MAX(-128.0f, MIN(-50.0f, angle));
        _vuAngleDeg = angle;
        _vuNeedleView.transform = CGAffineTransformMakeRotation((CGFloat)((angle + 90.0) * M_PI / 180.0));
    }

    // Marantz loading ping-pong dots + glowing tuner needle breathing
    if (_marantzScanDots) {
        _marantzScanDots.scanning = loading;
        _marantzScanDots.hidden = !loading;
        if (loading) _marantzScanDots.phase = (CGFloat)fmod((double)_displayTick / 20.0, 1.0);
    }
    if (_marantzTunerNeedle) {
        _marantzTunerNeedle.alpha = loading ? (0.45f + 0.35f * (0.5f + 0.5f * sinf((float)_displayTick * 0.20f))) : 1.0f;
    }

    // Walnut vacuum-tube filament glow breathes with real audio energy
    if (_walnutTubeGlowView && !_walnutTubeGlowView.hidden) {
        CGFloat a = 0.20f + 0.80f * MAX(0.0f, MIN(1.0f, raw)) + 0.06f * sinf((float)_displayTick * 0.20f);
        _walnutTubeGlowView.alpha = MAX(0.18f, MIN(1.0f, a));
    }
    if (_walnutDialGlow) {
        if (loading) _walnutDialGlow.alpha = 0.26f + 0.05f * sinf((float)_displayTick * 0.16f);
        else if (live) _walnutDialGlow.alpha = 0.40f + 0.10f * MAX(0.0f, MIN(1.0f, raw));
        else _walnutDialGlow.alpha = 0.10f;
    }

    // Shortwave LCD loading dash blink at ~2 Hz (20 FPS / 10 frames)
    if (_swSevenSeg && loading) {
        _swSevenSeg.blinkOn = (((_displayTick / 10) % 2) == 0);
    }

    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (now - _lastTelemetryAt >= 0.45) {
        _lastTelemetryAt = now;
        [self refreshTelemetry];
    }
}

#pragma mark - Gestures

- (void)onMarantzTunerPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:_chassisView];
    CGFloat progress = (p.x - 148.0f) / 266.0f;
    if (progress < 0.0f) progress = 0.0f;
    if (progress > 1.0f) progress = 1.0f;
    if (_marantzTunerNeedle) {
        CGRect f = _marantzTunerNeedle.frame;
        f.origin.x = 148.0f + progress * 266.0f - 5.0f;
        f.origin.y = 62.0f;
        _marantzTunerNeedle.frame = f;
    }
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if (g.state == UIGestureRecognizerStateBegan) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    } else if (g.state == UIGestureRecognizerStateEnded && [seeds count] > 1) {
        NSUInteger idx = (NSUInteger)lround(progress * (double)([seeds count] - 1));
        if (idx >= [seeds count]) idx = [seeds count] - 1;
        [[RRAudioEngine sharedEngine] playStation:seeds[idx] inPlaylist:seeds];
    }
}

- (void)onMarantzGyroPan:(UIPanGestureRecognizer *)g {
    if (g.state == UIGestureRecognizerStateBegan) {
        _gyroAccum = 0.0f;
        _gyroLastStep = 0;
    } else if (g.state == UIGestureRecognizerStateChanged) {
        _gyroAccum += [g translationInView:_chassisView].x;
        [g setTranslation:CGPointZero inView:_chassisView];
        NSInteger step = (NSInteger)(_gyroAccum / 24.0f);
        if (step != _gyroLastStep) {
            NSInteger diff = step - _gyroLastStep;
            _gyroLastStep = step;
            [self stepStationBy:diff];
        }
    }
}

- (void)onWalnutDialPan:(UIPanGestureRecognizer *)g {
    CGFloat cx = 287.0f + 68.0f, cy = 24.0f + 68.0f;
    CGPoint p = [g locationInView:_chassisView];
    CGFloat ang = (CGFloat)(atan2((double)(p.y - cy), (double)(p.x - cx)) * 180.0 / M_PI);
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if (g.state == UIGestureRecognizerStateBegan) {
        _lastAngle = ang;
        _dialAccum = 0.0f;
        _lastStep = 0;
        NSInteger cur = [self currentSeedIndex];
        _dragStartIndex = (cur == NSNotFound) ? 0 : cur;
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    } else if (g.state == UIGestureRecognizerStateChanged && [seeds count] > 1) {
        CGFloat d = ang - _lastAngle;
        while (d > 180.0f) d -= 360.0f;
        while (d < -180.0f) d += 360.0f;
        _lastAngle = ang;
        _dialAccum += d;
        NSInteger step = (NSInteger)(_dialAccum / 24.0f);
        if (step != _lastStep) {
            _lastStep = step;
            NSInteger target = _dragStartIndex + step;
            if (target < 0) target = 0;
            if (target >= (NSInteger)[seeds count]) target = (NSInteger)[seeds count] - 1;
            RRStation *want = seeds[(NSUInteger)target];
            RRStation *cur = [RRAudioEngine sharedEngine].currentStation;
            if (!cur || ![[cur normalizedURLKey] isEqualToString:[want normalizedURLKey]]) {
                [[RRAudioEngine sharedEngine] playStation:want inPlaylist:seeds];
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
            }
        }
    }
}

- (void)onBraunTunerPan:(UIPanGestureRecognizer *)g {
    CGPoint p = [g locationInView:_chassisView];
    CGFloat progress = (p.x - 254.0f) / 180.0f;
    if (progress < 0.0f) progress = 0.0f;
    if (progress > 1.0f) progress = 1.0f;
    if (_braunTunerPointer) {
        CGRect f = _braunTunerPointer.frame;
        f.origin.x = 254.0f + progress * 180.0f - 3.0f;
        f.origin.y = 42.0f;
        _braunTunerPointer.frame = f;
    }
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if (g.state == UIGestureRecognizerStateBegan) {
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    } else if (g.state == UIGestureRecognizerStateEnded && [seeds count] > 1) {
        NSUInteger idx = (NSUInteger)lround(progress * (double)([seeds count] - 1));
        if (idx >= [seeds count]) idx = [seeds count] - 1;
        [[RRAudioEngine sharedEngine] playStation:seeds[idx] inPlaylist:seeds];
    }
}

- (void)onBraunDiscPan:(UIPanGestureRecognizer *)g {
    CGFloat cx = 350.0f + 46.0f, cy = 106.0f + 46.0f;
    CGPoint p = [g locationInView:_chassisView];
    CGFloat ang = (CGFloat)(atan2((double)(p.y - cy), (double)(p.x - cx)) * 180.0 / M_PI);
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if (g.state == UIGestureRecognizerStateBegan) {
        _lastAngle = ang;
        _dialAccum = 0.0f;
        _lastStep = 0;
        NSInteger cur = [self currentSeedIndex];
        _dragStartIndex = (cur == NSNotFound) ? 0 : cur;
    } else if (g.state == UIGestureRecognizerStateChanged && [seeds count] > 1) {
        CGFloat d = ang - _lastAngle;
        while (d > 180.0f) d -= 360.0f;
        while (d < -180.0f) d += 360.0f;
        _lastAngle = ang;
        _dialAccum += d;
        NSInteger step = (NSInteger)(_dialAccum / 26.0f);
        if (step != _lastStep) {
            _lastStep = step;
            NSInteger target = _dragStartIndex + step;
            if (target < 0) target = 0;
            if (target >= (NSInteger)[seeds count]) target = (NSInteger)[seeds count] - 1;
            RRStation *want = seeds[(NSUInteger)target];
            RRStation *cur = [RRAudioEngine sharedEngine].currentStation;
            if (!cur || ![[cur normalizedURLKey] isEqualToString:[want normalizedURLKey]]) {
                [[RRAudioEngine sharedEngine] playStation:want inPlaylist:seeds];
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
            }
        }
    }
}

- (void)onShortwaveJogPan:(UIPanGestureRecognizer *)g {
    CGFloat cx = 366.0f + 41.0f, cy = 170.0f + 41.0f;
    CGPoint p = [g locationInView:_chassisView];
    CGFloat ang = (CGFloat)(atan2((double)(p.y - cy), (double)(p.x - cx)) * 180.0 / M_PI);
    NSArray *seeds = [RRAudioEngine sharedEngine].activeTuningPlaylist;
    if (g.state == UIGestureRecognizerStateBegan) {
        _lastAngle = ang;
        _dialAccum = 0.0f;
        _lastStep = 0;
        NSInteger cur = [self currentSeedIndex];
        _dragStartIndex = (cur == NSNotFound) ? 0 : cur;
    } else if (g.state == UIGestureRecognizerStateChanged && [seeds count] > 1) {
        CGFloat d = ang - _lastAngle;
        while (d > 180.0f) d -= 360.0f;
        while (d < -180.0f) d += 360.0f;
        _lastAngle = ang;
        _dialAccum += d;
        NSInteger step = (NSInteger)(_dialAccum / 24.0f);
        if (step != _lastStep) {
            _lastStep = step;
            NSInteger target = _dragStartIndex + step;
            if (target < 0) target = 0;
            if (target >= (NSInteger)[seeds count]) target = (NSInteger)[seeds count] - 1;
            RRStation *want = seeds[(NSUInteger)target];
            RRStation *cur = [RRAudioEngine sharedEngine].currentStation;
            if (!cur || ![[cur normalizedURLKey] isEqualToString:[want normalizedURLKey]]) {
                [[RRAudioEngine sharedEngine] playStation:want inPlaylist:seeds];
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
            }
        }
    }
}

#pragma mark - Actions

- (void)onExitButton { [self exitLandscape]; }

- (void)onPlayTap {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if ([e isLoading]) [e pause];
    else [e togglePlayPause];
}

- (void)onPrevTap { [[RRAudioEngine sharedEngine] playPrevious]; }
- (void)onNextTap { [[RRAudioEngine sharedEngine] playNext]; }

- (void)onFavTap {
    RRStation *st = [RRAudioEngine sharedEngine].currentStation;
    if (st) [[RRStationStore sharedStore] toggleFavorite:st];
}

- (void)onTimerTap {
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"定时停播"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:@"关闭定时"
                                              otherButtonTitles:@"15 分钟", @"30 分钟", @"45 分钟", @"60 分钟", nil];
    [sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    (void)actionSheet;
    if (buttonIndex == 0) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:0];
    else if (buttonIndex == 1) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:15];
    else if (buttonIndex == 2) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:30];
    else if (buttonIndex == 3) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:45];
    else if (buttonIndex == 4) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:60];
    [self refreshUI];
}

- (void)onInfoTap {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    RRStreamRelay *r = [RRStreamRelay sharedRelay];
    NSString *msg = [NSString stringWithFormat:
        @"电台: %@\n协议: %@\n码率: %@\nICY 间隔: %ld\n起播延迟: %.0f ms\n已转发: %.1f KB\n封面: %@\n地址: %@",
        st.name ?: @"-",
        st.hls ? @"HLS (.m3u8)" : ([st.streamURL hasPrefix:@"https://"] ? @"HTTPS TLS 1.2+" : @"HTTP/ICY"),
        [st qualitySummary],
        (long)r.lastMetaint,
        e.lastStartLatencyMs,
        (double)r.totalBytesForwarded / 1024.0,
        [self engineArtworkSourceLabel],
        st.streamURL ?: @"-"];
    UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"流信息" message:msg delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
    [av show];
}

- (void)onMarantzCoverTap { [self toggleMarantzCoverOverlay]; }
- (void)onMarantzCoverOverlayTap:(UITapGestureRecognizer *)g { (void)g; [self toggleMarantzCoverOverlay]; }

- (void)toggleMarantzCoverOverlay {
    if (!_marantzCoverOverlay) return;
    _marantzCoverShown = !_marantzCoverShown;
    if (_marantzCoverShown) {
        [self updateMarantzCoverOverlayContent];
        _marantzCoverOverlay.hidden = NO;
        _marantzCoverOverlay.alpha = 0.0;
        [_chassisView bringSubviewToFront:_marantzCoverOverlay];
        [UIView transitionWithView:_marantzCoverOverlay duration:0.45
                            options:(UIViewAnimationOptionTransitionFlipFromLeft | UIViewAnimationOptionCurveEaseInOut)
                         animations:^{
                             self->_marantzCoverOverlay.alpha = 1.0;
                         } completion:nil];
    } else {
        [UIView transitionWithView:_marantzCoverOverlay duration:0.35
                            options:(UIViewAnimationOptionTransitionFlipFromRight | UIViewAnimationOptionCurveEaseInOut)
                         animations:^{
                             self->_marantzCoverOverlay.alpha = 0.0;
                         } completion:^(BOOL finished) {
                             (void)finished;
                             self->_marantzCoverOverlay.hidden = YES;
                             self->_marantzCoverOverlay.alpha = 1.0;
                         }];
    }
    [[RRLogger sharedLogger] logFormat:@"LANDSCAPE marantz cover overlay=%@", _marantzCoverShown ? @"shown" : @"hidden"];
}

- (void)toggleWalnutWindowMode {
    if (!_walnutContentImageView) return;
    _walnutUserToggled = YES;
    _walnutShowTube = !_walnutShowTube;
    __weak RRLandscapeRadioViewController *weakSelf = self;
    [UIView transitionWithView:_walnutContentImageView duration:0.35
                        options:(UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionCurveEaseInOut)
                     animations:^{
                         RRLandscapeRadioViewController *ss = weakSelf;
                         if (ss) [ss applyWalnutWindowContent];
                     } completion:nil];
    [[RRLogger sharedLogger] logFormat:@"LANDSCAPE walnut window mode=%@ source=%@",
        _walnutShowTube ? @"tube" : @"cover", [self engineArtworkSourceLabel]];
}

- (void)toggleCoverPreview {
    if (!_coverPreviewView) return;
    if (!_coverPreviewView.hidden) {
        [self dismissCoverPreview];
        return;
    }
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;
    _previewImageView.image = [self bakedCurrentArtworkSize:236.0 radius:6.0];
    _previewTitleLabel.text = ([e.currentStreamTitle length] > 0) ? e.currentStreamTitle : (st.name ?: @"RetroRadio");
    _coverPreviewView.hidden = NO;
    [self.view bringSubviewToFront:_coverPreviewView];
}

- (void)dismissCoverPreview {
    if (_coverPreviewView) _coverPreviewView.hidden = YES;
}

- (void)onCoverPreviewTap:(UITapGestureRecognizer *)g {
    (void)g;
    [self dismissCoverPreview];
}

- (void)onMKeyTap:(UIButton *)sender {
    [self triggerMKey:sender.tag - 890];
}

- (void)triggerMKey:(NSInteger)index {
    if (!_mKeyStations || index < 0 || index >= (NSInteger)[_mKeyStations count]) return;
    RRStation *st = _mKeyStations[(NSUInteger)index];
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    NSArray *active = e.activeTuningPlaylist;
    NSString *key = [st normalizedURLKey];
    BOOL inActive = NO;
    for (RRStation *cand in active) {
        if ([[cand normalizedURLKey] isEqualToString:key]) {
            inActive = YES;
            break;
        }
    }
    if (inActive && [active count] > 0) {
        [e playStation:st inPlaylist:active];
    } else {
        [e playStation:st inPlaylist:_mKeyStations];
    }
    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
    [[RRLogger sharedLogger] logFormat:@"LANDSCAPE M%ld -> %@ (keepBand=%d)", (long)(index + 1), st.name ?: @"-", inActive ? 1 : 0];
}

#pragma mark - Public state getters

- (NSInteger)currentSkinStyle { return _skinStyle; }
- (BOOL)isDisplayLinkActive { return (_displayLink != nil && !_displayLink.paused); }
- (BOOL)isLoadingSpinnerVisible { return (_activePlaySpinner != nil && !_activePlaySpinner.hidden && [_activePlaySpinner isAnimating]); }
- (BOOL)skinImageIsRendered { return (_skinImageView != nil && _skinImageView.image != nil); }
- (UIView *)chassisView { return _chassisView; }
- (UIView *)topBarView { return _topBarView; }
- (MPVolumeView *)volumeView { return _volumeView; }
- (CGFloat)vuNeedleAngleDegrees { return _vuAngleDeg; }
- (CGFloat)activeMeterPeak { return _activeMeterView ? _activeMeterView.maxBarLevel : 0.0f; }
- (NSString *)sevenSegmentDisplayText { return _sevenSegmentDisplayText ?: @""; }
- (NSString *)shortwaveRateText { return _swRateLabel.text ?: @""; }
- (CGFloat)rxPulseIntensity { return _rxPulse; }
- (NSArray *)mKeyStations { return _mKeyStations ?: @[]; }
- (BOOL)isWalnutShowingCover { return !_walnutShowTube; }
- (BOOL)isCoverPreviewVisible { return (_coverPreviewView != nil && !_coverPreviewView.hidden); }
- (NSString *)walnutArtworkSourceLabel { return [self engineArtworkSourceLabel]; }

@end
