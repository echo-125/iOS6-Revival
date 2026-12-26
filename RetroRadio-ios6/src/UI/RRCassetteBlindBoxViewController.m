#import "RRCassetteBlindBoxViewController.h"
#import "RRWaveMapViewController.h"
#import "RRTheme.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRPreferences.h"
#import "RRAudioEngine.h"
#import "RRImageCache.h"
#import "RRLogger.h"
#import <QuartzCore/QuartzCore.h>
#include <stdlib.h>

static const CGFloat kRRCassetteW = 240.0;
static const CGFloat kRRCassetteH = 214.0;
static const CGFloat kRRCassetteGap = 12.0;
static const CGFloat kRRCassetteStep = 252.0; // 240 + 12
static const CGFloat kRRMaxPoolCards = 5;

#pragma mark - Reusable Cassette Card View

@interface RRCassetteCardView : UIView {
    UIImageView *_shellView;
    UILabel *_moodTagLabel;
    UILabel *_metaTagLabel;
    UIImageView *_artView;
    UIImageView *_glassView;
    UIImageView *_reelLeft;
    UIImageView *_reelRight;
    UILabel *_nameLabel;
    UILabel *_subLabel;
    UIButton *_listenBtn;
    NSString *_boundUUID;
    NSString *_boundFavURL;
}
@property (nonatomic, assign) NSInteger cardIndex;
@property (nonatomic, strong) RRStation *station;
@property (nonatomic, copy) void (^onListenTap)(RRCassetteCardView *card);

- (void)configureWithStation:(RRStation *)station
                       index:(NSInteger)index
                   moodTitle:(NSString *)moodTitle
                 accentColor:(UIColor *)accent
                     moodKey:(NSString *)moodKey
                   isPlaying:(BOOL)playing
                   isLoading:(BOOL)loading;
- (void)setReelAngle:(CGFloat)angle;
@end

@implementation RRCassetteCardView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        _shellView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kRRCassetteW, kRRCassetteH)];
        [self addSubview:_shellView];

        _moodTagLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 5, 108, 18)];
        _moodTagLabel.backgroundColor = [UIColor clearColor];
        _moodTagLabel.font = [UIFont boldSystemFontOfSize:10.5];
        _moodTagLabel.textColor = [UIColor colorWithRed:0.12 green:0.08 blue:0.03 alpha:0.95];
        [self addSubview:_moodTagLabel];

        _metaTagLabel = [[UILabel alloc] initWithFrame:CGRectMake(120, 5, 104, 18)];
        _metaTagLabel.backgroundColor = [UIColor clearColor];
        _metaTagLabel.font = [UIFont boldSystemFontOfSize:9.5];
        _metaTagLabel.textAlignment = NSTextAlignmentRight;
        _metaTagLabel.textColor = [UIColor colorWithRed:0.12 green:0.08 blue:0.03 alpha:0.88];
        [self addSubview:_metaTagLabel];

        // 76x76 pre-baked glossy station artwork / album cover
        _artView = [[UIImageView alloc] initWithFrame:CGRectMake(14, 38, 76, 76)];
        _artView.backgroundColor = [UIColor clearColor];
        _artView.contentMode = UIViewContentModeScaleToFill;
        [self addSubview:_artView];

        _glassView = [[UIImageView alloc] initWithFrame:CGRectMake(14, 38, 76, 76)];
        _glassView.image = [RRTheme coverGlassOverlayOfSize:76.0];
        _glassView.backgroundColor = [UIColor clearColor];
        [self addSubview:_glassView];

        // Dual rotating cassette hubs inside recessed right window (100,42,126,68)
        UIImage *reelImg = [RRTheme cassetteReelImageOfSize:38.0];
        _reelLeft = [[UIImageView alloc] initWithFrame:CGRectMake(114, 57, 38, 38)];
        _reelLeft.image = reelImg;
        [self addSubview:_reelLeft];

        _reelRight = [[UIImageView alloc] initWithFrame:CGRectMake(174, 57, 38, 38)];
        _reelRight.image = reelImg;
        [self addSubview:_reelRight];

        _nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 120, 212, 34)];
        _nameLabel.backgroundColor = [UIColor clearColor];
        _nameLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _nameLabel.textColor = [UIColor whiteColor];
        _nameLabel.numberOfLines = 2;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_nameLabel];

        _subLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 154, 212, 16)];
        _subLabel.backgroundColor = [UIColor clearColor];
        _subLabel.font = [UIFont systemFontOfSize:10.5];
        _subLabel.textColor = [UIColor colorWithRed:0.74 green:0.78 blue:0.84 alpha:0.92];
        _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subLabel];

        _listenBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _listenBtn.frame = CGRectMake(14, 174, 212, 28);
        _listenBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
        [_listenBtn addTarget:self action:@selector(onTapListen) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_listenBtn];
    }
    return self;
}

- (void)onTapListen {
    if (self.onListenTap) self.onListenTap(self);
}

- (void)setReelAngle:(CGFloat)angle {
    CGAffineTransform t = CGAffineTransformMakeRotation(angle);
    _reelLeft.transform = t;
    _reelRight.transform = t;
}

- (void)configureWithStation:(RRStation *)station
                       index:(NSInteger)index
                   moodTitle:(NSString *)moodTitle
                 accentColor:(UIColor *)accent
                     moodKey:(NSString *)moodKey
                   isPlaying:(BOOL)playing
                   isLoading:(BOOL)loading {
    self.cardIndex = index;
    self.station = station;
    _shellView.image = [RRTheme cassetteShellImageOfSize:CGSizeMake(kRRCassetteW, kRRCassetteH)
                                             accentColor:accent
                                                 moodKey:moodKey];
    _moodTagLabel.text = moodTitle ?: @"磁带";
    NSString *loc = ([station.province length] > 0) ? station.province : ([station.country length] > 0 ? station.country : station.countryCode);
    _metaTagLabel.text = [NSString stringWithFormat:@"%@ · %@", loc ?: @"", [station qualitySummary]];
    _nameLabel.text = station.name ?: @"未命名电台";

    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    if (playing) {
        NSString *track = ([e.currentStreamTitle length] > 0) ? e.currentStreamTitle : @"正在直播，磁带匀速运转中";
        _subLabel.text = track;
        [_listenBtn setBackgroundImage:[RRTheme mapPillImageSelected:YES size:CGSizeMake(212, 28)] forState:UIControlStateNormal];
        [_listenBtn setTitle:@"● 正在直播" forState:UIControlStateNormal];
        [_listenBtn setTitleColor:[UIColor colorWithRed:0.20 green:0.12 blue:0.02 alpha:1.0] forState:UIControlStateNormal];
    } else if (loading) {
        _subLabel.text = e.loadingStageText ?: @"正在建立连接…";
        [_listenBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:NO size:CGSizeMake(212, 28)] forState:UIControlStateNormal];
        [_listenBtn setTitle:@"正在缓冲…" forState:UIControlStateNormal];
        [_listenBtn setTitleColor:[UIColor colorWithRed:1.0 green:0.82 blue:0.38 alpha:1.0] forState:UIControlStateNormal];
    } else {
        _subLabel.text = ([station.tags length] > 0) ? station.tags : @"轻触下方按钮立即收听";
        [_listenBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:NO size:CGSizeMake(212, 28)] forState:UIControlStateNormal];
        [_listenBtn setTitle:@"立即收听" forState:UIControlStateNormal];
        [_listenBtn setTitleColor:[UIColor colorWithWhite:0.95 alpha:1.0] forState:UIControlStateNormal];
    }

    NSString *uuid = station.stationUUID ?: [station normalizedURLKey];
    NSString *fav = station.faviconURL ?: @"";
    if (![_boundUUID isEqualToString:uuid] || ![_boundFavURL isEqualToString:fav]) {
        _boundUUID = [uuid copy];
        _boundFavURL = [fav copy];
        _artView.image = [RRTheme stationPlaceholderBadgeForKey:station.name ?: @"R" size:76.0];
        if ([fav length] > 0) {
            __weak RRCassetteCardView *weakSelf = self;
            [[RRImageCache sharedCache] loadIconForURL:fav size:76.0 completion:^(UIImage *img, NSString *urlStr) {
                RRCassetteCardView *ss = weakSelf;
                if (ss && img && [ss->_boundUUID isEqualToString:uuid] && [ss->_boundFavURL isEqualToString:urlStr]) {
                    ss->_artView.image = img;
                }
            }];
        }
    }
}

@end

#pragma mark - RRCassetteBlindBoxViewController

@interface RRCassetteBlindBoxViewController () <UIScrollViewDelegate, UIActionSheetDelegate, UIPickerViewDataSource, UIPickerViewDelegate> {
    UIScrollView *_moodScroll;
    NSMutableArray *_moodBtns;
    UIScrollView *_cardScroll;
    NSMutableDictionary *_visibleCards; // @(index) -> RRCassetteCardView
    NSMutableArray *_reusePool;

    UIButton *_drawBtn;
    UIButton *_hometownBtn;
    UILabel *_indexLabel;

    NSArray *_scenes;
    NSInteger _activeScene;
    NSArray *_stations;
    NSInteger _currentIndex;
    CGFloat _miniInset;

    CADisplayLink *_displayLink;
    CGFloat _reelAngle;
    BOOL _visible;
    BOOL _appActive;

    // 1.0s smooth blind-box spin animation
    CADisplayLink *_spinLink;
    BOOL _spinningDraw;
    CFAbsoluteTime _spinStart;
    CGFloat _spinFromX;
    CGFloat _spinToX;
    NSInteger _spinTargetIdx;

    UIActionSheet *_pickerSheet;
    NSArray *_pickerProvinces;
}
@end

@implementation RRCassetteBlindBoxViewController

- (NSInteger)activeSceneIndex { return _activeScene; }
- (NSInteger)cardPoolCount { return (NSInteger)([_visibleCards count] + [_reusePool count]); }
- (NSInteger)currentCardIndex { return _currentIndex; }
- (NSUInteger)cardStationCount { return [_stations count]; }
- (BOOL)isReelAnimating { return (_displayLink != nil && !_displayLink.paused); }
- (BOOL)isSpinningDraw { return _spinningDraw; }

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"盲盒";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"盲盒" image:[RRTheme tabIconNamed:@"blindbox"] tag:1];
        _scenes = @[
            @{@"title": @"随机盲盒", @"key": @"random",   @"color": [UIColor colorWithRed:0.92 green:0.68 blue:0.24 alpha:1.0]},
            @{@"title": @"此刻精选", @"key": @"featured", @"color": [UIColor colorWithRed:0.32 green:0.66 blue:0.90 alpha:1.0]},
            @{@"title": @"家乡风物", @"key": @"hometown", @"color": [UIColor colorWithRed:0.90 green:0.52 blue:0.26 alpha:1.0]},
            @{@"title": @"深夜爵士", @"key": @"jazz",     @"color": [UIColor colorWithRed:0.78 green:0.58 blue:0.24 alpha:1.0]},
            @{@"title": @"跨国漫游", @"key": @"global",   @"color": [UIColor colorWithRed:0.30 green:0.72 blue:0.64 alpha:1.0]},
            @{@"title": @"交通新闻", @"key": @"news",     @"color": [UIColor colorWithRed:0.34 green:0.74 blue:0.46 alpha:1.0]},
        ];
        _moodBtns = [NSMutableArray array];
        _visibleCards = [NSMutableDictionary dictionary];
        _reusePool = [NSMutableArray array];
        _stations = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    _appActive = ([UIApplication sharedApplication].applicationState == UIApplicationStateActive);
    self.navigationItem.title = @"卡带盲盒";
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.view.backgroundColor = [UIColor colorWithRed:0.09 green:0.10 blue:0.13 alpha:1.0];

    [self buildMoodBar];
    [self buildCardWall];
    [self buildBottomControls];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineStationDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineMetadataDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(purgeForImmersiveLandscape) name:RRDidEnterImmersiveLandscapeNotification object:nil];
    [nc addObserver:self selector:@selector(onAppResignActive) name:UIApplicationWillResignActiveNotification object:nil];
    [nc addObserver:self selector:@selector(onAppBecomeActive) name:UIApplicationDidBecomeActiveNotification object:nil];

    [self selectSceneIndex:0];
}

- (void)dealloc {
    [self stopDisplayLink];
    [self stopSpinLink];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _visible = YES;
    _appActive = ([UIApplication sharedApplication].applicationState == UIApplicationStateActive);
    [self layoutVisibleCards];
    [self updateReelDisplayLinkState];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    [self stopDisplayLink];
    [self stopSpinLink];
}

- (void)onAppResignActive {
    _appActive = NO;
    [self stopDisplayLink];
}

- (void)onAppBecomeActive {
    _appActive = YES;
    if (_visible) [self updateReelDisplayLinkState];
}

- (void)purgeForImmersiveLandscape {
    [self stopDisplayLink];
    [self stopSpinLink];
    for (NSNumber *k in _visibleCards) {
        RRCassetteCardView *card = _visibleCards[k];
        [card removeFromSuperview];
    }
    [_visibleCards removeAllObjects];
    [_reusePool removeAllObjects];
    [RRTheme purgeM2TransientCaches];
    [[RRLogger sharedLogger] logLine:@"BlindBox purged cassette pool for immersive landscape"];
}

- (void)setMiniPlayerInset:(CGFloat)bottomInset {
    _miniInset = bottomInset;
    if (![self isViewLoaded]) return;
    CGFloat vh = self.view.bounds.size.height;
    if (vh < 200.0) vh = 367.0;
    CGFloat bottomY = vh - _miniInset - 53.0;
    if (bottomY < 268.0) bottomY = 268.0;
    _drawBtn.frame = CGRectMake(_drawBtn.frame.origin.x, bottomY, _drawBtn.frame.size.width, 44.0);
    _hometownBtn.frame = CGRectMake(_hometownBtn.frame.origin.x, bottomY, _hometownBtn.frame.size.width, 44.0);
}

#pragma mark - UI Construction (321 pt net budget)

- (void)buildMoodBar {
    _moodScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 4, 320, 32)];
    _moodScroll.showsHorizontalScrollIndicator = NO;
    _moodScroll.backgroundColor = [UIColor clearColor];
    CGFloat x = 10.0;
    for (NSUInteger i = 0; i < [_scenes count]; i++) {
        NSString *title = _scenes[i][@"title"];
        CGFloat w = 68.0;
        UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
        btn.frame = CGRectMake(x, 4, w, 24);
        btn.tag = (NSInteger)i;
        btn.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
        [btn setTitle:title forState:UIControlStateNormal];
        [btn addTarget:self action:@selector(onMoodTap:) forControlEvents:UIControlEventTouchUpInside];
        [_moodScroll addSubview:btn];
        [_moodBtns addObject:btn];
        x += w + 6.0;
    }
    _moodScroll.contentSize = CGSizeMake(x + 4.0, 32);
    [self.view addSubview:_moodScroll];
}

- (void)buildCardWall {
    _cardScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 36, 320, 218)];
    _cardScroll.delegate = self;
    _cardScroll.showsHorizontalScrollIndicator = NO;
    _cardScroll.decelerationRate = UIScrollViewDecelerationRateFast;
    _cardScroll.backgroundColor = [UIColor clearColor];
    CGFloat sidePad = (320.0 - kRRCassetteW) * 0.5; // 40pt so neighbors peek cleanly
    _cardScroll.contentInset = UIEdgeInsetsMake(0, sidePad, 0, sidePad);
    [self.view addSubview:_cardScroll];
}

- (void)buildBottomControls {
    _indexLabel = [[UILabel alloc] initWithFrame:CGRectMake(244, 253, 62, 13)];
    _indexLabel.backgroundColor = [UIColor clearColor];
    _indexLabel.font = [RRTheme monoFontOfSize:9.5 bold:YES];
    _indexLabel.textAlignment = NSTextAlignmentRight;
    _indexLabel.textColor = [UIColor colorWithRed:0.78 green:0.82 blue:0.88 alpha:0.82];
    [self.view addSubview:_indexLabel];

    _drawBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _drawBtn.frame = CGRectMake(16, 268, 288, 44);
    [_drawBtn setBackgroundImage:[RRTheme amberButtonImageOfSize:CGSizeMake(288, 44) highlighted:NO] forState:UIControlStateNormal];
    [_drawBtn setBackgroundImage:[RRTheme amberButtonImageOfSize:CGSizeMake(288, 44) highlighted:YES] forState:UIControlStateHighlighted];
    [_drawBtn setImage:[RRTheme diceIconImageOfSize:18.0 dark:YES] forState:UIControlStateNormal];
    [_drawBtn setTitle:@"  抽一盘磁带" forState:UIControlStateNormal];
    [_drawBtn setTitleColor:[UIColor colorWithRed:0.20 green:0.12 blue:0.02 alpha:1.0] forState:UIControlStateNormal];
    _drawBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.5];
    [_drawBtn addTarget:self action:@selector(drawRandomCassette) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_drawBtn];

    _hometownBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    _hometownBtn.frame = CGRectMake(200, 268, 104, 44);
    [_hometownBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:NO size:CGSizeMake(104, 44)] forState:UIControlStateNormal];
    [_hometownBtn setBackgroundImage:[RRTheme brushedCapsuleButtonHighlighted:YES size:CGSizeMake(104, 44)] forState:UIControlStateHighlighted];
    [_hometownBtn setTitleColor:[UIColor colorWithWhite:0.92 alpha:1.0] forState:UIControlStateNormal];
    _hometownBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
    _hometownBtn.titleLabel.numberOfLines = 2;
    _hometownBtn.titleLabel.textAlignment = NSTextAlignmentCenter;
    [_hometownBtn addTarget:self action:@selector(onPickHometown) forControlEvents:UIControlEventTouchUpInside];
    _hometownBtn.hidden = YES;
    [self.view addSubview:_hometownBtn];
}

- (void)onMoodTap:(UIButton *)btn {
    [self selectSceneIndex:btn.tag];
}

- (void)updateBottomChromeForScene {
    BOOL isHome = (_activeScene == 2);
    if (isHome) {
        NSString *hp = [RRPreferences sharedPreferences].hometownProvince ?: @"北京";
        _drawBtn.frame = CGRectMake(16, _drawBtn.frame.origin.y, 176, 44);
        [_drawBtn setBackgroundImage:[RRTheme amberButtonImageOfSize:CGSizeMake(176, 44) highlighted:NO] forState:UIControlStateNormal];
        [_drawBtn setBackgroundImage:[RRTheme amberButtonImageOfSize:CGSizeMake(176, 44) highlighted:YES] forState:UIControlStateHighlighted];
        [_drawBtn setTitle:@" 抽一台家乡台" forState:UIControlStateNormal];
        _drawBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        [_hometownBtn setTitle:[NSString stringWithFormat:@"切换家乡\n(%@) ›", hp] forState:UIControlStateNormal];
        _hometownBtn.hidden = NO;
    } else {
        _drawBtn.frame = CGRectMake(16, _drawBtn.frame.origin.y, 288, 44);
        [_drawBtn setBackgroundImage:[RRTheme amberButtonImageOfSize:CGSizeMake(288, 44) highlighted:NO] forState:UIControlStateNormal];
        [_drawBtn setBackgroundImage:[RRTheme amberButtonImageOfSize:CGSizeMake(288, 44) highlighted:YES] forState:UIControlStateHighlighted];
        [_drawBtn setTitle:@"  抽一盘磁带" forState:UIControlStateNormal];
        _drawBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.5];
        _hometownBtn.hidden = YES;
    }
}

#pragma mark - Scene Loading

- (NSArray *)buildStationsForScene:(NSInteger)idx {
    RRStationStore *store = [RRStationStore sharedStore];
    NSMutableArray *list = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];

    void (^addOne)(RRStation *) = ^(RRStation *s) {
        if (!s || [s.streamURL length] == 0) return;
        NSString *k = [s normalizedURLKey];
        if ([seen containsObject:k]) return;
        [seen addObject:k];
        [list addObject:s];
    };

    if (idx == 0) {
        // 随机盲盒: mix fast seeds + national + sampled provinces
        for (RRStation *s in store.seedStations) {
            if (!s.hls) addOne(s);
            if ([list count] >= 10) break;
        }
        for (RRStation *s in store.nationalStations) {
            addOne(s);
            if ([list count] >= 18) break;
        }
        NSArray *provs = @[@"广东", @"上海", @"北京", @"四川", @"浙江", @"江苏", @"香港", @"台湾"];
        for (NSString *p in provs) {
            NSArray *ps = [store stationsForProvince:p];
            if ([ps count] > 0) addOne(ps[0]);
            if ([list count] >= 26) break;
        }
        // Deterministic-free shuffle
        for (NSUInteger i = [list count]; i > 1; i--) {
            NSUInteger j = arc4random() % (uint32_t)i;
            [list exchangeObjectAtIndex:(i - 1) withObjectAtIndex:j];
        }
    } else if (idx == 1) {
        // 此刻精选: prioritize rock-solid fast non-HLS & ngcdn/myalicdn national stations (skip 401 auth-gated hosts)
        for (RRStation *s in store.seedStations) {
            NSString *low = [s.streamURL lowercaseString];
            if ([low rangeOfString:@"live.fm891.net"].location != NSNotFound) continue;
            if (!s.hls) addOne(s);
            if ([list count] >= 8) break;
        }
        for (RRStation *s in store.nationalStations) {
            NSString *low = [s.streamURL lowercaseString];
            if ([low rangeOfString:@"live.fm891.net"].location != NSNotFound) continue;
            if ([low rangeOfString:@"ngcdn"].location != NSNotFound || [low rangeOfString:@"myalicdn"].location != NSNotFound) {
                addOne(s);
            }
        }
        for (RRStation *s in store.seedStations) {
            NSString *low = [s.streamURL lowercaseString];
            if ([low rangeOfString:@"live.fm891.net"].location != NSNotFound) continue;
            addOne(s);
            if ([list count] >= 20) break;
        }
    } else if (idx == 2) {
        // 家乡风物
        NSString *hp = [RRPreferences sharedPreferences].hometownProvince ?: @"北京";
        for (RRStation *s in [store stationsForProvince:hp]) {
            addOne(s);
            if ([list count] >= 24) break;
        }
    } else if (idx == 3) {
        // 深夜爵士
        for (RRStation *s in store.seedStations) {
            NSString *blob = [[NSString stringWithFormat:@"%@ %@ %@", s.name, s.tags, s.category] lowercaseString];
            if ([blob rangeOfString:@"jazz"].location != NSNotFound ||
                [blob rangeOfString:@"classical"].location != NSNotFound ||
                [blob rangeOfString:@"relax"].location != NSNotFound ||
                [blob rangeOfString:@"音乐"].location != NSNotFound) {
                addOne(s);
            }
        }
        if ([list count] < 10) {
            for (RRStation *s in store.seedStations) {
                addOne(s);
                if ([list count] >= 16) break;
            }
        }
    } else if (idx == 4) {
        // 跨国漫游 (lazy loads world featured)
        for (RRStation *s in [store worldFeaturedStations]) addOne(s);
        if ([list count] < 12) {
            for (RRStation *s in store.seedStations) {
                if (![s.countryCode isEqualToString:@"CN"]) addOne(s);
            }
        }
    } else {
        // 交通新闻
        for (RRStation *s in store.nationalStations) addOne(s);
        for (RRStation *s in store.chineseCatalog) {
            if ([s.category isEqualToString:@"交通"] || [s.category isEqualToString:@"新闻"]) {
                addOne(s);
            }
            if ([list count] >= 24) break;
        }
    }
    return [list copy];
}

- (void)selectSceneIndex:(NSInteger)index {
    _activeScene = MAX(0, MIN((NSInteger)[_scenes count] - 1, index));
    for (UIButton *btn in _moodBtns) {
        BOOL sel = (btn.tag == _activeScene);
        [btn setBackgroundImage:[RRTheme mapPillImageSelected:sel size:btn.frame.size] forState:UIControlStateNormal];
        [btn setTitleColor:(sel ? [UIColor colorWithRed:0.20 green:0.12 blue:0.02 alpha:1.0]
                                : [UIColor colorWithRed:0.86 green:0.90 blue:0.95 alpha:0.95])
                  forState:UIControlStateNormal];
    }
    [self stopSpinLink];
    [self updateBottomChromeForScene];
    _stations = [self buildStationsForScene:_activeScene];
    _currentIndex = 0;

    // Recycle all currently visible cards into pool
    for (NSNumber *k in _visibleCards) {
        RRCassetteCardView *card = _visibleCards[k];
        [card removeFromSuperview];
        if ([_reusePool count] < kRRMaxPoolCards) [_reusePool addObject:card];
    }
    [_visibleCards removeAllObjects];

    CGFloat contentW = ([_stations count] > 0) ? ([_stations count] * kRRCassetteStep - kRRCassetteGap) : 240.0;
    _cardScroll.contentSize = CGSizeMake(contentW, 222.0);
    [_cardScroll setContentOffset:CGPointMake(-_cardScroll.contentInset.left, 0) animated:NO];
    [self layoutVisibleCards];
    [self updateIndexLabel];
    [self updateReelDisplayLinkState];
}

#pragma mark - 5-Card Reuse Pool

- (RRCassetteCardView *)dequeueCard {
    RRCassetteCardView *card = nil;
    if ([_reusePool count] > 0) {
        card = [_reusePool lastObject];
        [_reusePool removeLastObject];
    } else {
        card = [[RRCassetteCardView alloc] initWithFrame:CGRectMake(0, 4, kRRCassetteW, kRRCassetteH)];
    }
    __weak RRCassetteBlindBoxViewController *weakSelf = self;
    card.onListenTap = ^(RRCassetteCardView *c) {
        [weakSelf playCardAtIndex:c.cardIndex];
    };
    return card;
}

- (void)layoutVisibleCards {
    if ([_stations count] == 0) return;
    CGFloat centerX = _cardScroll.contentOffset.x + _cardScroll.bounds.size.width * 0.5;
    NSInteger centerIdx = (NSInteger)lround((centerX - kRRCassetteW * 0.5) / kRRCassetteStep);
    centerIdx = MAX(0, MIN((NSInteger)[_stations count] - 1, centerIdx));
    _currentIndex = centerIdx;

    NSInteger minIdx = MAX(0, centerIdx - 2);
    NSInteger maxIdx = MIN((NSInteger)[_stations count] - 1, centerIdx + 2);

    // Return offscreen cards to reuse pool (never exceed 5 total!)
    NSMutableArray *toRemove = [NSMutableArray array];
    for (NSNumber *k in _visibleCards) {
        NSInteger idx = [k integerValue];
        if (idx < minIdx || idx > maxIdx) {
            [toRemove addObject:k];
        }
    }
    for (NSNumber *k in toRemove) {
        RRCassetteCardView *card = _visibleCards[k];
        [card removeFromSuperview];
        [_visibleCards removeObjectForKey:k];
        if ([_reusePool count] + [_visibleCards count] < kRRMaxPoolCards) {
            [_reusePool addObject:card];
        }
    }

    NSDictionary *sc = _scenes[(NSUInteger)_activeScene];
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    NSString *curKey = e.currentStation ? [e.currentStation normalizedURLKey] : @"";

    for (NSInteger idx = minIdx; idx <= maxIdx; idx++) {
        RRCassetteCardView *card = _visibleCards[@(idx)];
        if (!card) {
            card = [self dequeueCard];
            [_cardScroll addSubview:card];
            _visibleCards[@(idx)] = card;
        }
        card.frame = CGRectMake((CGFloat)idx * kRRCassetteStep, 4, kRRCassetteW, kRRCassetteH);
        RRStation *st = _stations[(NSUInteger)idx];
        BOOL same = ([curKey length] > 0 && [[st normalizedURLKey] isEqualToString:curKey]);
        [card configureWithStation:st
                             index:idx
                         moodTitle:sc[@"title"]
                       accentColor:sc[@"color"]
                           moodKey:sc[@"key"]
                         isPlaying:(same && [e isLivePlaying])
                         isLoading:(same && [e isLoading])];
        if (!same || idx != centerIdx || ![e isLivePlaying]) {
            [card setReelAngle:0.0];
        }
    }
    [self updateIndexLabel];
}

- (void)updateIndexLabel {
    if ([_stations count] == 0) {
        _indexLabel.text = @"00 / 00";
    } else {
        _indexLabel.text = [NSString stringWithFormat:@"%02ld / %02lu",
                            (long)(_currentIndex + 1), (unsigned long)[_stations count]];
    }
}

#pragma mark - Scrolling & Center Snap (Never Interrupts Current Stream!)

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    (void)scrollView;
    [self layoutVisibleCards];
    [self updateReelDisplayLinkState];
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView withVelocity:(CGPoint)velocity targetContentOffset:(inout CGPoint *)targetContentOffset {
    (void)velocity;
    if ([_stations count] == 0) return;
    CGFloat centerX = targetContentOffset->x + scrollView.bounds.size.width * 0.5;
    NSInteger idx = (NSInteger)lround((centerX - kRRCassetteW * 0.5) / kRRCassetteStep);
    idx = MAX(0, MIN((NSInteger)[_stations count] - 1, idx));
    targetContentOffset->x = [self contentOffsetXForCardIndex:idx];
}

- (CGFloat)contentOffsetXForCardIndex:(NSInteger)idx {
    return (CGFloat)idx * kRRCassetteStep - _cardScroll.contentInset.left;
}

- (void)scrollToCardIndex:(NSInteger)index animated:(BOOL)animated {
    if ([_stations count] == 0) return;
    NSInteger clamped = MAX(0, MIN((NSInteger)[_stations count] - 1, index));
    CGFloat ox = [self contentOffsetXForCardIndex:clamped];
    [_cardScroll setContentOffset:CGPointMake(ox, 0) animated:animated];
    if (!animated) {
        [self layoutVisibleCards];
        [self updateReelDisplayLinkState];
    }
}

#pragma mark - Blind Box Draw & Playback

- (void)playCardAtIndex:(NSInteger)idx {
    if (idx < 0 || idx >= (NSInteger)[_stations count]) return;
    RRStation *st = _stations[(NSUInteger)idx];
    NSString *title = _scenes[(NSUInteger)_activeScene][@"title"] ?: @"卡带盲盒";
    [[RRAudioEngine sharedEngine] playStation:st inPlaylist:_stations title:title];
    [self layoutVisibleCards];
    [self updateReelDisplayLinkState];
}

- (void)listenCurrentCard {
    [self playCardAtIndex:_currentIndex];
}

- (void)drawRandomCassette {
    if ([_stations count] < 2 || _spinningDraw) {
        if ([_stations count] == 1) [self playCardAtIndex:0];
        return;
    }
    NSInteger target = _currentIndex;
    while (target == _currentIndex) {
        target = (NSInteger)(arc4random() % (uint32_t)[_stations count]);
    }
    [self stopSpinLink];
    _spinningDraw = YES;
    _spinTargetIdx = target;
    _spinFromX = _cardScroll.contentOffset.x;
    _spinToX = [self contentOffsetXForCardIndex:target];
    _spinStart = CFAbsoluteTimeGetCurrent();
    _spinLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onSpinTick)];
    _spinLink.frameInterval = 2; // smooth draw deceleration
    [_spinLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)onSpinTick {
    CFAbsoluteTime elapsed = CFAbsoluteTimeGetCurrent() - _spinStart;
    CGFloat duration = 0.95;
    CGFloat t = MIN(1.0, (CGFloat)(elapsed / duration));
    // Smooth cubic ease-out deceleration
    CGFloat ease = 1.0 - powf(1.0 - t, 3.0);
    CGFloat x = _spinFromX + (_spinToX - _spinFromX) * ease;
    [_cardScroll setContentOffset:CGPointMake(x, 0) animated:NO];
    [self layoutVisibleCards];
    if (t >= 1.0) {
        [self stopSpinLink];
        _spinningDraw = NO;
        [self playCardAtIndex:_spinTargetIdx];
    }
}

- (void)stopSpinLink {
    if (_spinLink) {
        [_spinLink invalidate];
        _spinLink = nil;
    }
    _spinningDraw = NO;
}

#pragma mark - Dual Hub Reel Animation (CADisplayLink frameInterval=3)

- (void)updateReelDisplayLinkState {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    BOOL centeredPlaying = NO;
    if (_visible && _appActive && !_spinningDraw && [e isLivePlaying] && _currentIndex >= 0 && _currentIndex < (NSInteger)[_stations count]) {
        RRStation *cur = _stations[(NSUInteger)_currentIndex];
        if (e.currentStation && [[cur normalizedURLKey] isEqualToString:[e.currentStation normalizedURLKey]]) {
            centeredPlaying = YES;
        }
    }
    if (centeredPlaying) {
        if (!_displayLink) {
            _displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onReelTick)];
            _displayLink.frameInterval = 3; // ~20 FPS iOS 6 API
            [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        }
        _displayLink.paused = NO;
    } else {
        if (_displayLink) _displayLink.paused = YES;
    }
}

- (void)onReelTick {
    if (!_visible || !_appActive) {
        [self stopDisplayLink];
        return;
    }
    _reelAngle += 0.14;
    if (_reelAngle > M_PI * 2.0) _reelAngle -= M_PI * 2.0;
    RRCassetteCardView *card = _visibleCards[@(_currentIndex)];
    [card setReelAngle:_reelAngle];
}

- (void)stopDisplayLink {
    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }
}

- (void)onAudioChanged {
    if (_visible) {
        [self layoutVisibleCards];
        [self updateReelDisplayLinkState];
    }
}

#pragma mark - Hometown Picker (UIActionSheet + UIPickerView)

- (void)onPickHometown {
    _pickerProvinces = [[RRStationStore sharedStore].allProvinces copy];
    if ([_pickerProvinces count] == 0) return;
    _pickerSheet = [[UIActionSheet alloc] initWithTitle:@"选择家乡省份\n\n\n\n\n\n\n\n\n\n\n"
                                               delegate:self
                                      cancelButtonTitle:@"取消"
                                 destructiveButtonTitle:nil
                                      otherButtonTitles:@"确定", nil];
    UIPickerView *pv = [[UIPickerView alloc] initWithFrame:CGRectMake(0, 38, 320, 162)];
    pv.tag = 9501;
    pv.dataSource = self;
    pv.delegate = self;
    pv.showsSelectionIndicator = YES;
    NSString *cur = [RRPreferences sharedPreferences].hometownProvince ?: @"北京";
    NSUInteger sel = [_pickerProvinces indexOfObject:cur];
    if (sel != NSNotFound) [pv selectRow:(NSInteger)sel inComponent:0 animated:NO];
    [_pickerSheet addSubview:pv];
    [_pickerSheet showFromTabBar:self.tabBarController.tabBar];
}

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView { (void)pickerView; return 1; }
- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
    (void)pickerView; (void)component;
    return (NSInteger)[_pickerProvinces count];
}
- (NSString *)pickerView:(UIPickerView *)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component {
    (void)pickerView; (void)component;
    return _pickerProvinces[(NSUInteger)row];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == 1) {
        UIPickerView *pv = (UIPickerView *)[actionSheet viewWithTag:9501];
        if ([pv isKindOfClass:[UIPickerView class]] && [_pickerProvinces count] > 0) {
            NSInteger row = [pv selectedRowInComponent:0];
            if (row >= 0 && row < (NSInteger)[_pickerProvinces count]) {
                NSString *prov = _pickerProvinces[(NSUInteger)row];
                [RRPreferences sharedPreferences].hometownProvince = prov;
                [[RRPreferences sharedPreferences] saveToDisk];
                [self selectSceneIndex:2];
            }
        }
    }
    _pickerSheet = nil;
}

@end
