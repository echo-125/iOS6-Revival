#import "PPVideoDetailViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>
#import "PPTheme.h"
#import "PPVideoAPI.h"
#import "PPFeedAPI.h"
#import "PPReplyAPI.h"
#import "PPPlayerController.h"
#import "PPVideoProxyServer.h"
#import "PPVideoAccelCache.h"
#import "PPProgressStore.h"
#import "PPNetworkClient.h"
#import "PPPreferences.h"
#import "PPSleepTimer.h"
#import "PPQualityMenuView.h"
#import "PPPlayerStatusHUD.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPImageView.h"
#import "PPImageCache.h"
#import "PPVideoCell.h"
#import "PPSpaceViewController.h"
#import "PPReplyThreadViewController.h"
#import "PPPersonalAPI.h"
#import "PPHeartbeatManager.h"
#import "PPCookieStore.h"
#import <stdarg.h>
#import <malloc/malloc.h>
#import "PPAutotestLog.h"
#ifdef ENABLE_AUTOTEST
#import "PPAutotestPerf.h"
#endif

#ifdef ENABLE_AUTOTEST
static BOOL PPForceFirstRouteFailureOnce = NO;
#endif

#ifdef ENABLE_AUTOTEST
static void PPDetailATLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    PPATLogAppend(line);
}
#else
#define PPDetailATLog(...) ((void)0)
#endif

static NSString *PPQualityLabel(NSInteger quality) {
    switch (quality) {
        case 80: return @"1080P";
        case 64: return @"720P";
        case 32: return @"480P";
        case 16: return @"360P";
        case 6: return @"240P";
        default: return [NSString stringWithFormat:@"Q%ld", (long)quality];
    }
}

// v1.2.0: player container heights. Landscape videos keep the 16:9 (320x180)
// box; portrait videos get a taller 320x250 box (250 pt within the 240-260 pt
// target) so the vertical picture is readable with AVLayerVideoGravityResizeAspect.
static const CGFloat PPDetailPortraitPlayerHeight = 250.0;

@interface PPVideoDetailViewController () <UIActionSheetDelegate> {
    NSString *_bvid;
    long long _initialAid;
    long long _initialCid;
    NSArray *_prefetchedPlayResults;
    long long _prefetchedCID;
    NSInteger _prefetchedQN;
    NSTimeInterval _cloudProgress;
    BOOL _hasCloudProgress;
    PPVideoViewInfo *_viewInfo;
    NSArray *_related;
    NSArray *_pages;
    NSInteger _pageIndex;
    long long _currentCid;
    NSInteger _selectedQN;
    NSString *_displayedQualityLabel;
    BOOL _descExpanded;

    PPPlayerController *_player;
    UIView *_playerContainer;
    UIView *_topBar;
    UIView *_bottomBar;
    UIImageView *_scrimTop;
    UIImageView *_scrimBottom;
    BOOL _videoInfoRetrying;
    UIButton *_backButton;
    UILabel *_overlayTitleLabel;
    UIButton *_moreButton;
    UIButton *_qualityButton;
    UIActionSheet *_moreSheet;
    BOOL _listenAudioEnabled;
    NSTimeInterval _lastNowPlayingUpdate;
    PPQualityMenuView *_qualityMenu;
    UIButton *_playButton;
    UISlider *_slider;
    UILabel *_currentLabel;
    UILabel *_durationLabel;
    UIButton *_fullscreenButton;
    PPPlayerStatusHUD *_statusHUD;
    UILabel *_toastLabel;
    NSTimer *_hideTimer;
    NSTimer *_fallbackTimer;
    NSTimer *_toastTimer;
    BOOL _sliderDragging;
    BOOL _isPortraitVideo;

    UISegmentedControl *_segment;
    UIView *_infoContainer;
    UIView *_commentsContainer;
    PPReplyThreadViewController *_inlineReplyThread;
    UIScrollView *_infoScrollView;
    UITableView *_commentsTable;
    UILabel *_commentsHeaderLabel;
    UIButton *_commentSortButton;
    NSInteger _commentSortMode;
    NSTimer *_commentSortDebounce;
    UIButton *_commentsMoreButton;
    UILabel *_commentsEmptyLabel;
    PPLoadingOverlayView *_commentsLoadingView;
    PPStateFooterView *_commentsFooter;
    NSMutableArray *_comments;
    NSMutableArray *_commentHeights;
    NSInteger _commentsPage;
    NSString *_hotNextCursor;
    NSString *_commentsNextOffset;
    BOOL _commentsHasMore;
    BOOL _commentsLoading;
    BOOL _commentsUsingLegacyNew;

    BOOL _isFullscreenMode;
    UIView *_fullscreenOverlay;
    CGSize _portraitPlayerSize;
    NSArray *_routes;
    NSUInteger _routeCursor;
    PPVideoPlayRouteResult *_currentRoute;
    NSString *_sessionToken;
    BOOL _loadingPlayback;
    BOOL _switchingRoute;
    BOOL _handlingFailure;
    BOOL _pendingSeekPending;
    NSTimeInterval _pendingSeekTime;
    BOOL _autoPlayOnReady;
    BOOL _handlingEnd;
    NSTimeInterval _lastProgressSaveTime;
    NSTimeInterval _lastHeartbeatTime;
    NSTimeInterval _currentTime;
    NSTimeInterval _duration;
    NSUInteger _currentRouteAttempts;
    NSUInteger _routeGeneration;
    BOOL _wasPlayingBeforeDisappear;
    BOOL _cloudResumeApplied;
    BOOL _ended;
    NSUInteger _infoBuildGeneration;
    NSTimeInterval _stablePlaybackSince;
    BOOL _nextPrefetchInFlight;
    NSString *_nextPrefetchAttemptedKey;
    NSUInteger _nextPrefetchRouteGeneration;
}

- (void)loadVideoWithBVID:(NSString *)bvid aid:(long long)aid cid:(long long)cid;
@end

@implementation PPVideoDetailViewController

#ifdef ENABLE_AUTOTEST
+ (void)setForceFirstRouteFailure:(BOOL)value { PPForceFirstRouteFailureOnce = value; }
#endif

- (instancetype)initWithBVID:(NSString *)bvid {
    return [self initWithBVID:bvid aid:0 cid:0];
}

- (instancetype)initWithBVID:(NSString *)bvid aid:(long long)aid cid:(long long)cid {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        _bvid = [bvid copy] ?: @"";
        _initialAid = aid > 0 ? aid : 0;
        _initialCid = cid > 0 ? cid : 0;
        _cloudProgress = 0.0;
        _hasCloudProgress = NO;
        _selectedQN = [[PPPreferences sharedPreferences] defaultQuality]; // 720P default; label reflects server quality.
        _displayedQualityLabel = @"";
        _pages = @[];
        _related = @[];
        _routes = @[];
        _comments = [[NSMutableArray alloc] init];
        _commentHeights = [[NSMutableArray alloc] init];
        _hotNextCursor = @"0";
        _commentsNextOffset = @"";
        _commentsHasMore = YES;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (NSString *)bvid { return _bvid; }
- (NSTimeInterval)cloudProgress { return _cloudProgress; }
- (void)setCloudProgress:(NSTimeInterval)cloudProgress {
    _cloudProgress = MAX(0.0, cloudProgress);
    _hasCloudProgress = (_cloudProgress > 0.0);
}
- (BOOL)hasCloudProgress { return _hasCloudProgress; }
- (void)setHasCloudProgress:(BOOL)hasCloudProgress { _hasCloudProgress = hasCloudProgress; }
- (BOOL)isFullscreenMode { return _isFullscreenMode; }
- (NSString *)displayedQualityLabel { return _displayedQualityLabel; }
- (NSUInteger)currentRouteAttempts { return _currentRouteAttempts; }
- (NSInteger)loadedCommentCount { return (NSInteger)[_comments count]; }
- (BOOL)playerReady { return (_player.ready && !_switchingRoute); }
- (NSTimeInterval)playbackTime { return _player.currentTime; }
- (float)playbackRate { return _player.playbackRate; }
- (NSTimeInterval)lastSeekMilliseconds { return _player.lastSeekMilliseconds; }
- (NSString *)currentRouteName { return _currentRoute != nil ? _currentRoute.routeName : @""; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"视频详情";
    self.view.backgroundColor = [PPTheme pageBackground];
    // v1.2.0: edge-to-edge detail (nav bar hidden by the root state machine).
    // On iOS 6 a non-fullscreen view already starts below the 20 pt status bar,
    // so the 16:9 player sits flush at y = 0 with no extra top padding.
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    CGFloat playerHeight = floor(width * 9.0 / 16.0);
    _isPortraitVideo = NO;
    _portraitPlayerSize = CGSizeMake(width, playerHeight);

    _playerContainer = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, playerHeight)];
    _playerContainer.backgroundColor = [PPTheme playerBackground];
    _playerContainer.clipsToBounds = YES;
    [self.view addSubview:_playerContainer];
    _player = [PPPlayerController sharedController];
    _listenAudioEnabled = [[PPPreferences sharedPreferences] backgroundAudioOnEnter];
    _player.backgroundAudioEnabled = _listenAudioEnabled;
    [_player attachToView:_playerContainer];
    [self buildPlayerControls];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sleepTimerWillExit:)
                                                 name:PPSleepTimerWillExitNotification
                                               object:nil];

    // v1.2.0: the old grey _statusOverlayLabel (iOS 6 UILabel default white
    // background) was the solid white rectangle over the loading spinner. All
    // loading/error text now goes through PPPlayerStatusHUD (clear labels).
    _statusHUD = [[PPPlayerStatusHUD alloc] initWithFrame:_playerContainer.bounds];
    _statusHUD.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    __weak PPVideoDetailViewController *hudSelf = self;
    _statusHUD.onRetry = ^{
        PPVideoDetailViewController *ss = hudSelf;
        if (ss == nil) return;
        if (ss->_viewInfo == nil) [ss loadInitialVideo];
        else [ss startPlaybackForCurrentPageUsingResume:YES];
    };
    [_playerContainer addSubview:_statusHUD];
    _toastLabel = [PPTheme labelWithFrame:CGRectMake((width - 170.0) / 2.0, playerHeight - 62.0, 170.0, 24.0)
                                     font:[PPTheme fontOfSize:11.0]
                                    color:[UIColor whiteColor]];
    _toastLabel.textAlignment = NSTextAlignmentCenter;
    _toastLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    _toastLabel.layer.cornerRadius = 4.0;
    _toastLabel.clipsToBounds = YES;
    _toastLabel.hidden = YES;
    [_playerContainer addSubview:_toastLabel];

    UITapGestureRecognizer *singleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(singleTapped:)];
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTapped:)];
    doubleTap.numberOfTapsRequired = 2;
    singleTap.cancelsTouchesInView = NO;
    doubleTap.cancelsTouchesInView = NO;
    singleTap.delegate = self;
    doubleTap.delegate = self;
    [singleTap requireGestureRecognizerToFail:doubleTap];
    [_playerContainer addGestureRecognizer:singleTap];
    [_playerContainer addGestureRecognizer:doubleTap];

    _segment = [[UISegmentedControl alloc] initWithItems:@[@"简介", @"评论"]];
    _segment.frame = CGRectMake(8.0, playerHeight + 3.0, width - 60.0, 28.0);
    _segment.selectedSegmentIndex = 0;
    _segment.tintColor = [PPTheme pinkColor];
    [_segment addTarget:self action:@selector(segmentChanged:) forControlEvents:UIControlEventValueChanged];
    [self.view addSubview:_segment];

    // Place "⋯" (listen-audio & sleep-timer menu) beside _segment with a full 44x44
    // hit target, leaving the player top bar at the exact v1.2.0 320 pt geometry.
    _moreButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _moreButton.frame = CGRectMake(width - 48.0, playerHeight - 5.0, 44.0, 44.0);
    [_moreButton setTitle:@"⋯" forState:UIControlStateNormal];
    [_moreButton setTitleColor:(_listenAudioEnabled ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
    _moreButton.titleLabel.font = [PPTheme boldFontOfSize:20.0];
    _moreButton.backgroundColor = [UIColor clearColor];
    [_moreButton addTarget:self action:@selector(moreTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_moreButton];

    CGFloat contentY = playerHeight + 36.0;
    CGFloat contentHeight = bounds.size.height - contentY;
    _infoContainer = [[UIView alloc] initWithFrame:CGRectMake(0.0, contentY, width, contentHeight)];
    _infoContainer.backgroundColor = [PPTheme pageBackground];
    [self.view addSubview:_infoContainer];
    _infoScrollView = [[UIScrollView alloc] initWithFrame:_infoContainer.bounds];
    _infoScrollView.backgroundColor = [PPTheme pageBackground];
    _infoScrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_infoContainer addSubview:_infoScrollView];
    _infoScrollView.contentSize = CGSizeMake(width, contentHeight);

    _commentsContainer = [[UIView alloc] initWithFrame:CGRectMake(0.0, contentY, width, contentHeight)];
    _commentsContainer.backgroundColor = [PPTheme pageBackground];
    _commentsContainer.hidden = YES;
    [self.view addSubview:_commentsContainer];
    _commentsHeaderLabel = [PPTheme labelWithFrame:CGRectMake(8.0, 6.0, width - 110.0, 16.0)
                                              font:[PPTheme fontOfSize:11.5]
                                             color:[PPTheme weakTextColor]];
    [_commentsContainer addSubview:_commentsHeaderLabel];
    _commentSortButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _commentSortButton.frame = CGRectMake(width - 100.0, 0.0, 92.0, 44.0);
    [_commentSortButton setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
    _commentSortButton.titleLabel.font = [PPTheme fontOfSize:12.0];
    [_commentSortButton setTitle:@"最热 ▾" forState:UIControlStateNormal];
    [_commentSortButton addTarget:self action:@selector(commentSortButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_commentsContainer addSubview:_commentSortButton];
    UIView *commentsHeaderLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, 29.0, width, 0.5)];
    commentsHeaderLine.backgroundColor = [PPTheme separatorColor];
    [_commentsContainer addSubview:commentsHeaderLine];
    _commentsTable = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 30.0, width, contentHeight - 30.0) style:UITableViewStylePlain];
    _commentsTable.dataSource = self;
    _commentsTable.delegate = self;
    _commentsTable.backgroundColor = [PPTheme pageBackground];
    _commentsTable.separatorColor = [PPTheme separatorColor];
    _commentsTable.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _commentsTable.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    [_commentsContainer addSubview:_commentsTable];
    _commentsMoreButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _commentsMoreButton.frame = CGRectMake(0.0, 0.0, width, 38.0);
    [_commentsMoreButton setTitle:@"加载更多评论" forState:UIControlStateNormal];
    [_commentsMoreButton setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
    [_commentsMoreButton addTarget:self action:@selector(loadMoreCommentsTapped:) forControlEvents:UIControlEventTouchUpInside];
    _commentsMoreButton.titleLabel.font = [PPTheme fontOfSize:12.5];
    _commentsMoreButton.hidden = YES;
    _commentsFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 44.0)];
    __weak PPVideoDetailViewController *commentsFooterSelf = self;
    _commentsFooter.onRetry = ^{ [commentsFooterSelf loadMoreCommentsTapped:nil]; };
    _commentsTable.tableFooterView = _commentsFooter;
    [_commentsFooter setState:PPStateFooterIdle text:@"点击加载更多评论"];
    _commentsEmptyLabel = [PPTheme labelWithFrame:CGRectMake(0.0, 60.0, width, 40.0)
                                             font:[PPTheme fontOfSize:12.5]
                                            color:[PPTheme weakTextColor]];
    _commentsEmptyLabel.textAlignment = NSTextAlignmentCenter;
    _commentsEmptyLabel.text = @"评论加载中...";
    _commentsEmptyLabel.hidden = YES;
    [_commentsContainer addSubview:_commentsEmptyLabel];
    _commentsLoadingView = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];

    [self showControls];
    [self loadInitialVideo];
}

- (void)buildPlayerControls {
    // v1.2.0: pre-rendered 1 px-wide vertical alpha gradients stretched to the
    // bar width (zero offscreen rendering). They sit BELOW the controls so white
    // glyphs stay legible over bright video frames.
    _scrimTop = [[UIImageView alloc] initWithFrame:CGRectZero];
    _scrimTop.image = [UIImage imageNamed:@"player_scrim_top"];
    _scrimTop.contentMode = UIViewContentModeScaleToFill;
    _scrimTop.userInteractionEnabled = NO;
    [_playerContainer addSubview:_scrimTop];
    _scrimBottom = [[UIImageView alloc] initWithFrame:CGRectZero];
    _scrimBottom.image = [UIImage imageNamed:@"player_scrim_bottom"];
    _scrimBottom.contentMode = UIViewContentModeScaleToFill;
    _scrimBottom.userInteractionEnabled = NO;
    [_playerContainer addSubview:_scrimBottom];
    _topBar = [[UIView alloc] initWithFrame:CGRectZero];
    _topBar.backgroundColor = [UIColor clearColor];
    [_playerContainer addSubview:_topBar];
    _bottomBar = [[UIView alloc] initWithFrame:CGRectZero];
    _bottomBar.backgroundColor = [UIColor clearColor];
    [_playerContainer addSubview:_bottomBar];

    _backButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_backButton setImage:[UIImage imageNamed:@"player_back_white"] forState:UIControlStateNormal];
    [_backButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _backButton.titleLabel.font = [PPTheme fontOfSize:11.0];
    _backButton.backgroundColor = [UIColor clearColor];
    [_backButton addTarget:self action:@selector(backTapped:) forControlEvents:UIControlEventTouchUpInside];
    [_topBar addSubview:_backButton];
    _overlayTitleLabel = [PPTheme labelWithFrame:CGRectZero font:[PPTheme boldFontOfSize:12.0] color:[UIColor whiteColor]];
    _overlayTitleLabel.numberOfLines = 1;
    [_topBar addSubview:_overlayTitleLabel];
    _qualityButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_qualityButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _qualityButton.titleLabel.font = [PPTheme fontOfSize:11.0];
    _qualityButton.backgroundColor = [UIColor clearColor];
    [_qualityButton addTarget:self action:@selector(selectQuality:) forControlEvents:UIControlEventTouchUpInside];
    // v1.2.1: no translucent rectangle/pill behind player buttons. Every control
    // uses clearColor exactly like the top-left back chevron and sits directly
    // on the pre-rendered dark gradient scrim. The 44 pt hit area is unchanged.
    [_topBar addSubview:_qualityButton];
    // v1.2.0: the 1.0x speed button was removed entirely; the freed top-right
    // width goes to the video title and the quality button.

    _playButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_playButton setImage:[UIImage imageNamed:@"player_play_white"] forState:UIControlStateNormal];
    [_playButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _playButton.titleLabel.font = [PPTheme fontOfSize:10.5];
    _playButton.backgroundColor = [UIColor clearColor];
    [_playButton addTarget:self action:@selector(togglePlayPause:) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_playButton];
    _currentLabel = [PPTheme labelWithFrame:CGRectZero font:[PPTheme fontOfSize:10.5] color:[UIColor whiteColor]];
    _currentLabel.text = @"00:00";
    _currentLabel.textAlignment = NSTextAlignmentCenter;
    [_bottomBar addSubview:_currentLabel];
    _slider = [[UISlider alloc] initWithFrame:CGRectZero];
    _slider.minimumValue = 0.0;
    _slider.maximumValue = 1.0;
    _slider.minimumTrackTintColor = [PPTheme pinkColor];
    _slider.maximumTrackTintColor = [UIColor colorWithWhite:0.7 alpha:1.0];
    [_slider addTarget:self action:@selector(sliderTouchDown:) forControlEvents:UIControlEventTouchDown];
    [_slider addTarget:self action:@selector(sliderValueChanged:) forControlEvents:UIControlEventValueChanged];
    [_slider addTarget:self action:@selector(sliderReleased:) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [_bottomBar addSubview:_slider];
    _durationLabel = [PPTheme labelWithFrame:CGRectZero font:[PPTheme fontOfSize:10.5] color:[UIColor whiteColor]];
    _durationLabel.text = @"00:00";
    _durationLabel.textAlignment = NSTextAlignmentRight;
    [_bottomBar addSubview:_durationLabel];
    _fullscreenButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [_fullscreenButton setImage:[UIImage imageNamed:@"player_fullscreen_white"] forState:UIControlStateNormal];
    [_fullscreenButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    _fullscreenButton.titleLabel.font = [PPTheme fontOfSize:10.5];
    _fullscreenButton.backgroundColor = [UIColor clearColor];
    [_fullscreenButton addTarget:self action:@selector(toggleFullscreen:) forControlEvents:UIControlEventTouchUpInside];
    [_bottomBar addSubview:_fullscreenButton];
    [self layoutPlayerControlsForSize:_portraitPlayerSize];
}

- (void)layoutPlayerControlsForSize:(CGSize)size {
    CGFloat w = size.width;
    CGFloat h = size.height;
    _topBar.frame = CGRectMake(0.0, 0.0, w, 44.0);
    _bottomBar.frame = CGRectMake(0.0, h - 44.0, w, 44.0);
    _scrimTop.frame = CGRectMake(0.0, 0.0, w, 44.0);
    _scrimBottom.frame = CGRectMake(0.0, h - 44.0, w, 44.0);
    _backButton.frame = CGRectMake(2.0, 0.0, 44.0, 44.0);
    // v1.2.0: exact title/quality geometry (titleW == 198 pt on 320 pt screen).
    _overlayTitleLabel.frame = CGRectMake(50.0, 11.0, w - 50.0 - 72.0, 22.0);
    _qualityButton.frame = CGRectMake(w - 68.0, 0.0, 64.0, 44.0);
    _playButton.frame = CGRectMake(2.0, 0.0, 44.0, 44.0);
    _currentLabel.frame = CGRectMake(50.0, 14.0, 34.0, 16.0);
    _slider.frame = CGRectMake(86.0, 10.0, w - 86.0 - 122.0, 24.0);
    _durationLabel.frame = CGRectMake(w - 122.0, 14.0, 64.0, 16.0);
    _fullscreenButton.frame = CGRectMake(w - 46.0, 0.0, 44.0, 44.0);
    _toastLabel.frame = CGRectMake((w - 170.0) / 2.0, h - 62.0, 170.0, 24.0);
    _backButton.titleEdgeInsets = UIEdgeInsetsZero;
}

#pragma mark - Loading

- (void)loadInitialVideo {
    _overlayTitleLabel.text = @"正在加载...";
    NSString *bvid = _bvid;
    long long initialAid = _initialAid;
    long long initialCid = _initialCid;
    NSInteger initialQN = _selectedQN;
    BOOL parallel = (initialAid > 0 && initialCid > 0);
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(@"view_start", nil);
    if (parallel) PPPerfTraceMark(@"playurl_start", [NSString stringWithFormat:@"parallel=1 qn=%ld cid=%lld", (long)initialQN, initialCid]);
#endif
    __weak PPVideoDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPVideoViewInfo *view = nil;
            if (parallel) {
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    NSArray *earlyProbed = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:initialAid bvid:bvid cid:initialCid qn:initialQN error:NULL];
#ifdef ENABLE_AUTOTEST
                    PPPerfTraceMark(@"playurl_done", [NSString stringWithFormat:@"parallel=1 routes=%lu", (unsigned long)[earlyProbed count]]);
#endif
                    if ([earlyProbed count] == 0) return;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PPVideoDetailViewController *ss = weakSelf;
                        if (ss == nil || ![ss->_bvid isEqualToString:bvid]) return;
                        if (ss->_selectedQN != initialQN) return;
                        if (ss->_viewInfo != nil || ss->_loadingPlayback || ss->_currentRoute != nil) return;
                        NSArray *ordered = [ss orderedPlayableRoutesFromProbed:earlyProbed];
                        if ([ordered count] == 0) return;
                        ss->_currentCid = initialCid;
                        ss->_ended = NO;
                        if ([[PPPreferences sharedPreferences] autoResume]) {
                            ss->_cloudResumeApplied = NO;
                            NSTimeInterval local = [[PPProgressStore sharedStore] resumePositionForBvid:bvid cid:initialCid];
                            NSTimeInterval position = local;
                            if (ss->_hasCloudProgress && ss->_cloudProgress > position) position = ss->_cloudProgress;
                            ss->_pendingSeekTime = (position >= 3.0) ? position : 0.0;
                            ss->_pendingSeekPending = (ss->_pendingSeekTime >= 3.0);
                            ss->_autoPlayOnReady = YES;
                        }
                        ss->_routes = ordered;
                        ss->_routeCursor = 0;
                        ss->_loadingPlayback = NO;
                        [ss tryNextRoute];
                    });
                });
            }
            view = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
#ifdef ENABLE_AUTOTEST
            PPPerfTraceMark(@"view_done", [NSString stringWithFormat:@"ok=%d", view != nil ? 1 : 0]);
#endif
            dispatch_async(dispatch_get_main_queue(), ^{
                PPVideoDetailViewController *strongSelf = weakSelf;
                if (strongSelf == nil || ![strongSelf->_bvid isEqualToString:bvid]) return;
                if (view == nil) {
                    if (strongSelf->_currentRoute == nil && !strongSelf->_loadingPlayback) {
                        strongSelf->_overlayTitleLabel.text = @"加载失败";
                        [strongSelf->_statusHUD showErrorText:@"视频信息加载失败，点击重试"];
                    } else {
                        strongSelf->_overlayTitleLabel.text = @"信息加载失败";
                    }
                    return;
                }
                strongSelf->_viewInfo = view;
                strongSelf->_pages = view.pages ?: @[];
                strongSelf->_pageIndex = 0;
                if (initialCid > 0) {
                    for (NSInteger i = 0; i < (NSInteger)[view.pages count]; i++) {
                        PPVideoPageInfo *page = [view.pages objectAtIndex:i];
                        if (page.cid == initialCid) { strongSelf->_pageIndex = i; break; }
                    }
                }
                strongSelf->_currentCid = [strongSelf currentPageCID];
                strongSelf->_overlayTitleLabel.text = [strongSelf currentPageTitle];
                [strongSelf applyPortraitLayoutForCurrentPage];
                [strongSelf rebuildInfoContent];
                [strongSelf updateSegmentTitles];
                [strongSelf reloadComments];
                if (strongSelf->_currentRoute == nil && !strongSelf->_loadingPlayback) {
                    [strongSelf startPlaybackForCurrentPageUsingResume:YES];
                }
                [strongSelf loadRelatedAndCloudAsync];
            });
        }
    });
}

// P0-2: related list and logged-in cloud progress load in parallel, off the
// critical path, and are merged back on the main thread once ready.
- (void)loadRelatedAndCloudAsync {
    NSString *bvid = _bvid;
    long long firstCid = _currentCid;
    if (firstCid <= 0 && _viewInfo != nil) firstCid = _viewInfo.cid;
    BOOL needCloud = (!_hasCloudProgress && [[PPCookieStore sharedStore] isLoggedIn]);
    __weak PPVideoDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *related = [[PPVideoAPI sharedAPI] relatedVideosForBVID:bvid error:NULL];
            NSTimeInterval cloud = -1.0;
            if (needCloud && firstCid > 0) {
                cloud = [[PPPersonalAPI sharedAPI] cloudProgressForBvid:bvid cid:firstCid error:NULL];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPVideoDetailViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                if (related != nil) {
                    strongSelf->_related = [related copy] ?: @[];
                    NSInteger rcount = MIN((NSInteger)[strongSelf->_related count], 6);
                    for (NSInteger ri = 0; ri < rcount; ri++) {
                        PPFeedVideoItem *ritem = [strongSelf->_related objectAtIndex:ri];
                        if ([ritem.pic length] > 0) [[PPImageCache sharedCache] prefetchImageURLString:ritem.pic width:240 height:150];
                    }
                    [strongSelf rebuildInfoContent];
                    if (strongSelf->_player.ready) [strongSelf prefetchNextPlaybackIfNeeded];
                }
                if (cloud > 0.0 && cloud > strongSelf->_cloudProgress) {
                    strongSelf->_cloudProgress = cloud;
                    strongSelf->_hasCloudProgress = YES;
                    [strongSelf applyCloudProgressIfPossible];
                }
            });
        }
    });
}

// P0-2: apply a better cloud resume point once, without disturbing the first
// frame. Ignored if we are already at/after that point or near the end.
- (void)applyCloudProgressIfPossible {
    if (_cloudResumeApplied || !_hasCloudProgress || _cloudProgress <= 3.0) return;
    if (!_player.ready) return;
    NSTimeInterval duration = _player.duration;
    if (duration > 5.0 && _cloudProgress >= duration - 2.0) return;
    NSTimeInterval current = _player.currentTime;
    if (_cloudProgress <= current + 5.0) return;
    _cloudResumeApplied = YES;
    [self showToast:[NSString stringWithFormat:@"已从云端 %@ 续播", [PPTheme durationString:_cloudProgress]]];
    [_player seekToTime:_cloudProgress completion:^(BOOL finished, NSTimeInterval ms) {
        (void)finished; (void)ms;
        [self updatePlayButton];
    }];
}

- (long long)currentPageCID {
    if ([_pages count] > 0 && _pageIndex >= 0 && _pageIndex < (NSInteger)[_pages count]) {
        PPVideoPageInfo *page = [_pages objectAtIndex:_pageIndex];
        if (page.cid > 0) return page.cid;
    }
    return _viewInfo != nil ? _viewInfo.cid : 0;
}

- (NSString *)currentPageTitle {
    if (_viewInfo == nil) return @"";
    if ([_pages count] > 1 && _pageIndex >= 0 && _pageIndex < (NSInteger)[_pages count]) {
        PPVideoPageInfo *page = [_pages objectAtIndex:_pageIndex];
        if ([page.part length] > 0) return [NSString stringWithFormat:@"P%ld %@", (long)(_pageIndex + 1), page.part];
    }
    return _viewInfo.title ?: @"";
}

- (NSString *)mediaKey {
    return [PPVideoAccelCache mediaKeyForBvid:_bvid cid:_currentCid qn:_selectedQN];
}

- (void)updateSegmentTitles {
    [_segment removeAllSegments];
    [_segment insertSegmentWithTitle:@"简介" atIndex:0 animated:NO];
    long long replyCount = _viewInfo != nil ? _viewInfo.replyCount : 0;
    [_segment insertSegmentWithTitle:[NSString stringWithFormat:@"评论 (%@)", [PPTheme countString:replyCount]] atIndex:1 animated:NO];
    _segment.selectedSegmentIndex = _commentsContainer.hidden ? 0 : 1;
}

#pragma mark - Player callbacks

- (void)installPlayerCallbacks {
    _routeGeneration += 1;
    NSUInteger generation = _routeGeneration;
    __weak PPVideoDetailViewController *weakSelf = self;
    _player.readyHandler = ^(NSTimeInterval startupMilliseconds) {
        PPVideoDetailViewController *strongSelf = weakSelf;
        if (strongSelf != nil && strongSelf->_routeGeneration == generation) [strongSelf handlePlayerReady:startupMilliseconds];
    };
    _player.timeHandler = ^(NSTimeInterval current, NSTimeInterval duration, NSTimeInterval loaded) {
        (void)loaded;
        PPVideoDetailViewController *strongSelf = weakSelf;
        if (strongSelf != nil && strongSelf->_routeGeneration == generation) [strongSelf handlePlayerTime:current duration:duration];
    };
    _player.errorHandler = ^(NSError *error) {
        NSError *underlying = [[error userInfo] objectForKey:NSUnderlyingErrorKey];
        PPDetailATLog(@"DETAIL_PLAYER_ERROR domain=%@ code=%ld underlying=%ld", [error domain], (long)[error code], underlying ? (long)[underlying code] : 0L);
        (void)underlying;
        PPVideoDetailViewController *strongSelf = weakSelf;
        if (strongSelf != nil && strongSelf->_routeGeneration == generation) [strongSelf handlePlaybackFailure];
    };
    _player.completionHandler = ^{
        PPVideoDetailViewController *strongSelf = weakSelf;
        if (strongSelf != nil && strongSelf->_routeGeneration == generation) [strongSelf handlePlayerEnd];
    };
}

- (NSArray *)orderedPlayableRoutesFromProbed:(NSArray *)probed {
    NSMutableArray *ordered = [NSMutableArray array];
    NSInteger routePref = [[PPPreferences sharedPreferences] routePreference];
    NSArray *names = (routePref == 2) ? @[@"A", @"C", @"B"] : @[@"C", @"A", @"B"]; // 0/1 TV-first, 2 Web-first
    for (NSString *name in names) {
        for (PPVideoPlayRouteResult *r in probed) {
            if ([r.routeName isEqualToString:name] && [[PPVideoAPI class] isPlayableRoute:r]) {
                [ordered addObject:r];
                break;
            }
        }
    }
    return [ordered copy];
}

- (void)startPlaybackForCurrentPageUsingResume:(BOOL)useResume {
    if (_viewInfo == nil || _loadingPlayback) return;
    _loadingPlayback = YES;
    _ended = NO;
    [self invalidateFallbackTimer];
    NSString *oldToken = _sessionToken;
    _sessionToken = nil;
    if ([oldToken length] > 0) [[PPVideoProxyServer sharedServer] invalidateToken:oldToken];
    _currentRoute = nil;
    _routes = @[];
    _routeCursor = 0;
    _currentCid = [self currentPageCID];
    PPDetailATLog(@"DETAIL_START qn=%ld cid=%lld resume=%d pending=%.1f autoPlay=%d", (long)_selectedQN, _currentCid, _pendingSeekPending ? 1 : 0, _pendingSeekTime, _autoPlayOnReady ? 1 : 0);
    if (_currentCid <= 0) {
        _loadingPlayback = NO;
        [_statusHUD showErrorText:@"没有可播放的分P，点击重试"];
        return;
    }
    if (useResume && [[PPPreferences sharedPreferences] autoResume]) {
        _cloudResumeApplied = NO;
        NSTimeInterval local = [[PPProgressStore sharedStore] resumePositionForBvid:_bvid cid:_currentCid];
        NSTimeInterval position = local;
        if (_hasCloudProgress && _cloudProgress > position) position = _cloudProgress;
        _pendingSeekTime = (position >= 3.0) ? position : 0.0;
        _pendingSeekPending = (_pendingSeekTime >= 3.0);
        _autoPlayOnReady = YES;
    }
    long long aid = _viewInfo.aid;
    long long cid = _currentCid;
    NSInteger qn = _selectedQN;
    NSString *bvid = _bvid;
    [_statusHUD showText:@"正在解析线路…"];
    NSArray *prefetched = nil;
    if (_prefetchedCID == cid && _prefetchedQN == qn && [_prefetchedPlayResults count] > 0) prefetched = _prefetchedPlayResults;
    _prefetchedPlayResults = nil;
    _prefetchedCID = 0;
    _prefetchedQN = 0;
    _stablePlaybackSince = 0.0;
    _nextPrefetchInFlight = NO;
    _nextPrefetchAttemptedKey = nil;
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(prefetched != nil ? @"playurl_reuse" : @"playurl_start", [NSString stringWithFormat:@"qn=%ld cid=%lld", (long)qn, cid]);
#endif
    if (prefetched != nil) {
        NSArray *ordered = [self orderedPlayableRoutesFromProbed:prefetched];
        _routes = ordered;
        _routeCursor = 0;
        _loadingPlayback = NO;
        PPDetailATLog(@"DETAIL_ROUTES count=%lu names=%@", (unsigned long)[ordered count], [[ordered valueForKey:@"routeName"] componentsJoinedByString:@","]);
        if ([ordered count] == 0) {
            [_statusHUD showErrorText:@"网络异常，点击重试"];
            return;
        }
        [self tryNextRoute];
        return;
    }
    __weak PPVideoDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *probed = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:aid bvid:bvid cid:cid qn:qn error:NULL];
#ifdef ENABLE_AUTOTEST
            PPPerfTraceMark(@"playurl_done", [NSString stringWithFormat:@"routes=%lu", (unsigned long)[probed count]]);
#endif
            dispatch_async(dispatch_get_main_queue(), ^{
                PPVideoDetailViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                NSArray *ordered = [strongSelf orderedPlayableRoutesFromProbed:probed];
                strongSelf->_routes = ordered;
                strongSelf->_routeCursor = 0;
                strongSelf->_loadingPlayback = NO;
                PPDetailATLog(@"DETAIL_ROUTES count=%lu names=%@", (unsigned long)[ordered count], [[ordered valueForKey:@"routeName"] componentsJoinedByString:@","]);
                if ([ordered count] == 0) {
                    [strongSelf->_statusHUD showErrorText:@"网络异常，点击重试"];
                    return;
                }
                [strongSelf tryNextRoute];
            });
        }
    });
}

- (void)tryNextRoute {
    if (_routeCursor >= [_routes count]) {
        _handlingFailure = NO;
        _switchingRoute = NO;
        [_statusHUD showErrorText:@"网络异常，点击重试"];
        [_player pause];
        return;
    }
    PPVideoPlayRouteResult *route = [_routes objectAtIndex:_routeCursor];
    _routeCursor += 1;
    _currentRoute = route;
    _currentRouteAttempts += 1;
#ifdef ENABLE_AUTOTEST
    if (PPForceFirstRouteFailureOnce) {
        PPForceFirstRouteFailureOnce = NO;
        PPDetailATLog(@"DETAIL_INJECTED_FAILURE route=%@", route.routeName);
        [self handlePlaybackFailure];
        return;
    }
#endif
    PPDetailATLog(@"DETAIL_TRY route=%@ attempts=%lu/%lu label=%@ candidates=%lu cursor=%lu pending=%d seek=%.1f", route.routeName, (unsigned long)_currentRouteAttempts, (unsigned long)[_routes count], PPQualityLabel(route.quality), (unsigned long)[route.candidateURLs count], (unsigned long)_routeCursor, _pendingSeekPending ? 1 : 0, _pendingSeekTime);
    _displayedQualityLabel = PPQualityLabel(route.quality);
    [_qualityButton setTitle:_displayedQualityLabel forState:UIControlStateNormal];
    [self invalidateFallbackTimer];
    _fallbackTimer = [NSTimer scheduledTimerWithTimeInterval:8.0 target:self selector:@selector(routeTimeoutFired:) userInfo:nil repeats:NO];
    _switchingRoute = YES;
    _handlingFailure = NO;
    [self installPlayerCallbacks];
    PPVideoProxyServer *proxy = [PPVideoProxyServer sharedServer];
    NSDictionary *registration = [proxy registerURLs:route.candidateURLs contentType:@"video/mp4" cacheKey:[self mediaKey]];
    NSString *localURL = [registration objectForKey:@"localURL"];
    _sessionToken = [[registration objectForKey:@"token"] copy];
    if ([localURL length] == 0) {
        [self handlePlaybackFailure];
        return;
    }
    [_statusHUD showText:[NSString stringWithFormat:@"正在起播 %@（Route %@）…", _displayedQualityLabel, route.routeName]];
    PPVideoProxyServer *diagProxy = [PPVideoProxyServer sharedServer];
    PPDetailATLog(@"DETAIL_PREPARE route=%@ local_url_len=%lu active_before=%lu rejected=%lu", route.routeName, (unsigned long)[localURL length], (unsigned long)diagProxy.activeConnectionCount, (unsigned long)diagProxy.rejectedConnectionCount);
    (void)diagProxy;
    // Clear the previous item first. On iOS 6 replacing a failed or stalled
    // item in-place can leave AVPlayer in a state where every following item
    // fails with AVFoundationErrorDomain -11819.
    if (_currentRouteAttempts > 1) {
        PPDetailATLog(@"DETAIL_RESET_PLAYER attempts=%lu route=%@", (unsigned long)_currentRouteAttempts, route.routeName);
#ifdef ENABLE_AUTOTEST
        PPPerfTraceMark(@"reset_begin", nil);
#endif
        [_player resetPlayerInstance];
#ifdef ENABLE_AUTOTEST
        PPPerfTraceMark(@"reset_done", nil);
#endif
    }
    [_player stop];
    // v1.3.1: do not start a second media request before AVPlayer issues its
    // own first Range; the proxy's live stream fills the RAM/disk cache now.
    // The next episode is prefetched after this item is ReadyToPlay.
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(@"prepare", [NSString stringWithFormat:@"route=%@ qn=%ld", route.routeName, (long)route.quality]);
#endif
    [_player prepareWithURL:[NSURL URLWithString:localURL] autoplay:NO mediaTag:[self mediaKey]];
}

- (void)invalidateFallbackTimer {
    PPDetailATLog(@"DETAIL_INVALIDATE_TIMER enter self=%p timer=%p", self, _fallbackTimer);
    if (_fallbackTimer != nil) {
        [_fallbackTimer invalidate];
        _fallbackTimer = nil;
    }
    PPDetailATLog(@"DETAIL_INVALIDATE_TIMER done self=%p", self);
}

- (void)routeTimeoutFired:(NSTimer *)timer {
    (void)timer;
    _fallbackTimer = nil;
    PPDetailATLog(@"DETAIL_TIMEOUT route=%@ ready=%d", _currentRoute.routeName, _player.ready ? 1 : 0);
    if (!_player.ready) [self handlePlaybackFailure];
}

- (void)handlePlayerReady:(NSTimeInterval)startupMilliseconds {
    (void)startupMilliseconds;
    if (![[_player mediaTag] isEqualToString:[self mediaKey]]) return;
    // v1.2.0: secondary validation from the ready AVPlayerItem's video track
    // (naturalSize + preferredTransform) for older videos without `dimension`.
    BOOL trackKnown = NO;
    BOOL trackPortrait = [self playerTrackIndicatesPortrait:&trackKnown];
    if (trackKnown && trackPortrait != _isPortraitVideo) {
        PPDetailATLog(@"DETAIL_TRACK_ORIENTATION api_portrait=%d track_portrait=%d", _isPortraitVideo ? 1 : 0, trackPortrait ? 1 : 0);
        [self applyPortraitState:trackPortrait];
        if (_viewInfo != nil) [self rebuildInfoContent];
    }
    [self invalidateFallbackTimer];
    [_statusHUD hide];
    _switchingRoute = NO;
    PPDetailATLog(@"DETAIL_READY route=%@ label=%@ pending=%d seek=%.1f startup_ms=%.0f", _currentRoute.routeName, _displayedQualityLabel, _pendingSeekPending ? 1 : 0, _pendingSeekTime, startupMilliseconds);
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(@"ready", [NSString stringWithFormat:@"route=%@ qn=%ld", _currentRoute.routeName, (long)_currentRoute.quality]);
#endif
    [self applyCloudProgressIfPossible];
    _stablePlaybackSince = CFAbsoluteTimeGetCurrent();
    [self prefetchNextPlaybackIfNeeded];
    _displayedQualityLabel = PPQualityLabel(_currentRoute.quality);
    [_qualityButton setTitle:_displayedQualityLabel forState:UIControlStateNormal];
    [_player setPlaybackRateValue:1.0f];
    _lastHeartbeatTime = CFAbsoluteTimeGetCurrent();
    [self reportHeartbeatWithEvent:@"play"];
    [self updateNowPlayingIfNeededForce:YES];
    NSTimeInterval target = _pendingSeekTime;
    BOOL seekPending = _pendingSeekPending;
    BOOL shouldAutoPlay = _autoPlayOnReady;
    NSUInteger generation = _routeGeneration;
    _pendingSeekPending = NO;
    // Consume the pending seek now. A previous route's late seek completion
    // must never clear a newer quality-switch target.
    _pendingSeekTime = 0.0;
    NSArray *prefetchCandidates = _currentRoute.candidateURLs;
    NSString *prefetchKey = [self mediaKey];
    __weak PPVideoDetailViewController *weakSelf = self;
    if (seekPending) {
        [_player seekToTime:target completion:^(BOOL finished, NSTimeInterval ms) {
            (void)finished;
            (void)ms;
            PPVideoDetailViewController *strongSelf = weakSelf;
            if (strongSelf == nil || strongSelf->_routeGeneration != generation) return;
            if (shouldAutoPlay) [strongSelf->_player play];
            [strongSelf updatePlayButton];
            if (target >= 3.0) {
                [strongSelf showToast:[NSString stringWithFormat:@"已从 %@ 续播", [PPTheme durationString:target]]];
            }
        }];
    } else {
        if (shouldAutoPlay) [_player play];
        [self updatePlayButton];
    }
    if ([prefetchCandidates count] > 0) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            PPVideoDetailViewController *ss = weakSelf;
            if (ss == nil || ss->_routeGeneration != generation) return;
            dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
                [[PPVideoAccelCache sharedCache] schedulePrefetchWithMediaKey:prefetchKey candidates:prefetchCandidates];
            });
        });
    }
}

- (PPPlayerController *)player { return _player; }

- (void)handlePlayerTime:(NSTimeInterval)current duration:(NSTimeInterval)duration {
    _currentTime = current;
    _duration = duration;
    if (!_sliderDragging) {
        if (duration > 1.0) {
            _slider.maximumValue = (float)duration;
            _slider.value = (float)MAX(0.0, MIN(current, duration));
        }
        _currentLabel.text = [PPTheme durationString:current];
    }
    _durationLabel.text = duration > 0.0 ? [PPTheme durationString:duration] : @"--:--";
    [self updatePlayButton];
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    if (_player.playing && !_player.seeking) {
        if (_stablePlaybackSince <= 0.0) _stablePlaybackSince = now;
        if (now - _stablePlaybackSince >= 3.0 && !_loadingPlayback && !_handlingFailure) {
            [self prefetchNextPlaybackIfNeeded];
        }
    } else {
        _stablePlaybackSince = 0.0;
    }
    if (current > 0.0 && now - _lastProgressSaveTime >= 3.0) {
        _lastProgressSaveTime = now;
        [self saveProgress];
    }
    if (_player.playing && now - _lastHeartbeatTime >= 15.0) {
        _lastHeartbeatTime = now;
        [self reportHeartbeatWithEvent:@"playing"];
    }
    if (now - _lastNowPlayingUpdate >= 10.0) {
        [self updateNowPlayingIfNeededForce:NO];
    }
}

- (void)updateNowPlayingIfNeededForce:(BOOL)force {
    if (!force && !_listenAudioEnabled) return;
    _lastNowPlayingUpdate = CFAbsoluteTimeGetCurrent();
    NSString *title = _viewInfo.title ?: _bvid;
    NSString *artist = _viewInfo.ownerName ?: @"Bilibili";
    [_player updateNowPlayingInfoWithTitle:title
                                    artist:artist
                                  duration:_duration
                                   elapsed:_currentTime
                                      rate:(_player.playing ? 1.0f : 0.0f)];
}

- (void)moreTapped:(id)sender {
    (void)sender;
    if (_moreSheet != nil) return;
    NSString *audioTitle = _listenAudioEnabled ? @"听视频 ✓" : @"听视频";
    NSString *sleepTitle = [NSString stringWithFormat:@"定时关闭（%@）", [[PPSleepTimer sharedTimer] formattedStatus]];
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"播放选项"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:audioTitle, sleepTitle, nil];
    _moreSheet = sheet;
    [sheet showInView:(self.view.window ?: self.view)];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (actionSheet != _moreSheet) return;
    _moreSheet = nil;
    if (buttonIndex == 0) {
        _listenAudioEnabled = !_listenAudioEnabled;
        _player.backgroundAudioEnabled = _listenAudioEnabled;
        [_moreButton setTitleColor:(_listenAudioEnabled ? [PPTheme pinkColor] : [PPTheme secondaryTextColor]) forState:UIControlStateNormal];
        [self updateNowPlayingIfNeededForce:YES];
        [self showToast:_listenAudioEnabled ? @"已开启听视频（后台可继续播）" : @"已关闭听视频"];
    } else if (buttonIndex == 1) {
        [[PPSleepTimer sharedTimer] presentPickerFromView:(self.view.window ?: self.view) allowEndOfVideo:YES];
    }
}

- (void)actionSheet:(UIActionSheet *)actionSheet didDismissWithButtonIndex:(NSInteger)buttonIndex {
    (void)buttonIndex;
    if (actionSheet == _moreSheet) _moreSheet = nil;
}

- (void)sleepTimerWillExit:(NSNotification *)note {
    (void)note;
    [self saveProgress];
    [self cleanupPlaybackResources];
}

- (void)prefetchNextPlaybackIfNeeded {
    if (_nextPrefetchInFlight || _viewInfo == nil || _selectedQN <= 0) return;
    long long nextAid = 0, nextCid = 0;
    NSString *nextBvid = nil;
    if ([_pages count] > _pageIndex + 1) {
        PPVideoPageInfo *page = [_pages objectAtIndex:_pageIndex + 1];
        if (page.cid > 0) {
            nextAid = _viewInfo.aid;
            nextCid = page.cid;
            nextBvid = _bvid;
        }
    }
    if (nextCid <= 0) {
        for (PPFeedVideoItem *item in _related) {
            if ([item.bvid length] == 0 || [item.bvid isEqualToString:_bvid]) continue;
            if (item.aid > 0 && item.cid > 0) {
                nextAid = item.aid;
                nextCid = item.cid;
                nextBvid = item.bvid;
                break;
            }
        }
    }
    if (nextCid <= 0 || [nextBvid length] == 0) return;
    NSInteger qn = _selectedQN;
    NSString *key = [PPVideoAccelCache mediaKeyForBvid:nextBvid cid:nextCid qn:qn];
    if ([key length] == 0 || [_nextPrefetchAttemptedKey isEqualToString:key]) return;
    _nextPrefetchInFlight = YES;
    _nextPrefetchAttemptedKey = [key copy];
    _nextPrefetchRouteGeneration = _routeGeneration;
    BOOL allowHead = [[PPPreferences sharedPreferences] autoPlayNext];
    __weak PPVideoDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        @autoreleasepool {
            NSArray *probed = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:nextAid bvid:nextBvid cid:nextCid qn:qn error:NULL];
            PPPreferences *pref = [PPPreferences sharedPreferences];
            NSArray *names = (pref.routePreference == 2) ? @[@"A", @"C", @"B"] : @[@"C", @"A", @"B"];
            NSArray *chosen = nil;
            for (NSString *name in names) {
                for (PPVideoPlayRouteResult *r in probed) {
                    if ([r.routeName isEqualToString:name] && [[PPVideoAPI class] isPlayableRoute:r]) {
                        chosen = r.candidateURLs;
                        break;
                    }
                }
                if (chosen != nil) break;
            }
            if (chosen != nil && allowHead) {
                [[PPVideoAccelCache sharedCache] schedulePrefetchWithMediaKey:key candidates:chosen];
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPVideoDetailViewController *ss = weakSelf;
                if (ss != nil) ss->_nextPrefetchInFlight = NO;
            });
        }
    });
}

- (void)handlePlaybackFailure {
    if (_handlingFailure) return;
    _handlingFailure = YES;
    // Invalidate late KVO/notification callbacks from the failed attempt. A
    // ready callback racing with our 16 s watchdog must not seek/play while
    // the next route is being prepared.
    _routeGeneration += 1;
    _stablePlaybackSince = 0.0;
    _nextPrefetchInFlight = NO;
    _nextPrefetchAttemptedKey = nil;
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
    [[PPVideoAPI sharedAPI] invalidatePlayURLCacheForBVID:_bvid cid:_currentCid qn:_selectedQN];
    PPDetailATLog(@"DETAIL_FAILURE route=%@ attempts=%lu currentTime=%.1f ready=%d pending=%d", _currentRoute.routeName, (unsigned long)_currentRouteAttempts, _player.currentTime, _player.ready ? 1 : 0, _pendingSeekPending ? 1 : 0);
    [self invalidateFallbackTimer];
    NSString *oldToken = _sessionToken;
    _sessionToken = nil;
    if ([oldToken length] > 0) [[PPVideoProxyServer sharedServer] invalidateToken:oldToken];
    [self saveProgress];
    NSTimeInterval position = _player.currentTime;
    if (position >= 3.0) {
        _pendingSeekTime = position;
        _pendingSeekPending = YES;
    }
    _autoPlayOnReady = YES;
    [_player pause];
    [_statusHUD showText:@"线路较慢，正在切换…"];
    __weak PPVideoDetailViewController *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        PPVideoDetailViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        strongSelf->_handlingFailure = NO;
        [strongSelf tryNextRoute];
    });
}

- (void)handlePlayerEnd {
    if (_handlingEnd) return;
    // AVPlayer may deliver DidPlayToEnd for the old end position after a
    // backward seek. Only auto-advance when playback actually sits at the end.
    NSTimeInterval endCurrent = _player.currentTime;
    NSTimeInterval endDuration = _player.duration;
    if (endDuration > 5.0 && endCurrent < endDuration - 2.0) {
        PPDetailATLog(@"DETAIL_END_STALE_IGNORED time=%.1f duration=%.1f", endCurrent, endDuration);
        [_player play];
        [self updatePlayButton];
        return;
    }
    if ([[PPSleepTimer sharedTimer] handleVideoDidEndIfNeeded]) {
        _handlingEnd = YES;
        return;
    }
    if (![[PPPreferences sharedPreferences] autoPlayNext]) { _handlingEnd = NO; return; }
    _handlingEnd = YES;
    _ended = YES;
    PPDetailATLog(@"DETAIL_END route=%@ time=%.1f", _currentRoute.routeName, _player.currentTime);
    [self saveProgress];
    if ([_pages count] > _pageIndex + 1) {
        _pageIndex += 1;
        _currentCid = [self currentPageCID];
        _hasCloudProgress = NO;
        _pendingSeekTime = 0.0;
        _pendingSeekPending = NO;
        _autoPlayOnReady = YES;
        _overlayTitleLabel.text = [self currentPageTitle];
        [self applyPortraitLayoutForCurrentPage];
        [self rebuildInfoContent];
        __weak PPVideoDetailViewController *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            PPVideoDetailViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            strongSelf->_handlingEnd = NO;
            [strongSelf startPlaybackForCurrentPageUsingResume:NO];
        });
    } else if ([_related count] > 0) {
        PPFeedVideoItem *next = [_related objectAtIndex:0];
        __weak PPVideoDetailViewController *weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            PPVideoDetailViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            strongSelf->_handlingEnd = NO;
            if ([next.bvid length] > 0 && strongSelf.navigationController != nil) {
                [strongSelf loadVideoWithBVID:next.bvid aid:next.aid cid:next.cid];
            }
        });
    } else {
        _handlingEnd = NO;
    }
}

- (void)saveProgress {
    PPDetailATLog(@"DETAIL_SAVE_PROGRESS enter self=%p viewInfo=%p cid=%lld player=%p", self, _viewInfo, _currentCid, _player);
    if (_viewInfo == nil || _currentCid <= 0) return;
    NSTimeInterval current = _player.currentTime;
    PPDetailATLog(@"DETAIL_SAVE_PROGRESS after_current current=%.1f player=%p", current, _player);
    NSTimeInterval duration = _player.duration;
    if (current <= 0.0) return;
    PPDetailATLog(@"DETAIL_SAVE_PROGRESS calling_store duration=%.1f", duration);
    [[PPProgressStore sharedStore] setPosition:current duration:duration bvid:_bvid cid:_currentCid];
    PPDetailATLog(@"DETAIL_SAVE_PROGRESS done");
}

- (void)reportHeartbeatWithEvent:(NSString *)event {
    if (_viewInfo == nil || _currentCid <= 0 || [event length] == 0) return;
    [[PPHeartbeatManager sharedManager] reportPosition:_player.currentTime
                                              duration:_player.duration
                                                   aid:_viewInfo.aid
                                                   cid:_currentCid
                                                  bvid:_bvid
                                                 event:event];
}

#pragma mark - Player controls + gestures

- (void)showToast:(NSString *)text {
    if ([text length] == 0) return;
    _toastLabel.text = text;
    _toastLabel.hidden = NO;
    if (_toastTimer != nil) [_toastTimer invalidate];
    _toastTimer = [NSTimer scheduledTimerWithTimeInterval:2.2 target:self selector:@selector(hideToast:) userInfo:nil repeats:NO];
}

- (void)hideToast:(NSTimer *)timer {
    (void)timer;
    _toastTimer = nil;
    _toastLabel.hidden = YES;
}

- (void)updatePlayButton {
    NSString *icon = _ended ? @"player_replay_white" : (_player.playing ? @"player_pause_white" : @"player_play_white");
    [_playButton setImage:[UIImage imageNamed:icon] forState:UIControlStateNormal];
}

- (void)showControls {
    _topBar.alpha = 1.0;
    _bottomBar.alpha = 1.0;
    _scrimTop.alpha = 1.0;
    _scrimBottom.alpha = 1.0;
    if (_hideTimer != nil) [_hideTimer invalidate];
    _hideTimer = [NSTimer scheduledTimerWithTimeInterval:4.0 target:self selector:@selector(hideControlsTimerFired:) userInfo:nil repeats:NO];
}

// Touch gestures on the video surface must never compete with native controls.
// Without this, tapping Play/Speed/Fullscreen also triggered the surface's
// single-tap handler and could immediately hide the control bars (or visibly
// swallow the tap), which made the buttons feel unresponsive.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    (void)gestureRecognizer;
    UIView *view = touch.view;
    while (view != nil && view != _playerContainer) {
        if ([view isKindOfClass:[UIControl class]]) return NO;
        view = view.superview;
    }
    return YES;
}

- (void)hideControlsTimerFired:(NSTimer *)timer {
    (void)timer;
    _hideTimer = nil;
    if (_sliderDragging) {
        [self showControls];
        return;
    }
    _topBar.alpha = 0.0;
    _bottomBar.alpha = 0.0;
    _scrimTop.alpha = 0.0;
    _scrimBottom.alpha = 0.0;
}

- (void)hideControlsNow {
    _topBar.alpha = 0.0;
    _bottomBar.alpha = 0.0;
    _scrimTop.alpha = 0.0;
    _scrimBottom.alpha = 0.0;
}

- (void)singleTapped:(UITapGestureRecognizer *)recognizer {
    (void)recognizer;
    if (_topBar.alpha > 0.5) [self hideControlsNow];
    else [self showControls];
}

- (void)doubleTapped:(UITapGestureRecognizer *)recognizer {
    CGPoint point = [recognizer locationInView:_playerContainer];
    CGFloat width = _playerContainer.bounds.size.width;
    if (width <= 0.0) return;
    NSTimeInterval step = (NSTimeInterval)[[PPPreferences sharedPreferences] doubleTapSeekSeconds];
    if (point.x < width / 3.0) [self seekBy:-step];
    else if (point.x > width * 2.0 / 3.0) [self seekBy:step];
    else [self togglePlayPause:nil];
    [self showControls];
}

// v1.2.0: the long-press 2.0x speed gesture was removed. Gestures are now only
// single tap (toggle controls) and double tap (left/right seek, center play/pause).

- (void)backTapped:(id)sender {
    (void)sender;
    [self saveProgress];
    if (self.navigationController != nil) [self.navigationController popViewControllerAnimated:YES];
}

- (void)togglePlayPause:(id)sender {
    (void)sender;
    if (!_player.ready) return;
    [self showControls];
    if (_ended) {
        _ended = NO;
        [_player seekToTime:0.0 completion:^(BOOL finished, NSTimeInterval ms) {
            (void)finished; (void)ms;
            [_player play];
            [self updatePlayButton];
        }];
        [self updatePlayButton];
        return;
    }
    if (_player.playing) {
        [_player pause];
        [self saveProgress];
        [self reportHeartbeatWithEvent:@"pause"];
    } else {
        [_player play];
        _lastHeartbeatTime = CFAbsoluteTimeGetCurrent();
        [self reportHeartbeatWithEvent:@"play"];
    }
    [self updatePlayButton];
}

- (void)seekBy:(NSTimeInterval)delta {
    if (!_player.ready) return;
    NSTimeInterval total = _player.duration;
    if (total <= 0.0) return;
    NSTimeInterval target = MAX(0.0, MIN(_player.currentTime + delta, total - 0.2));
    _stablePlaybackSince = 0.0;
    _nextPrefetchAttemptedKey = nil;
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
    [_player seekToTime:target completion:nil];
    [self showToast:[NSString stringWithFormat:@"%@ %@", delta >= 0 ? @"快进" : @"快退", [PPTheme durationString:fabs(delta)]]];
}

- (void)sliderTouchDown:(id)sender {
    (void)sender;
    _sliderDragging = YES;
    if (_hideTimer != nil) [_hideTimer invalidate];
}

- (void)sliderValueChanged:(UISlider *)sender {
    _currentLabel.text = [PPTheme durationString:(NSTimeInterval)sender.value];
}

- (void)sliderReleased:(UISlider *)sender {
    _sliderDragging = NO;
    _stablePlaybackSince = 0.0;
    _nextPrefetchAttemptedKey = nil;
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
    NSTimeInterval target = (NSTimeInterval)sender.value;
    [_statusHUD showText:@"正在定位…"];
    [_player seekToTime:target completion:^(BOOL finished, NSTimeInterval ms) {
        (void)finished; (void)ms;
        [_statusHUD hide];
    }];
    [self showControls];
}

// v1.2.0: cycleSpeed: and the 1.0x top-bar button were removed entirely.

#pragma mark - Portrait video layout (v1.2.0)

- (BOOL)isPortraitVideo { return _isPortraitVideo; }

// Reads the video track's naturalSize combined with preferredTransform as a
// fallback for older videos that carry no `dimension` field.
- (BOOL)playerTrackIndicatesPortrait:(BOOL *)outKnown {
    if (outKnown) *outKnown = NO;
    AVPlayerItem *item = _player.player.currentItem;
    if (item == nil) return NO;
    // iOS 6: item.tracks contains AVPlayerItemTrack objects; the underlying
    // AVAssetTrack (with naturalSize / preferredTransform) is `.assetTrack`.
    @try {
        AVAssetTrack *videoTrack = nil;
        for (id rawTrack in item.tracks) {
            AVAssetTrack *track = nil;
            if ([rawTrack isKindOfClass:[AVPlayerItemTrack class]]) {
                AVPlayerItemTrack *itemTrack = (AVPlayerItemTrack *)rawTrack;
                if ([itemTrack respondsToSelector:@selector(assetTrack)]) track = [itemTrack performSelector:@selector(assetTrack)];
            } else if ([rawTrack isKindOfClass:[AVAssetTrack class]]) {
                track = (AVAssetTrack *)rawTrack;
            }
            if (track == nil) continue;
            if ([track.mediaType isEqualToString:AVMediaTypeVideo]) { videoTrack = track; break; }
        }
        if (videoTrack == nil) return NO;
        CGSize natural = videoTrack.naturalSize;
        if (natural.width <= 0.0 || natural.height <= 0.0) return NO;
        CGAffineTransform transform = videoTrack.preferredTransform;
        CGRect box = CGRectApplyAffineTransform(CGRectMake(0.0, 0.0, natural.width, natural.height), transform);
        CGFloat w = fabs(box.size.width);
        CGFloat h = fabs(box.size.height);
        if (w <= 0.0 || h <= 0.0) return NO;
        if (outKnown) *outKnown = YES;
        return (h > w);
    } @catch (NSException *exception) {
        (void)exception;
        return NO;
    }
}

- (void)applyPortraitLayoutForCurrentPage {
    BOOL portrait = (_viewInfo != nil) ? [_viewInfo isPagePortraitAtIndex:_pageIndex] : NO;
    [self applyPortraitState:portrait];
}

// Recomputes the player container height and every dependent frame (segment,
// info container/scroll view, comments container/table, HUD) for the given
// orientation. Safe to call at any time, including while playing and in-place
// auto-next.
- (void)applyPortraitState:(BOOL)portrait {
    _isPortraitVideo = portrait;
    if (_isFullscreenMode) {
        CGSize fullSize = _fullscreenOverlay != nil ? _fullscreenOverlay.bounds.size : CGSizeMake(320.0, 480.0);
        [self layoutPlayerControlsForSize:fullSize];
        [_player layoutPlayerLayerInView:_playerContainer];
        return;
    }
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    CGFloat playerHeight = portrait ? PPDetailPortraitPlayerHeight : floor(width * 9.0 / 16.0);
    _portraitPlayerSize = CGSizeMake(width, playerHeight);
    _playerContainer.transform = CGAffineTransformIdentity;
    _playerContainer.frame = CGRectMake(0.0, 0.0, width, playerHeight);
    _statusHUD.frame = _playerContainer.bounds;
    _segment.frame = CGRectMake(8.0, playerHeight + 3.0, width - 60.0, 28.0);
    _moreButton.frame = CGRectMake(width - 48.0, playerHeight - 5.0, 44.0, 44.0);
    CGFloat contentY = playerHeight + 36.0;
    CGFloat contentHeight = MAX(0.0, bounds.size.height - contentY);
    _infoContainer.frame = CGRectMake(0.0, contentY, width, contentHeight);
    _infoScrollView.frame = _infoContainer.bounds;
    _commentsContainer.frame = CGRectMake(0.0, contentY, width, contentHeight);
    if (_inlineReplyThread != nil) {
        _inlineReplyThread.view.frame = _commentsContainer.bounds;
    }
    _commentsTable.frame = CGRectMake(0.0, 30.0, width, MAX(0.0, contentHeight - 30.0));
    [self layoutPlayerControlsForSize:_portraitPlayerSize];
    [_player layoutPlayerLayerInView:_playerContainer];
    [_playerContainer bringSubviewToFront:_scrimTop];
    [_playerContainer bringSubviewToFront:_scrimBottom];
    [_playerContainer bringSubviewToFront:_topBar];
    [_playerContainer bringSubviewToFront:_bottomBar];
    [_playerContainer bringSubviewToFront:_toastLabel];
    [_playerContainer bringSubviewToFront:_statusHUD];
    [self.view setNeedsLayout];
}

- (void)selectQuality:(id)sender {
    (void)sender;
    if (_loadingPlayback || _currentRoute == nil || _player.mediaTag == nil) return;
    // P1-2: strictly expose only the single-file MP4 qualities proven on-device
    // (720P=64, 360P=16). 1080P/480P are never offered (qn80 probe: actualQ=64).
    NSMutableArray *quals = [NSMutableArray array];
    for (NSNumber *q in _currentRoute.acceptQualities) {
        NSInteger v = [q integerValue];
        if ((v == 64 || v == 16) && ![quals containsObject:q]) [quals addObject:q];
    }
    if ([quals count] == 0) { [quals addObject:@64]; [quals addObject:@16]; }
    [quals sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        NSInteger va = [a integerValue], vb = [b integerValue];
        if (va == vb) return NSOrderedSame;
        return va > vb ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSInteger current = _currentRoute.quality > 0 ? _currentRoute.quality : _selectedQN;
    [self showControls];
    // v1.2.1: only one quality menu may be visible at a time.
    if (_qualityMenu != nil) {
        [_qualityMenu removeFromSuperview];
        _qualityMenu = nil;
    }
    PPQualityMenuView *menu = [[PPQualityMenuView alloc] initWithQualities:quals current:current];
    __weak PPVideoDetailViewController *weakSelf = self;
    menu.onSelect = ^(NSInteger qn) { [weakSelf switchQualityToQN:qn]; };
    menu.onDismiss = ^{
        PPVideoDetailViewController *ss = weakSelf;
        if (ss != nil) ss->_qualityMenu = nil;
    };
    _qualityMenu = menu;
    // v1.2.0 (P1-7): in landscape fullscreen the menu must live in the rotated
    // overlay coordinate space so its text is upright and hit-testing is exact.
    if (_isFullscreenMode && _fullscreenOverlay != nil) {
        [menu showInView:_fullscreenOverlay];
    } else {
        [menu show];
    }
}

- (void)switchQualityToQN:(NSInteger)qn {
    // v1.2.0 (P1-8): compare against the ACTUAL route quality (server may map
    // requested qn=80 -> quality=64); tapping the already-active tier is a no-op.
    NSInteger actualQuality = _currentRoute.quality > 0 ? _currentRoute.quality : _selectedQN;
    if (_loadingPlayback || qn == actualQuality) return;
    NSTimeInterval position = _player.currentTime;
    BOOL wasPlaying = _player.playing;
    [self showControls];
    [self saveProgress];
    [self reportHeartbeatWithEvent:@"quality_switch"];
    _selectedQN = qn;
    _pendingSeekTime = position;
    _pendingSeekPending = (position >= 1.0);
    _autoPlayOnReady = wasPlaying;
    [self showToast:[NSString stringWithFormat:@"正在切换至 %@…", PPQualityLabel(qn)]];
    [_statusHUD showText:@"正在切换清晰度…"];
    [self startPlaybackForCurrentPageUsingResume:NO];
}

- (void)toggleFullscreen:(id)sender {
    (void)sender;
    if (_isFullscreenMode) [self exitFullscreen];
    else [self enterFullscreen];
}

- (void)enterFullscreen {
    if (_isFullscreenMode) return;
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    if (window == nil) return;
    _fullscreenOverlay = [[UIView alloc] initWithFrame:CGRectZero];
    _fullscreenOverlay.backgroundColor = [PPTheme playerBackground];
    if (_isPortraitVideo) {
        // v1.2.0: portrait videos expand to an upright PORTRAIT fullscreen
        // (320x480) directly - never rotated 90 degrees.
        _fullscreenOverlay.transform = CGAffineTransformIdentity;
        _fullscreenOverlay.frame = window.bounds;
    } else {
        // Landscape videos keep the rotated landscape fullscreen (480x320).
        _fullscreenOverlay.bounds = CGRectMake(0.0, 0.0, 480.0, 320.0);
        _fullscreenOverlay.center = window.center;
        _fullscreenOverlay.transform = CGAffineTransformMakeRotation(M_PI_2);
    }
    [window addSubview:_fullscreenOverlay];
    [_playerContainer removeFromSuperview];
    _playerContainer.transform = CGAffineTransformIdentity;
    _playerContainer.frame = _fullscreenOverlay.bounds;
    [_fullscreenOverlay addSubview:_playerContainer];
    // Bars + scrims already live inside _playerContainer; re-assert z-order.
    [_playerContainer bringSubviewToFront:_scrimTop];
    [_playerContainer bringSubviewToFront:_scrimBottom];
    [_playerContainer bringSubviewToFront:_topBar];
    [_playerContainer bringSubviewToFront:_bottomBar];
    [_playerContainer bringSubviewToFront:_toastLabel];
    [_playerContainer bringSubviewToFront:_statusHUD];
    _isFullscreenMode = YES;
    [self layoutPlayerControlsForSize:_fullscreenOverlay.bounds.size];
    [_player layoutPlayerLayerInView:_playerContainer];
    [[UIApplication sharedApplication] setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];
    if (self.navigationController != nil) [self.navigationController setNavigationBarHidden:YES animated:NO];
    [_fullscreenButton setImage:[UIImage imageNamed:@"player_fullscreen_exit_white"] forState:UIControlStateNormal];
    [self showControls];
}

- (void)exitFullscreen {
    if (!_isFullscreenMode) return;
    [_playerContainer removeFromSuperview];
    _playerContainer.transform = CGAffineTransformIdentity;
    [self.view addSubview:_playerContainer];
    [_fullscreenOverlay removeFromSuperview];
    _fullscreenOverlay = nil;
    _isFullscreenMode = NO;
    // v1.2.0: restore the detail container height for the current orientation
    // (portrait 320x250 or landscape 320x180) and all dependent frames.
    [self applyPortraitState:_isPortraitVideo];
    // iOS 6: the navigation bar's y depends on status-bar visibility at layout
    // time. Restore the status bar FIRST, then the nav bar, then force a layout
    // pass; otherwise the nav bar stays at y=0 and the status bar overlaps its
    // top (the whole screen looks shifted up by ~20pt and titles get clipped).
    [[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationNone];
    if (self.navigationController != nil) {
        // v1.2.0: the detail page itself is edge-to-edge (bar hidden); the root
        // state machine keeps secondary pages' bars visible.
        [self.navigationController setNavigationBarHidden:YES animated:NO];
        [self.navigationController.view setNeedsLayout];
        [self.navigationController.view layoutIfNeeded];
    }
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    [_fullscreenButton setImage:[UIImage imageNamed:@"player_fullscreen_white"] forState:UIControlStateNormal];
    [self showControls];
}

- (void)dismissInlineReplyThread {
    if (_inlineReplyThread == nil) return;
    PPReplyThreadViewController *thread = _inlineReplyThread;
    _inlineReplyThread = nil;
    [thread willMoveToParentViewController:nil];
    [thread.view removeFromSuperview];
    [thread removeFromParentViewController];
}

- (void)presentInlineReplyThreadWithAid:(long long)aid rootRpid:(long long)rootRpid {
    [self dismissInlineReplyThread];
    PPReplyThreadViewController *thread = [[PPReplyThreadViewController alloc] initWithAid:aid rootRpid:rootRpid];
    thread.inlineMode = YES;
    __weak PPVideoDetailViewController *weakSelf = self;
    thread.onClose = ^{
        PPVideoDetailViewController *ss = weakSelf;
        if (ss != nil) [ss dismissInlineReplyThread];
    };
    [self addChildViewController:thread];
    thread.view.frame = _commentsContainer.bounds;
    thread.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [_commentsContainer addSubview:thread.view];
    [thread didMoveToParentViewController:self];
    _inlineReplyThread = thread;
}

- (void)segmentChanged:(id)sender {
    BOOL showComments = (_segment.selectedSegmentIndex == 1);
    if (!showComments) [self dismissInlineReplyThread];
    _commentsContainer.hidden = !showComments;
    _infoContainer.hidden = showComments;
}

#pragma mark - Info page

- (void)rebuildInfoContent {
    _infoBuildGeneration += 1;
    NSUInteger buildGen = _infoBuildGeneration;
    CFAbsoluteTime _ppRebuildStart = CFAbsoluteTimeGetCurrent();
    (void)_ppRebuildStart;
    if (_viewInfo == nil) return;
    for (UIView *sub in [_infoScrollView.subviews copy]) [sub removeFromSuperview];
    CGFloat width = _infoContainer.bounds.size.width;
    if (width <= 0.0) width = 320.0;
    CGFloat y = 0.0;
    CGFloat labelX = 8.0;
    CGFloat labelWidth = width - 16.0;

    PPImageView *avatar = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, y + 5.0, 36.0, 36.0)];
    // v1.2.0 (P2-4): circular avatar is a pre-clipped bitmap; no layer cornerRadius/masksToBounds.
    [avatar setAvatarURLString:_viewInfo.ownerFace diameter:36.0];
    [_infoScrollView addSubview:avatar];
    UILabel *upName = [PPTheme labelWithFrame:CGRectMake(52.0, y + 4.0, width - 60.0, 18.0)
                                         font:[PPTheme boldFontOfSize:13.5]
                                        color:[PPTheme blueColor]];
    upName.text = _viewInfo.ownerName.length > 0 ? _viewInfo.ownerName : @"未知 UP 主";
    [_infoScrollView addSubview:upName];
    UILabel *upSub = [PPTheme labelWithFrame:CGRectMake(52.0, y + 23.0, width - 60.0, 14.0)
                                        font:[PPTheme fontOfSize:11.0]
                                       color:[PPTheme weakTextColor]];
    upSub.text = @"查看 UP 主投稿 ›";
    [_infoScrollView addSubview:upSub];
    UIButton *upButton = [UIButton buttonWithType:UIButtonTypeCustom];
    upButton.frame = CGRectMake(0.0, y, width, 46.0);
    upButton.backgroundColor = [UIColor clearColor];
    [upButton addTarget:self action:@selector(openSpace) forControlEvents:UIControlEventTouchUpInside];
    [_infoScrollView addSubview:upButton];
    y += 46.0;

    UILabel *title = [PPTheme labelWithFrame:CGRectMake(labelX, y + 2.0, labelWidth, 40.0)
                                        font:[PPTheme boldFontOfSize:14.0]
                                       color:[PPTheme textColor]];
    title.numberOfLines = 2;
    title.text = _viewInfo.title;
    [_infoScrollView addSubview:title];
    y += 44.0;

    UILabel *stats = [PPTheme labelWithFrame:CGRectMake(labelX, y, labelWidth, 16.0)
                                        font:[PPTheme fontOfSize:11.0]
                                       color:[PPTheme weakTextColor]];
    stats.text = [NSString stringWithFormat:@"播放 %@ · 点赞 %@ · 投币 %@ · 收藏 %@",
                  [PPTheme countString:_viewInfo.viewCount], [PPTheme countString:_viewInfo.likeCount],
                  [PPTheme countString:_viewInfo.coinCount], [PPTheme countString:_viewInfo.favoriteCount]];
    [_infoScrollView addSubview:stats];
    y += 20.0;

    // P1-4: dedicated weak meta line (does not compete with the 304pt stats row).
    NSString *dateText = [PPTheme dateStringForTimestamp:_viewInfo.pubdate];
    NSString *durationText = [PPTheme durationString:_viewInfo.duration];
    UILabel *publishMeta = [PPTheme labelWithFrame:CGRectMake(labelX, y, labelWidth, 14.0)
                                            font:[PPTheme fontOfSize:10.5]
                                           color:[PPTheme weakTextColor]];
    publishMeta.text = [dateText length] > 0
        ? [NSString stringWithFormat:@"%@ 发布 · 时长 %@", dateText, durationText]
        : [NSString stringWithFormat:@"时长 %@", durationText];
    [_infoScrollView addSubview:publishMeta];
    y += 16.0;

    if ([_pages count] > 1) {
        UIScrollView *pageScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0.0, y, width, 34.0)];
        pageScroll.showsHorizontalScrollIndicator = NO;
        pageScroll.backgroundColor = [PPTheme groupBackground];
        CGFloat buttonX = 8.0;
        for (NSUInteger i = 0; i < [_pages count]; i++) {
            PPVideoPageInfo *page = [_pages objectAtIndex:i];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
            button.frame = CGRectMake(buttonX, 3.0, 94.0, 28.0);
            button.tag = (NSInteger)i;
            NSString *label = [NSString stringWithFormat:@"P%ld %@", (long)(i + 1), page.part.length > 0 ? page.part : @"分P"];
            if ([label length] > 10) label = [[label substringToIndex:10] stringByAppendingString:@"…"];
            [button setTitle:label forState:UIControlStateNormal];
            button.titleLabel.font = [PPTheme fontOfSize:11.0];
            // v1.4.1 (review P2-10): pre-rendered pills instead of layer.cornerRadius
            // inside the horizontally scrolling part strip.
            UIImage *pillNormal = [[UIImage imageNamed:@"v141_pill_28"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 6.0, 0.0, 6.0)];
            UIImage *pillSelected = [[UIImage imageNamed:@"v141_pill_28_pink"] resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 6.0, 0.0, 6.0)];
            if ((NSInteger)i == _pageIndex) {
                [button setBackgroundImage:pillSelected forState:UIControlStateNormal];
                [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
            } else {
                [button setBackgroundImage:pillNormal forState:UIControlStateNormal];
                [button setTitleColor:[PPTheme secondaryTextColor] forState:UIControlStateNormal];
            }
            [button addTarget:self action:@selector(pageTapped:) forControlEvents:UIControlEventTouchUpInside];
            [pageScroll addSubview:button];
            buttonX += 100.0;
        }
        pageScroll.contentSize = CGSizeMake(buttonX + 4.0, 34.0);
        [_infoScrollView addSubview:pageScroll];
        y += 38.0;
    }

    NSString *descText = _viewInfo.desc.length > 0 ? _viewInfo.desc : @"暂无简介";
    UIFont *descFont = [PPTheme fontOfSize:13.0];
    CGSize descSize = [descText sizeWithFont:descFont constrainedToSize:CGSizeMake(labelWidth, 4000.0) lineBreakMode:NSLineBreakByWordWrapping];
    CGFloat fullHeight = MAX(18.0, ceil(descSize.height));
    CGFloat collapsedHeight = ceil(descFont.lineHeight * 3.0);
    CGFloat shownHeight = _descExpanded ? fullHeight : MIN(fullHeight, collapsedHeight);
    UILabel *descLabel = [PPTheme labelWithFrame:CGRectMake(labelX, y + 2.0, labelWidth, shownHeight)
                                            font:descFont
                                           color:[PPTheme secondaryTextColor]];
    descLabel.numberOfLines = _descExpanded ? 0 : 3;
    descLabel.text = descText;
    [_infoScrollView addSubview:descLabel];
    y += shownHeight + 4.0;
    if (fullHeight > collapsedHeight + 0.5) {
        UIButton *toggle = [PPTheme buttonWithFrame:CGRectMake(width - 82.0, y, 74.0, 24.0)
                                               title:_descExpanded ? @"收起 ▴" : @"展开 ▾"
                                              action:@selector(descToggleTapped:)
                                              target:self];
        toggle.titleLabel.font = [PPTheme fontOfSize:12.0];
        [_infoScrollView addSubview:toggle];
        y += 26.0;
    } else {
        y += 6.0;
    }

    UILabel *relatedTitle = [PPTheme labelWithFrame:CGRectMake(labelX, y, labelWidth, 20.0)
                                               font:[PPTheme boldFontOfSize:13.0]
                                              color:[PPTheme textColor]];
    relatedTitle.text = @"相关推荐";
    [_infoScrollView addSubview:relatedTitle];
    y += 22.0;
    NSUInteger relatedTotal = MIN([_related count], (NSUInteger)20);
    if (relatedTotal == 0) {
        UILabel *none = [PPTheme labelWithFrame:CGRectMake(labelX, y, labelWidth, 24.0)
                                           font:[PPTheme fontOfSize:12.0]
                                          color:[PPTheme weakTextColor]];
        none.text = @"暂无相关推荐";
        [_infoScrollView addSubview:none];
        y += 26.0;
        _infoScrollView.contentSize = CGSizeMake(width, y + 8.0);
    } else {
        _infoScrollView.contentSize = CGSizeMake(width, y + (CGFloat)relatedTotal * 88.0 + 8.0);
        [self renderRelatedBatchFromIndex:0 startY:y generation:buildGen];
    }
    PPDetailATLog(@"DETAIL_REBUILD_MS %.1f related=%lu", (CFAbsoluteTimeGetCurrent() - _ppRebuildStart) * 1000.0, (unsigned long)[_related count]);
}

- (void)renderRelatedBatchFromIndex:(NSUInteger)start startY:(CGFloat)startY generation:(NSUInteger)generation {
    if (generation != _infoBuildGeneration || _viewInfo == nil) return;
    CGFloat width = _infoContainer.bounds.size.width;
    if (width <= 0.0) width = 320.0;
    NSUInteger total = MIN([_related count], (NSUInteger)20);
    NSUInteger end = MIN(start + 2, total);
    for (NSUInteger i = start; i < end; i++) {
        PPFeedVideoItem *item = [_related objectAtIndex:i];
        CGFloat yy = startY + (CGFloat)i * 88.0;
        PPVideoRowCell *cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.frame = CGRectMake(0.0, yy, width, 88.0);
        [cell configureWithItem:item];
        [_infoScrollView addSubview:cell];
        UIButton *overlay = [UIButton buttonWithType:UIButtonTypeCustom];
        overlay.frame = CGRectMake(0.0, yy, width, 88.0);
        overlay.tag = (NSInteger)i;
        overlay.backgroundColor = [UIColor clearColor];
        [overlay addTarget:self action:@selector(relatedTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_infoScrollView addSubview:overlay];
    }
    if (end < total) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self renderRelatedBatchFromIndex:end startY:startY generation:generation]; });
    }
}

- (void)descToggleTapped:(id)sender {
    (void)sender;
    _descExpanded = !_descExpanded;
    [self rebuildInfoContent];
}

- (void)pageTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)[_pages count] || index == _pageIndex) return;
    [self saveProgress];
    [self reportHeartbeatWithEvent:@"page_switch"];
    _pageIndex = index;
    _currentCid = [self currentPageCID];
    _hasCloudProgress = NO;
    _pendingSeekTime = 0.0;
    _pendingSeekPending = NO;
    _autoPlayOnReady = YES;
    _overlayTitleLabel.text = [self currentPageTitle];
    [self applyPortraitLayoutForCurrentPage];
    [_player pause];
    [_player stop];
    [self rebuildInfoContent];
    [self startPlaybackForCurrentPageUsingResume:YES];
}

- (void)openSpace {
    if (_viewInfo == nil || _viewInfo.ownerMid <= 0) return;
    [self saveProgress];
    PPSpaceViewController *space = [[PPSpaceViewController alloc] initWithMid:_viewInfo.ownerMid];
    [self.navigationController pushViewController:space animated:YES];
}

- (void)relatedTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index < 0 || index >= (NSInteger)[_related count]) return;
    PPFeedVideoItem *item = [_related objectAtIndex:index];
    if ([item.bvid length] == 0) return;
    [self saveProgress];
    PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:item.bvid aid:item.aid cid:item.cid];
    [self.navigationController pushViewController:detail animated:YES];
}

#pragma mark - Comments

- (void)reloadComments {
    if (_viewInfo == nil) return;
    [self updateCommentsHeader];
    [_comments removeAllObjects];
    [_commentHeights removeAllObjects];
    _commentsPage = 0;
    _hotNextCursor = @"0";
    _commentsNextOffset = @"";
    _commentsHasMore = YES;
    _commentsLoading = NO;
    _commentsUsingLegacyNew = NO;
    _commentsEmptyLabel.text = @"评论加载中...";
    _commentsEmptyLabel.hidden = NO;
    _commentsTable.hidden = YES;
    _commentsMoreButton.hidden = YES;
    [_commentsLoadingView showWithText:@"正在加载评论..." inView:_commentsContainer];
    [self loadMoreCommentsTapped:nil];
}

- (void)loadMoreCommentsTapped:(id)sender {
    (void)sender;
    if (_commentsLoading || !_commentsHasMore || _viewInfo == nil) return;
    _commentsLoading = YES;
    BOOL hot = (_commentSortMode == 0);
    long long aid = _viewInfo.aid;
    NSInteger nextPage = _commentsPage + 1;
    NSString *paginationOffset = [_commentsNextOffset copy] ?: @"";
    BOOL usingLegacyNew = _commentsUsingLegacyNew;
    __weak PPVideoDetailViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPReplyResult *result = nil;
            BOOL fallbackUsed = NO;
            BOOL usedLegacyNew = usingLegacyNew;
            BOOL mainPaged = NO;
            if (hot) {
                result = [[PPReplyAPI sharedAPI] mainCommentsWithAid:aid mode:3 paginationOffset:paginationOffset error:NULL];
                if (result.apiCode == 0 && [result.items count] > 0) mainPaged = YES;
                if (result.apiCode != 0 || [result.items count] == 0) {
                    PPReplyResult *wbi = [[PPReplyAPI sharedAPI] wbiMainCommentsWithAid:aid pagination:paginationOffset error:NULL];
                    if (wbi.apiCode == 0 && [wbi.items count] > 0) { result = wbi; fallbackUsed = YES; }
                    else if (nextPage == 1) {
                        PPReplyResult *legacy = [[PPReplyAPI sharedAPI] legacyCommentsWithAid:aid sort:2 page:1 size:20 error:NULL];
                        if (legacy.apiCode == 0 && [legacy.items count] > 0) { result = legacy; fallbackUsed = YES; }
                    }
                }
            } else {
                if (!usingLegacyNew) {
                    result = [[PPReplyAPI sharedAPI] mainCommentsWithAid:aid mode:2 paginationOffset:paginationOffset error:NULL];
                    if (result.apiCode == 0 && [result.items count] > 0) mainPaged = YES;
                    if (result.apiCode != 0 || [result.items count] == 0) {
                        result = [[PPReplyAPI sharedAPI] legacyCommentsWithAid:aid sort:1 page:nextPage size:20 error:NULL];
                        fallbackUsed = YES;
                        usedLegacyNew = YES;
                    }
                } else {
                    result = [[PPReplyAPI sharedAPI] legacyCommentsWithAid:aid sort:1 page:nextPage size:20 error:NULL];
                    fallbackUsed = YES;
                }
                if ((result.apiCode != 0 || [result.items count] == 0) && nextPage == 1) {
                    PPReplyResult *wbi = [[PPReplyAPI sharedAPI] wbiMainCommentsWithAid:aid pagination:paginationOffset error:NULL];
                    if (wbi.apiCode == 0 && [wbi.items count] > 0) { result = wbi; fallbackUsed = YES; }
                }
            }
            NSMutableArray *heights = [NSMutableArray array];
            for (PPReplyItem *item in result.items) { [heights addObject:@([[PPCommentCell class] heightForReply:item width:264.0])]; }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPVideoDetailViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_commentsLoading = NO;
                strongSelf->_commentSortButton.enabled = YES;
                NSArray *items = result.items;
                if (result.apiCode == 0 && [items count] > 0) {
                    strongSelf->_commentsPage = nextPage;
                    for (NSUInteger _ci = 0; _ci < [items count]; _ci++) {
                        [strongSelf->_comments addObject:[items objectAtIndex:_ci]];
                        if (_ci < [heights count]) [strongSelf->_commentHeights addObject:[heights objectAtIndex:_ci]];
                    }
                    if (mainPaged) {
                        NSString *nextOffset = result.nextOffset;
                        strongSelf->_commentsNextOffset = [nextOffset length] > 0 ? [nextOffset copy] : @"";
                        strongSelf->_commentsHasMore = ([strongSelf->_commentsNextOffset length] > 0);
                    } else if (!hot && usedLegacyNew) {
                        strongSelf->_commentsUsingLegacyNew = YES;
                        strongSelf->_commentsHasMore = (!fallbackUsed && [items count] >= 20);
                    } else {
                        strongSelf->_commentsHasMore = (!fallbackUsed && [items count] >= 20);
                    }
                } else {
                    strongSelf->_commentsHasMore = NO;
                    if ([strongSelf->_comments count] == 0) {
                        strongSelf->_commentsEmptyLabel.text = [NSString stringWithFormat:@"暂无评论或加载失败（%ld）", (long)result.apiCode];
                    }
                }
                strongSelf->_commentsEmptyLabel.hidden = ([strongSelf->_comments count] > 0);
                strongSelf->_commentsTable.hidden = ([strongSelf->_comments count] == 0);
                [strongSelf->_commentsMoreButton setTitle:strongSelf->_commentsHasMore ? @"加载更多评论" : @"没有更多评论" forState:UIControlStateNormal];
                strongSelf->_commentsMoreButton.hidden = !strongSelf->_commentsHasMore;
                [strongSelf->_commentsTable reloadData];
                [strongSelf->_commentsLoadingView hide];
                if (result.apiCode != 0 || [items count] == 0) {
                    if ([strongSelf->_comments count] > 0) [strongSelf->_commentsFooter setState:PPStateFooterNoMore text:@"没有更多评论了"];
                    else [strongSelf->_commentsFooter setState:PPStateFooterFailed text:@"暂无评论或加载失败，点击重试"];
                } else if (strongSelf->_commentsHasMore) {
                    [strongSelf->_commentsFooter setState:PPStateFooterIdle text:@"点击加载更多评论"];
                } else {
                    [strongSelf->_commentsFooter setState:PPStateFooterNoMore text:@"没有更多评论了"];
                }
            });
        }
    });
}

- (void)commentSortButtonTapped:(id)sender {
    (void)sender;
    _commentSortMode = (_commentSortMode == 0) ? 1 : 0;
    [self updateCommentsHeader];
    if (_commentSortDebounce != nil) [_commentSortDebounce invalidate];
    _commentSortDebounce = [NSTimer scheduledTimerWithTimeInterval:0.35 target:self selector:@selector(commentSortDebounceFired:) userInfo:nil repeats:NO];
}

- (void)commentSortDebounceFired:(NSTimer *)timer {
    (void)timer;
    _commentSortDebounce = nil;
    _commentSortButton.enabled = NO;
    _commentsEmptyLabel.text = @"正在加载评论...";
    _commentsEmptyLabel.hidden = NO;
    [self reloadComments];
}

- (void)updateCommentsHeader {
    long long count = _viewInfo != nil ? _viewInfo.replyCount : 0;
    _commentsHeaderLabel.text = [NSString stringWithFormat:@"全部评论 %@", [PPTheme countString:count]];
    [_commentSortButton setTitle:(_commentSortMode == 0 ? @"最热 ▾" : @"最新 ▾") forState:UIControlStateNormal];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_comments count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row < (NSInteger)[_commentHeights count]) return [[_commentHeights objectAtIndex:indexPath.row] doubleValue];
    return 80.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPVideoCommentCell";
    PPCommentCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[PPCommentCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
    PPReplyItem *reply = [_comments objectAtIndex:indexPath.row];
    [cell configureWithReply:reply];
    long long aid = _viewInfo.aid;
    long long rpid = reply.rpid;
    __weak PPVideoDetailViewController *weakSelf = self;
    cell.onOpenReplies = ^{
        PPVideoDetailViewController *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        [strongSelf presentInlineReplyThreadWithAid:aid rootRpid:rpid];
    };
    return cell;
}

#pragma mark - Lifecycle

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    if (_viewInfo != nil) {
        if (_player.playerLayer.superlayer != _playerContainer.layer) {
            [_player.playerLayer removeFromSuperlayer];
            [_playerContainer.layer insertSublayer:_player.playerLayer atIndex:0];
        }
        _player.playerLayer.frame = _playerContainer.bounds;
        if (![[_player mediaTag] isEqualToString:[self mediaKey]]) {
            _wasPlayingBeforeDisappear = NO;
            _handlingFailure = NO;
            _loadingPlayback = NO;
            [self startPlaybackForCurrentPageUsingResume:YES];
        } else if (_wasPlayingBeforeDisappear && _player.ready) {
            [_player play];
        }
    }
    _wasPlayingBeforeDisappear = NO;
    [self showControls];
}

- (void)viewWillDisappear:(BOOL)animated {
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR begin self=%p hide=%p fallback=%p", self, _hideTimer, _fallbackTimer);
    // Restore system chrome BEFORE the pop transition starts; doing it during
    // the transition leaves the nav bar at y=0 (status bar overlaps its top).
    if (_isFullscreenMode) [self exitFullscreen];
    [super viewWillDisappear:animated];
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR after_super self=%p", self);
    if (_hideTimer != nil) { [_hideTimer invalidate]; _hideTimer = nil; }
    if (_commentSortDebounce != nil) { [_commentSortDebounce invalidate]; _commentSortDebounce = nil; }
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR after_hide_timer");
    [self invalidateFallbackTimer];
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR after_fallback_timer");
    [self saveProgress];
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR after_save_progress");
    BOOL popping = self.isMovingFromParentViewController ||
                   ![self.navigationController.viewControllers containsObject:self];
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR popping=%d", popping ? 1 : 0);
    [self reportHeartbeatWithEvent:popping ? @"exit" : @"pause"];
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR after_heartbeat");
    _wasPlayingBeforeDisappear = _player.playing;
    if (popping) {
        [_player pause];
        [self cleanupPlaybackResources];
        [UIApplication sharedApplication].idleTimerDisabled = NO;
    } else {
        [_player pause];
    }
    [self updatePlayButton];
    PPDetailATLog(@"DETAIL_WILL_DISAPPEAR done self=%p", self);
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    // viewWillDisappear already pauses intentionally. Do not pause here: a
    // pushed detail for the same (bvid,cid,qn) reuses the shared player and
    // its mediaTag equals ours, so pausing here froze the new video.
    if (self.isMovingFromParentViewController || ![self.navigationController.viewControllers containsObject:self]) {
        [self releaseImageReferences];
    }
}

- (void)replaceWithVideoBVID:(NSString *)bvid {
    UINavigationController *nav = self.navigationController;
    if (nav == nil || [bvid length] == 0) return;
    // P0-4: keep the stack at [list root, current detail]; drop the current and any
    // older auto-played details, then install a single new detail. Back always
    // returns to the list the user entered playback from.
    // Also fully drop the previous AVPlayer/item so its decode buffers are released
    // before the next detail starts (the shared singleton otherwise keeps them).
    [_player pause];
    [_player resetPlayerInstance];
    // Return freed pages to the OS and drop decoded thumbnails so RSS does not
    // ratchet up across successive auto-played videos (iOS allocator high-water).
    [[PPImageCache sharedCache] clearMemoryCache];
    malloc_zone_pressure_relief(malloc_default_zone(), 0);
    if ([_sessionToken length] > 0) {
        [[PPVideoProxyServer sharedServer] invalidateToken:_sessionToken];
        _sessionToken = nil;
    }
    NSMutableArray *vcs = [nav.viewControllers mutableCopy];
    if ([vcs count] > 1) [vcs removeObjectsInRange:NSMakeRange(1, [vcs count] - 1)];
    [vcs addObject:[[PPVideoDetailViewController alloc] initWithBVID:bvid]];
    [nav setViewControllers:vcs animated:NO];
}

- (void)releaseImageReferences {
    [self releaseImageRefsInView:_infoScrollView];
    for (UITableViewCell *cell in _commentsTable.visibleCells) [self releaseImageRefsInView:cell.contentView];
}

- (void)releaseImageRefsInView:(UIView *)view {
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[UIImageView class]]) ((UIImageView *)sub).image = nil;
        [self releaseImageRefsInView:sub];
    }
}

- (void)cleanupPlaybackResources {
    // Idempotent teardown shared by the pop path and dealloc so a non-standard
    // stack replacement cannot leak the proxy session, KVO observers, or timers.
    [self dismissInlineReplyThread];
    _stablePlaybackSince = 0.0;
    _nextPrefetchInFlight = NO;
    _nextPrefetchAttemptedKey = nil;
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
    NSString *deadToken = _sessionToken;
    _sessionToken = nil;
    if ([deadToken length] > 0) [[PPVideoProxyServer sharedServer] invalidateToken:deadToken];
    _routeGeneration += 1;
    if (_hideTimer != nil) { [_hideTimer invalidate]; _hideTimer = nil; }
    if (_fallbackTimer != nil) { [_fallbackTimer invalidate]; _fallbackTimer = nil; }
    if (_toastTimer != nil) { [_toastTimer invalidate]; _toastTimer = nil; }
    if (_commentSortDebounce != nil) { [_commentSortDebounce invalidate]; _commentSortDebounce = nil; }
    // Only stop the shared singleton player if we are still its current owner;
    // otherwise a newer detail controller now drives it.
    BOOL owner = ([[_player mediaTag] isEqualToString:[self mediaKey]] || _player.mediaTag == nil);
    if (owner) {
        _player.backgroundAudioEnabled = NO;
        [_player clearNowPlayingInfo];
        [_player stop];
        [_player detachPlayerLayer];
        _player.readyHandler = nil;
        _player.timeHandler = nil;
        _player.errorHandler = nil;
        _player.completionHandler = nil;
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
#ifdef ENABLE_AUTOTEST
    PPDetailATLog(@"DETAIL_DEALLOC bvid=%@", _bvid);
#endif
    [self cleanupPlaybackResources];
    if (_hideTimer != nil) [_hideTimer invalidate];
    if (_fallbackTimer != nil) [_fallbackTimer invalidate];
    if (_toastTimer != nil) [_toastTimer invalidate];
    if (_commentSortDebounce != nil) [_commentSortDebounce invalidate];
    if (_fullscreenOverlay != nil) [_fullscreenOverlay removeFromSuperview];
    if (_isFullscreenMode) {
        _isFullscreenMode = NO;
        [[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationNone];
    }
    [UIApplication sharedApplication].idleTimerDisabled = NO;
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
    _nextPrefetchInFlight = NO;
    _nextPrefetchAttemptedKey = nil;
}


- (void)loadVideoWithBVID:(NSString *)bvid {
    [self loadVideoWithBVID:bvid aid:0 cid:0];
}

- (void)loadVideoWithBVID:(NSString *)bvid aid:(long long)aid cid:(long long)cid {
    if ([bvid length] == 0) return;
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(@"switch_enter", [NSString stringWithFormat:@"target=%@", bvid]);
#endif
    // Step A tail: in-place reuse. Stop old playback, drop the old proxy session,
    // bump generation to discard late callbacks, clear old lists/images, then load.
    [_player pause];
    [_player resetPlayerInstance];
    if ([_sessionToken length] > 0) { [[PPVideoProxyServer sharedServer] invalidateToken:_sessionToken]; _sessionToken = nil; }
    _routeGeneration += 1;
    _loadingPlayback = NO; _switchingRoute = NO; _handlingFailure = NO; _handlingEnd = NO;
    _currentRoute = nil; _routes = @[]; _routeCursor = 0; _currentRouteAttempts = 0;
    [_comments removeAllObjects];
    [_commentHeights removeAllObjects];
    _commentSortMode = 0;
    _related = @[]; _pages = @[]; _viewInfo = nil; _pageIndex = 0; _currentCid = 0;
    _displayedQualityLabel = @""; _hasCloudProgress = NO; _cloudProgress = 0.0; _cloudResumeApplied = NO;
    _descExpanded = NO;
    _bvid = [bvid copy];
    _initialAid = aid > 0 ? aid : 0;
    _initialCid = cid > 0 ? cid : 0;
    _prefetchedPlayResults = nil;
    _prefetchedCID = 0;
    _prefetchedQN = 0;
    [self releaseImageReferences];
    [_commentsTable reloadData];
    [_infoScrollView setContentOffset:CGPointZero animated:NO];
    _commentsEmptyLabel.text = @"评论加载中...";
    _commentsEmptyLabel.hidden = NO;
    _commentsTable.hidden = YES;
    [_statusHUD hide];
    // v1.2.0: reset to the landscape 16:9 container until the new video's
    // dimension arrives, then recompute for its orientation.
    [self applyPortraitState:NO];
    _overlayTitleLabel.text = @"正在加载...";
    [self rebuildInfoContent];
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(@"switch_cleanup_done", nil);
#endif
    [self loadInitialVideo];
}

@end
