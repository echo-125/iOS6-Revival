#import "PPLivePlayerViewController.h"
#import "PPLiveAPI.h"
#import "PPLiveProxyServer.h"
#import "PPPlayerController.h"
#import "PPPlayerStatusHUD.h"
#import "PPQualityMenuView.h"
#import "PPImageView.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPTheme.h"
#import "PPPreferences.h"
#import "PPSleepTimer.h"
#import "PPAPIConstants.h"
#import "LegacyNetworkKit.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <stdarg.h>
#ifdef ENABLE_AUTOTEST
#import "PPAutotestLog.h"
static void PPLivePlayerATLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    PPATLogAppend([NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message]);
}
#else
#define PPLivePlayerATLog(...) ((void)0)
#endif

static const CGFloat PPLivePortraitPlayerHeight = 250.0;
static const CGFloat PPLiveInfoContentHeight = 236.0;
static const NSTimeInterval PPLiveProbeTimeout = 8.0;
static const NSTimeInterval PPLiveRaceWaitSeconds = 8.5;
static const NSTimeInterval PPLiveGraceTimeout = 8.0;
static const NSTimeInterval PPLivePrepareWatchdogSeconds = 15.0;

static BOOL PPLiveIsValidHLSPlaylistData(NSData *data) {
    if ([data length] == 0) return NO;
    NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (body == nil) body = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    if (body == nil || [body length] == 0) return NO;
    if ([body rangeOfString:@"#EXTM3U"].location == NSNotFound) return NO;
    if ([body rangeOfString:@"#EXT-X-MAP"].location != NSNotFound) return NO;
    if ([body rangeOfString:@"#EXTINF"].location == NSNotFound &&
        [body rangeOfString:@"#EXT-X-STREAM-INF"].location == NSNotFound) return NO;
    return YES;
}

static NSString *PPLiveQNName(NSInteger qn) {
    switch (qn) {
        case 0: return @"自动";
        case 80: return @"流畅";
        case 150: return @"高清";
        case 250: return @"超清";
        case 400: return @"蓝光";
        case 10000: return @"原画";
        case 20000: return @"4K";
        default: return [NSString stringWithFormat:@"Q%ld", (long)qn];
    }
}

// v1.4.0 quality policy:
//   requested == 0 -> lowest tier the server actually offers (min accept_qn)
//   requested  > 0 -> that tier when offered, else the nearest tier BELOW it,
//                     else the lowest available tier.
static NSInteger PPLiveResolveQN(NSInteger requested, NSArray *accept) {
    NSMutableArray *qns = [NSMutableArray array];
    for (id raw in (accept ?: @[])) {
        if ([raw isKindOfClass:[NSNumber class]] && [raw integerValue] > 0) [qns addObject:raw];
    }
    if ([qns count] == 0) return requested > 0 ? requested : 250;
    NSArray *sorted = [qns sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return [(NSNumber *)a compare:(NSNumber *)b];
    }];
    if (requested <= 0) return [[sorted objectAtIndex:0] integerValue];
    if ([qns containsObject:@(requested)]) return requested;
    NSInteger best = -1;
    for (NSNumber *qn in sorted) {
        if ([qn integerValue] <= requested) best = [qn integerValue];
    }
    if (best > 0) return best;
    return [[sorted objectAtIndex:0] integerValue];
}

@interface PPLivePlayerViewController ()
- (void)beginPlayback;
- (void)startPlaybackWithQN:(NSInteger)qn preferredCDNIndex:(NSInteger)preferredIndex;
- (void)trackLiveRequest:(LNKTask *)task generation:(NSUInteger)requestGeneration;
- (void)untrackLiveRequest:(LNKTask *)task;
- (void)cancelTrackedLiveRequests;
- (void)invalidatePrepareWatchdog;
- (void)startPrepareWatchdogForGeneration:(NSUInteger)generation;
- (void)prepareWatchdogFiredForTimer:(NSTimer *)timer;
@end

// Weak trampoline for the one-shot prepare watchdog: NSTimer retains its
// target, so targeting this short-lived proxy avoids retaining the controller
// when UIKit skips viewWillDisappear during a rapid push+pop in one runloop.
@interface PPLivePrepareWatchdogProxy : NSObject
@property (nonatomic, weak) PPLivePlayerViewController *owner;
- (void)timerFired:(NSTimer *)timer;
@end

@implementation PPLivePlayerViewController {
    UIView *_playerContainer;
    UIScrollView *_infoContainer;
    UIView *_infoCard;
    UIView *_fullscreenOverlay;
    UIView *_factsCard;
    UIView *_liveDot;
    UIImageView *_scrimTop;
    UIImageView *_scrimBottom;
    UIButton *_backButton;
    UIButton *_sleepButton;
    UIButton *_qualityButton;
    UIButton *_playPauseButton;
    UIButton *_reconnectButton;
    UIButton *_fullscreenButton;
    PPPlayerStatusHUD *_statusHUD;
    PPQualityMenuView *_qualityMenu;
    PPImageView *_avatar;
    UILabel *_titleLabel;
    UILabel *_ownerLabel;
    UILabel *_statusLabel;
    PPLiveRoomItem *_room;
    long long _roomId;
    NSString *_playbackToken;
    NSArray *_availableQNs;
    NSArray *_cdnCandidates;
    NSInteger _cdnIndex;
    NSInteger _selectedQN;
    NSInteger _lastGoodQN;
    NSInteger _liveStatus;
    NSString *_liveAreaText;
    long long _onlineCount;
    NSUInteger _startGeneration;
    BOOL _ready;
    BOOL _starting;
    BOOL _needsPlayerReset;
    BOOL _wantsPlayback;
    BOOL _visible;
    BOOL _isFullscreenMode;
    BOOL _isPortraitVideo;
    BOOL _orientationResolved;
    BOOL _pendingForegroundResume;
    NSMutableArray *_liveRequests;
    NSLock *_liveRequestLock;
    NSMutableSet *_cycleAttemptedCDNs;
    NSTimer *_prepareWatchdog;
    PPLivePrepareWatchdogProxy *_prepareWatchdogProxy;
    NSNumber *_prepareWatchdogGeneration;
}

- (instancetype)initWithRoom:(PPLiveRoomItem *)room {
    self = [super init];
    if (self) {
        _room = room;
        _roomId = room != nil ? room.roomId : 0;
        _selectedQN = 250;
        _availableQNs = @[@250];
        _cdnCandidates = @[];
        _cdnIndex = 0;
        _startGeneration = 0;
        _liveStatus = 1;
        _liveRequests = [[NSMutableArray alloc] init];
        _liveRequestLock = [[NSLock alloc] init];
        _cycleAttemptedCDNs = [[NSMutableSet alloc] init];
        _prepareWatchdog = nil;
        _prepareWatchdogProxy = nil;
        _prepareWatchdogGeneration = nil;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (instancetype)initWithRoomId:(long long)roomId {
    self = [super init];
    if (self) {
        _room = nil;
        _roomId = roomId;
        _selectedQN = 250;
        _availableQNs = @[@250];
        _cdnCandidates = @[];
        _cdnIndex = 0;
        _startGeneration = 0;
        _liveStatus = 1;
        _liveRequests = [[NSMutableArray alloc] init];
        _liveRequestLock = [[NSLock alloc] init];
        _cycleAttemptedCDNs = [[NSMutableSet alloc] init];
        _prepareWatchdog = nil;
        _prepareWatchdogProxy = nil;
        _prepareWatchdogGeneration = nil;
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (BOOL)isFullscreenMode { return _isFullscreenMode; }
- (NSInteger)selectedQN { return _selectedQN; }
- (NSString *)displayedQualityLabel { return PPLiveQNName(_selectedQN); }
- (NSString *)activeRoomTitle { return _titleLabel.text ?: @""; }

- (NSArray *)sortedQNs:(NSArray *)qns {
    return [qns sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return [(NSNumber *)a compare:(NSNumber *)b];
    }];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"直播";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    CGFloat playerHeight = floor(width * 9.0 / 16.0);

    _playerContainer = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, playerHeight)];
    _playerContainer.backgroundColor = [PPTheme playerBackground];
    _playerContainer.clipsToBounds = YES;
    [self.view addSubview:_playerContainer];
    [[PPPlayerController sharedController] attachToView:_playerContainer];
    [self buildPlayerControls];
    [self layoutPlayerControlsForSize:_playerContainer.bounds.size];

    CGFloat infoTop = playerHeight;
    _infoContainer = [[UIScrollView alloc] initWithFrame:CGRectMake(0.0, infoTop, width, MAX(0.0, bounds.size.height - infoTop))];
    _infoContainer.backgroundColor = [PPTheme groupBackground];
    _infoContainer.contentSize = CGSizeMake(width, PPLiveInfoContentHeight);
    [self.view addSubview:_infoContainer];

    _infoCard = [[UIView alloc] initWithFrame:CGRectMake(12.0, 10.0, width - 24.0, 92.0)];
    _infoCard.backgroundColor = [UIColor whiteColor];
    _infoCard.layer.borderWidth = 0.5;
    _infoCard.layer.borderColor = [PPTheme separatorColor].CGColor;
    [_infoContainer addSubview:_infoCard];
    CGFloat cardW = width - 24.0;
    _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(12.0, 14.0, 44.0, 44.0)];
    [_infoCard addSubview:_avatar];
    _titleLabel = [PPTheme labelWithFrame:CGRectMake(68.0, 9.0, cardW - 80.0, 40.0)
                                     font:[PPTheme boldFontOfSize:14.0]
                                    color:[PPTheme textColor]];
    _titleLabel.numberOfLines = 2;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_infoCard addSubview:_titleLabel];
    _ownerLabel = [PPTheme labelWithFrame:CGRectMake(68.0, 50.0, cardW - 80.0, 16.0)
                                     font:[PPTheme fontOfSize:11.5]
                                    color:[PPTheme secondaryTextColor]];
    _ownerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_infoCard addSubview:_ownerLabel];
    _liveDot = [[UIView alloc] initWithFrame:CGRectMake(68.0, 75.0, 6.0, 6.0)];
    _liveDot.backgroundColor = [PPTheme pinkColor];
    [_infoCard addSubview:_liveDot];
    _statusLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 69.0, cardW - 90.0, 16.0)
                                      font:[PPTheme fontOfSize:10.5]
                                     color:[PPTheme weakTextColor]];
    _statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_infoCard addSubview:_statusLabel];
    // Real, read-only room facts (no interactive affordances).
    UIView *factsCard = [[UIView alloc] initWithFrame:CGRectMake(12.0, 110.0, width - 24.0, 116.0)];
    factsCard.backgroundColor = [UIColor whiteColor];
    factsCard.layer.borderWidth = 0.5;
    factsCard.layer.borderColor = [PPTheme separatorColor].CGColor;
    [_infoContainer addSubview:factsCard];
    for (NSInteger row = 0; row < 3; row++) {
        CGFloat y = 12.0 + 34.0 * row;
        UILabel *key = [PPTheme labelWithFrame:CGRectMake(12.0, y, 66.0, 18.0)
                                          font:[PPTheme fontOfSize:11.5]
                                         color:[PPTheme weakTextColor]];
        UILabel *value = [PPTheme labelWithFrame:CGRectMake(82.0, y, width - 118.0, 18.0)
                                            font:[PPTheme fontOfSize:11.5]
                                           color:[PPTheme textColor]];
        value.lineBreakMode = NSLineBreakByTruncatingTail;
        key.tag = 200 + row;
        value.tag = 210 + row;
        key.text = (row == 0) ? @"分区" : ((row == 1) ? @"开播时间" : @"房间号");
        [factsCard addSubview:key];
        [factsCard addSubview:value];
        if (row > 0) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(12.0, y - 8.0, width - 48.0, 0.5)];
            line.backgroundColor = [PPTheme separatorColor];
            [factsCard addSubview:line];
        }
    }
    _factsCard = factsCard;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidEnterBackground:)
                                                 name:UIApplicationDidEnterBackgroundNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appDidBecomeActive:)
                                                 name:UIApplicationDidBecomeActiveNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sleepTimerChanged:)
                                                 name:PPSleepTimerDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sleepTimerWillExit:)
                                                 name:PPSleepTimerWillExitNotification
                                               object:nil];
    [self updateRoomInfo];
    // Live always stops on background regardless of VOD background audio setting.
    [PPPlayerController sharedController].backgroundAudioEnabled = NO;
    // Always enrich from getH5InfoByRoom: the list payload has no live start
    // time and its online counter is a snapshot.
    [self loadRoomMetadata];
    // t = 0: start play-info + CDN warm-up immediately so it runs CONCURRENTLY
    // with the H5 metadata request instead of after it.
    [self beginPlayback];
}

- (void)buildPlayerControls {
    _scrimTop = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"player_scrim_top"]];
    _scrimTop.contentMode = UIViewContentModeScaleToFill;
    _scrimTop.userInteractionEnabled = NO;
    [_playerContainer addSubview:_scrimTop];
    _scrimBottom = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"player_scrim_bottom"]];
    _scrimBottom.contentMode = UIViewContentModeScaleToFill;
    _scrimBottom.userInteractionEnabled = NO;
    [_playerContainer addSubview:_scrimBottom];

    _backButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _backButton.backgroundColor = [UIColor clearColor];
    [_backButton setImage:[UIImage imageNamed:@"player_back_white"] forState:UIControlStateNormal];
    [_backButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_backButton];

    _sleepButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _sleepButton.backgroundColor = [UIColor clearColor];
    _sleepButton.titleLabel.font = [PPTheme fontOfSize:12.0];
    [_sleepButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_sleepButton addTarget:self action:@selector(sleepButtonTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_sleepButton];
    [self updateSleepButtonTitle];

    _qualityButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _qualityButton.backgroundColor = [UIColor clearColor];
    _qualityButton.titleLabel.font = [PPTheme boldFontOfSize:12.5];
    [_qualityButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_qualityButton addTarget:self action:@selector(qualityTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_qualityButton];
    [self updateQualityButton];

    _playPauseButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _playPauseButton.backgroundColor = [UIColor clearColor];
    [_playPauseButton setImage:[UIImage imageNamed:@"player_pause_white"] forState:UIControlStateNormal];
    [_playPauseButton addTarget:self action:@selector(togglePlayPause) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_playPauseButton];

    _reconnectButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _reconnectButton.backgroundColor = [UIColor clearColor];
    _reconnectButton.titleLabel.font = [PPTheme boldFontOfSize:12.5];
    [_reconnectButton setTitle:@"重连" forState:UIControlStateNormal];
    [_reconnectButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_reconnectButton addTarget:self action:@selector(reconnectTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_reconnectButton];

    _fullscreenButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _fullscreenButton.backgroundColor = [UIColor clearColor];
    [_fullscreenButton setImage:[UIImage imageNamed:@"player_fullscreen_white"] forState:UIControlStateNormal];
    [_fullscreenButton addTarget:self action:@selector(fullscreenTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_fullscreenButton];

    _statusHUD = [[PPPlayerStatusHUD alloc] initWithFrame:_playerContainer.bounds];
    _statusHUD.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    __weak PPLivePlayerViewController *hudSelf = self;
    _statusHUD.onRetry = ^{
        PPLivePlayerViewController *ss = hudSelf;
        if (ss != nil) [ss beginPlayback];
    };
    [_playerContainer addSubview:_statusHUD];
}

- (void)layoutPlayerControlsForSize:(CGSize)size {
    CGFloat width = size.width;
    CGFloat height = size.height;
    _scrimTop.frame = CGRectMake(0.0, 0.0, width, 44.0);
    _scrimBottom.frame = CGRectMake(0.0, height - 44.0, width, 44.0);
    _backButton.frame = CGRectMake(0.0, 0.0, 44.0, 44.0);
    _sleepButton.frame = CGRectMake(width - 144.0, 0.0, 60.0, 44.0);
    _qualityButton.frame = CGRectMake(width - 84.0, 0.0, 80.0, 44.0);
    _playPauseButton.frame = CGRectMake(4.0, height - 44.0, 44.0, 44.0);
    _reconnectButton.frame = CGRectMake(48.0, height - 44.0, 60.0, 44.0);
    _fullscreenButton.frame = CGRectMake(width - 44.0, height - 44.0, 44.0, 44.0);
    _statusHUD.frame = CGRectMake(0.0, 0.0, width, height);
    for (UIView *v in @[_scrimTop, _scrimBottom, _backButton, _sleepButton, _qualityButton, _playPauseButton, _reconnectButton, _fullscreenButton, _statusHUD]) {
        [_playerContainer bringSubviewToFront:v];
    }
}

- (void)updateSleepButtonTitle {
    PPSleepTimer *t = [PPSleepTimer sharedTimer];
    NSString *title = t.isActive ? [t formattedStatus] : @"定时";
    [_sleepButton setTitle:title forState:UIControlStateNormal];
    [_sleepButton setTitleColor:(t.isActive ? [PPTheme pinkColor] : [UIColor whiteColor]) forState:UIControlStateNormal];
}

- (void)sleepButtonTapped {
    [[PPSleepTimer sharedTimer] presentPickerFromView:self.view allowEndOfVideo:NO];
}

- (void)sleepTimerChanged:(NSNotification *)note {
    (void)note;
    [self updateSleepButtonTitle];
}

- (void)sleepTimerWillExit:(NSNotification *)note {
    (void)note;
    [self stopPlayerAndToken];
}

- (void)updateQualityButton {
    [_qualityButton setTitle:[NSString stringWithFormat:@"%@ ▾", PPLiveQNName(_selectedQN)] forState:UIControlStateNormal];
}

- (void)updatePlayPauseImage {
    BOOL playing = [[PPPlayerController sharedController] playing];
    [_playPauseButton setImage:[UIImage imageNamed:(playing ? @"player_pause_white" : @"player_play_white")] forState:UIControlStateNormal];
}

- (void)updateRoomInfo {
    NSString *title = [(_room.title ?: @"") length] > 0 ? _room.title : [NSString stringWithFormat:@"直播间 %lld", _roomId];
    _titleLabel.text = title;
    _ownerLabel.text = [NSString stringWithFormat:@"UP主  %@", [(_room.uname ?: @"") length] > 0 ? _room.uname : @"未知"];
    _liveStatus = (_room != nil && _room.liveStatus == 0) ? 0 : 1;
    _onlineCount = _room.online;
    NSString *area = [(_room.areaName ?: @"") length] > 0 ? _room.areaName : ([(_room.parentAreaName ?: @"") length] > 0 ? _room.parentAreaName : @"直播");
    _liveAreaText = [area copy];
    _liveDot.backgroundColor = _liveStatus == 1 ? [PPTheme pinkColor] : [PPTheme weakTextColor];
    NSMutableString *status = [NSMutableString stringWithFormat:@"%@ · %@", _liveStatus == 1 ? @"直播中" : @"未开播", area];
    if (_onlineCount > 0) [status appendFormat:@" · %@ 人气", [PPTheme countString:_onlineCount]];
    _statusLabel.text = status;
    if ([(_room.face ?: @"") length] > 0) {
        [_avatar setAvatarURLString:_room.face diameter:44.0];
    }
    UILabel *areaValue = (UILabel *)[_factsCard viewWithTag:210];
    UILabel *startValue = (UILabel *)[_factsCard viewWithTag:211];
    UILabel *roomValue = (UILabel *)[_factsCard viewWithTag:212];
    NSString *parentName = _room.parentAreaName ?: @"";
    NSString *areaName = _room.areaName ?: @"";
    NSString *areaText = parentName;
    if ([areaName length] > 0 && ![areaName isEqualToString:parentName]) {
        areaText = [parentName length] > 0 ? [NSString stringWithFormat:@"%@ · %@", parentName, areaName] : areaName;
    }
    areaValue.text = [areaText length] > 0 ? areaText : @"—";
    if (_room.liveStartTimestamp > 100000) {
        startValue.text = [PPTheme timeStringForTimestamp:_room.liveStartTimestamp];
    } else if ([(_room.liveStartTimeText ?: @"") length] > 0) {
        startValue.text = _room.liveStartTimeText;
    } else {
        startValue.text = @"—";
    }
    roomValue.text = _roomId > 0 ? [NSString stringWithFormat:@"%lld", _roomId] : @"—";
}

- (void)loadRoomMetadata {
    long long rid = _roomId;
    __weak PPLivePlayerViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPLiveRoomItem *item = [[PPLiveAPI sharedAPI] roomMetadataForRoomId:rid error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPLivePlayerViewController *ss = weakSelf;
                if (ss != nil && item != nil && ss->_roomId == rid) {
                    ss->_room = item;
                    [ss updateRoomInfo];
                }
            });
        }
    });
}

- (void)installPlayerHandlers {
    PPPlayerController *player = [PPPlayerController sharedController];
    __weak PPLivePlayerViewController *weakSelf = self;
    // Bind every handler to the current attempt generation. A late error or
    // completion from a superseded attempt (failover / manual reconnect / room
    // switch) must not clobber the newer attempt's HUD or state.
    NSUInteger generation = _startGeneration;
    player.readyHandler = ^(NSTimeInterval milliseconds) {
        (void)milliseconds;
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil || ss->_startGeneration != generation) return;
            PPLivePlayerATLog(@"LIVE_VC_READY room=%lld", ss->_roomId);
            [ss invalidatePrepareWatchdog];
            ss->_ready = YES;
            ss->_starting = NO;
            ss->_needsPlayerReset = NO;
            [ss refreshOrientationFromPlayerTrack];
            [ss->_statusHUD hide];
            [ss updatePlayPauseImage];
        });
    };
    player.errorHandler = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil || ss->_startGeneration != generation) return;
            PPLivePlayerATLog(@"LIVE_VC_ERROR room=%lld error=%@ domain=%@ code=%ld underlying=%@", ss->_roomId, [error localizedDescription] ?: @"-", error.domain ?: @"-", (long)error.code, [error.userInfo objectForKey:NSUnderlyingErrorKey] ?: @"-");
            [ss invalidatePrepareWatchdog];
            ss->_ready = NO;
            ss->_starting = NO;
            // iOS 6: once an AVPlayerItem has failed, replacing the item in place
            // can leave AVPlayer stuck (-11819) so every retry fails immediately.
            // Rebuild the AVPlayer instance before the next prepare (same guard
            // the VOD controller uses on route retry).
            ss->_needsPlayerReset = YES;
            if ([ss failoverToNextCDN]) return;
            [ss->_statusHUD showErrorText:@"直播连接中断\n点击重连"];
            [ss updatePlayPauseImage];
        });
    };
    player.timeHandler = ^(NSTimeInterval currentTime, NSTimeInterval duration, NSTimeInterval loadedFraction) {
        (void)currentTime; (void)duration; (void)loadedFraction;
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil || ss->_startGeneration != generation) return;
            if (!ss->_orientationResolved) [ss refreshOrientationFromPlayerTrack];
            [ss updatePlayPauseImage];
        });
    };
    player.completionHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil || ss->_startGeneration != generation) return;
            PPLivePlayerATLog(@"LIVE_VC_COMPLETION room=%lld", ss->_roomId);
            [ss invalidatePrepareWatchdog];
            ss->_ready = NO;
            ss->_starting = NO;
            ss->_needsPlayerReset = YES;
            [ss->_statusHUD showErrorText:@"直播已结束\n点击重连"];
            [ss updatePlayPauseImage];
        });
    };
}

- (void)clearPlayerHandlers {
    PPPlayerController *player = [PPPlayerController sharedController];
    player.readyHandler = nil;
    player.errorHandler = nil;
    player.timeHandler = nil;
    player.completionHandler = nil;
}

- (void)trackLiveRequest:(LNKTask *)task generation:(NSUInteger)requestGeneration {
    if (task == nil) return;
    BOOL shouldCancel = NO;
    [_liveRequestLock lock];
    if (requestGeneration == _startGeneration) {
        [_liveRequests addObject:task];
    } else {
        shouldCancel = YES;
    }
    [_liveRequestLock unlock];
    if (shouldCancel) [task cancel];
}

- (void)untrackLiveRequest:(LNKTask *)task {
    if (task == nil) return;
    [_liveRequestLock lock];
    [_liveRequests removeObjectIdenticalTo:task];
    [_liveRequestLock unlock];
}

- (void)cancelTrackedLiveRequests {
    [_liveRequestLock lock];
    NSArray *tasks = [_liveRequests copy];
    [_liveRequests removeAllObjects];
    [_liveRequestLock unlock];
    for (LNKTask *task in tasks) [task cancel];
}

- (void)invalidatePrepareWatchdog {
    if (_prepareWatchdog != nil) {
        [_prepareWatchdog invalidate];
        _prepareWatchdog = nil;
    }
    if (_prepareWatchdogProxy != nil) {
        _prepareWatchdogProxy.owner = nil;
        _prepareWatchdogProxy = nil;
    }
    _prepareWatchdogGeneration = nil;
}

- (void)startPrepareWatchdogForGeneration:(NSUInteger)generation {
    [self invalidatePrepareWatchdog];
    PPLivePrepareWatchdogProxy *proxy = [[PPLivePrepareWatchdogProxy alloc] init];
    proxy.owner = self;
    _prepareWatchdogProxy = proxy;
    _prepareWatchdogGeneration = @(generation);
    // Non-repeating timer targets the short-lived weak proxy, never self. iOS 6
    // compatible (no block-based timer API); the controller keeps ownership of
    // both timer and proxy and invalidates on every exit/re-entry path.
    _prepareWatchdog = [NSTimer timerWithTimeInterval:PPLivePrepareWatchdogSeconds
                                               target:proxy
                                             selector:@selector(timerFired:)
                                             userInfo:nil
                                              repeats:NO];
    [[NSRunLoop mainRunLoop] addTimer:_prepareWatchdog forMode:NSRunLoopCommonModes];
}

- (void)prepareWatchdogFiredForTimer:(NSTimer *)timer {
    if (timer != _prepareWatchdog) return;
    _prepareWatchdog = nil;
    if (_prepareWatchdogProxy != nil) {
        _prepareWatchdogProxy.owner = nil;
        _prepareWatchdogProxy = nil;
    }
    NSNumber *generationNumber = _prepareWatchdogGeneration;
    _prepareWatchdogGeneration = nil;
    if (generationNumber == nil) return;
    NSUInteger generation = (NSUInteger)[generationNumber unsignedIntegerValue];
    if (generation != _startGeneration || !_starting || _ready) return;
    PPLivePlayerATLog(@"LIVE_VC_PREPARE_TIMEOUT room=%lld generation=%lu", _roomId, (unsigned long)generation);
    _starting = NO;
    _needsPlayerReset = YES;
    [[PPPlayerController sharedController] stop];
    if ([_playbackToken length] > 0) {
        [[PPLiveProxyServer sharedServer] invalidateToken:_playbackToken];
        _playbackToken = nil;
    }
    [self updatePlayPauseImage];
    if ([self failoverToNextCDN]) return;
    [_statusHUD showErrorText:@"直播连接超时\n点击重连"];
    [self updatePlayPauseImage];
}

// Rotate the candidate list for failover/grace so every host in url_info gets
// one attempt per playback cycle; a manual reconnect/quality switch re-entry
// resets the bookkeeping and starts again from the preferred index.
- (BOOL)failoverToNextCDN {
    NSInteger count = (NSInteger)[_cdnCandidates count];
    if (count <= 0) return NO;
    if (_cdnIndex >= 0 && _cdnIndex < count) {
        [_cycleAttemptedCDNs addObject:@(_cdnIndex)];
    }
    for (NSInteger step = 1; step < count; step++) {
        NSInteger nextIndex = ((_cdnIndex + step) % count + count) % count;
        if ([_cycleAttemptedCDNs containsObject:@(nextIndex)]) continue;
        _cdnIndex = nextIndex;
        [_cycleAttemptedCDNs addObject:@(nextIndex)];
        PPLivePlayerATLog(@"LIVE_VC_FAILOVER room=%lld index=%ld of=%lu", _roomId, (long)nextIndex, (unsigned long)[_cdnCandidates count]);
        [_statusHUD showText:@"正在切换备用线路..."];
        [self startPlaybackWithQN:_selectedQN preferredCDNIndex:nextIndex];
        return YES;
    }
    return NO;
}

- (void)stopPlayerAndToken {
    [self invalidatePrepareWatchdog];
    [self cancelTrackedLiveRequests];
    _ready = NO;
    _starting = NO;
    // A failed live item can leave the shared AVPlayer stuck on iOS 6 (-11819).
    // Reset it on teardown too, so the next room/VOD controller (which starts
    // with a fresh _needsPlayerReset=NO) does not inherit the broken instance.
    if (_needsPlayerReset) {
        _needsPlayerReset = NO;
        [[PPPlayerController sharedController] resetPlayerInstance];
    }
    [[PPPlayerController sharedController] stop];
    if ([_playbackToken length] > 0) {
        [[PPLiveProxyServer sharedServer] invalidateToken:_playbackToken];
        _playbackToken = nil;
    }
    [self updatePlayPauseImage];
}

- (void)beginPlayback {
    _cdnIndex = 0;
    [_cycleAttemptedCDNs removeAllObjects];
    // 0 = 最低可用画质 (factory default); explicit tiers come from the menu.
    [self startPlaybackWithQN:[PPPreferences sharedPreferences].liveDefaultQuality];
}

- (void)startPlaybackWithQN:(NSInteger)qn {
    [self startPlaybackWithQN:qn preferredCDNIndex:0];
}

- (void)startPlaybackWithQN:(NSInteger)qn preferredCDNIndex:(NSInteger)preferredIndex {
    long long rid = _roomId;
    if (rid <= 0) {
        [_statusHUD showErrorText:@"无效的直播间\n点击重连"];
        return;
    }
    _wantsPlayback = YES;
    PPLivePlayerATLog(@"LIVE_VC_BEGIN room=%lld window=%d requested_qn=%ld cdn=%ld", rid, self.view.window != nil ? 1 : 0, (long)qn, (long)_cdnIndex);
    _startGeneration += 1;
    NSUInteger generation = _startGeneration;
    [self invalidatePrepareWatchdog];
    [self cancelTrackedLiveRequests];
    // Rebind the shared player's handlers to this attempt so a stale callback
    // from a superseded attempt (failover / manual reconnect / room switch)
    // cannot overwrite the current attempt's state or HUD.
    [self installPlayerHandlers];
    _ready = NO;
    _starting = YES;
    _orientationResolved = NO;
    // Single-player rule: tear the shared player down synchronously BEFORE any
    // async prepare below, so a late callback from the previous room/quality can
    // never start a second AVPlayer (the echo/延音 root cause).
    // If a previous item failed (or the reinstall hit the -11819 stuck state),
    // rebuild the AVPlayer instance before the next prepare; stop() alone only
    // swaps the item and is not enough on iOS 6.
    if (_needsPlayerReset) {
        _needsPlayerReset = NO;
        [[PPPlayerController sharedController] resetPlayerInstance];
    }
    [[PPPlayerController sharedController] stop];
    if ([_playbackToken length] > 0) {
        [[PPLiveProxyServer sharedServer] invalidateToken:_playbackToken];
        _playbackToken = nil;
    }
    [self updatePlayPauseImage];
    [_statusHUD showText:@"正在连接直播流..."];
    __weak PPLivePlayerViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPLiveAPI *api = [PPLiveAPI sharedAPI];
            NSError *error = nil;
            NSInteger probeQN = qn > 0 ? qn : 80;
            PPLivePlayInfo *info = [api playInfoForRoom:rid platform:@"web" qn:probeQN error:&error];
            PPLiveStreamEndpoint *ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
            if ((info.apiCode != 0 || ts == nil) && qn <= 0) {
                [NSThread sleepForTimeInterval:0.4];
                info = [api playInfoForRoom:rid platform:@"web" qn:250 error:&error];
                ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
            }
            NSArray *accept = ts != nil ? (ts.acceptQN ?: @[]) : @[];
            NSInteger chosen = PPLiveResolveQN(qn, accept);
            // Server often normalizes qn=80 directly to currentQN=250 with valid URLs;
            // only re-fetch when the returned endpoint does not already match chosen.
            if (ts != nil && ts.currentQN != chosen) {
                PPLivePlayInfo *retry = [api playInfoForRoom:rid platform:@"web" qn:chosen error:&error];
                PPLiveStreamEndpoint *retryTs = [retry endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
                if (retryTs != nil && [retryTs.urls count] > 0) {
                    info = retry;
                    ts = retryTs;
                    accept = retryTs.acceptQN ?: accept;
                }
            }
            if (info.apiCode != 0 || info.liveStatus != 1 || ts == nil || [ts.urls count] == 0) {
                [NSThread sleepForTimeInterval:0.6];
                info = [api playInfoForRoom:rid platform:@"web" qn:chosen error:&error];
                ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
                if (ts != nil && [ts.acceptQN count] > 0) accept = ts.acceptQN;
            }
            NSArray *candidates = ts != nil ? (ts.urls ?: @[]) : @[];
            NSDictionary *warmHeaders = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"};
            // Race up to 3 CDN hosts starting at preferredCDNIndex, keeping the
            // original candidate index for warmIndex/_cdnIndex. Each probe has an
            // 8.0 s budget on the 4s; a fast node still wins immediately.
            __block NSData *warmData = nil;
            __block NSString *warmFinalURL = nil;
            __block NSString *warmURL = nil;
            __block NSInteger warmIndex = -1;
            NSInteger candidateCount = (NSInteger)[candidates count];
            NSInteger probeCount = MIN(candidateCount, 3);
            NSMutableArray *raceOrder = [NSMutableArray arrayWithCapacity:(NSUInteger)MAX((NSInteger)0, probeCount)];
            for (NSInteger step = 0; step < probeCount; step++) {
                NSInteger raw = preferredIndex + step;
                NSInteger i = candidateCount > 0 ? ((raw % candidateCount) + candidateCount) % candidateCount : -1;
                if (i >= 0) [raceOrder addObject:@(i)];
            }
            if (probeCount > 0) {
                dispatch_semaphore_t raceDone = dispatch_semaphore_create(0);
                NSLock *raceLock = [[NSLock alloc] init];
                NSMutableArray *probeTasks = [NSMutableArray arrayWithCapacity:(NSUInteger)probeCount];
                __block BOOL winnerFound = NO;
                __block NSInteger pending = probeCount;
                __block BOOL signaled = NO;
                for (NSNumber *orderNumber in raceOrder) {
                    NSInteger i = [orderNumber integerValue];
                    NSString *candidate = [candidates objectAtIndex:i];
                    CFAbsoluteTime warmStart = CFAbsoluteTimeGetCurrent();
                    LNKTask *task = [api fetchDataAsyncForURL:candidate headers:warmHeaders timeout:PPLiveProbeTimeout usingLiveClient:YES completion:^(NSData *payload, LNKResponse *warmResponse, NSError *warmError) {
                        double warmMs = (CFAbsoluteTimeGetCurrent() - warmStart) * 1000.0;
                        (void)warmMs;
                        NSInteger httpStatus = warmResponse != nil ? warmResponse.statusCode : -1;
                        (void)httpStatus;
                        BOOL httpOK = (payload != nil && (warmResponse == nil || warmResponse.statusCode == 200));
                        BOOL valid = httpOK && PPLiveIsValidHLSPlaylistData(payload);
                        PPLivePlayerATLog(@"LIVE_VC_WARM room=%lld cdn_index=%ld status=%ld bytes=%lu ms=%.0f err=%@", rid, (long)i,
                                          (long)httpStatus, (unsigned long)[payload length], warmMs,
                                          warmError != nil ? [warmError localizedDescription] : @"none");
                        if (httpOK && !valid) {
                            PPLivePlayerATLog(@"LIVE_VC_WARM_INVALID room=%lld cdn_index=%ld status=%ld bytes=%lu", rid, (long)i, (long)httpStatus, (unsigned long)[payload length]);
                        }
                        NSArray *toCancel = nil;
                        BOOL shouldSignal = NO;
                        [raceLock lock];
                        pending -= 1;
                        if (valid && !winnerFound) {
                            winnerFound = YES;
                            warmData = payload;
                            warmFinalURL = warmResponse.finalURL != nil ? warmResponse.finalURL : candidate;
                            warmURL = candidate;
                            warmIndex = i;
                            toCancel = [probeTasks copy];
                            if (!signaled) { signaled = YES; shouldSignal = YES; }
                        } else if (pending <= 0 && !signaled) {
                            signaled = YES;
                            shouldSignal = YES;
                        }
                        [raceLock unlock];
                        for (LNKTask *other in toCancel) {
                            [other cancel];
                        }
                        if (shouldSignal) dispatch_semaphore_signal(raceDone);
                    }];
                    if (task != nil) {
                        [weakSelf trackLiveRequest:task generation:generation];
                        [raceLock lock];
                        [probeTasks addObject:task];
                        BOOL alreadyWon = winnerFound;
                        [raceLock unlock];
                        if (alreadyWon) [task cancel];
                    } else {
                        BOOL shouldSignal = NO;
                        [raceLock lock];
                        pending -= 1;
                        if (pending <= 0 && !signaled) { signaled = YES; shouldSignal = YES; }
                        [raceLock unlock];
                        if (shouldSignal) dispatch_semaphore_signal(raceDone);
                    }
                }
                dispatch_semaphore_wait(raceDone, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(PPLiveRaceWaitSeconds * NSEC_PER_SEC)));
                [raceLock lock];
                NSArray *remaining = [probeTasks copy];
                [raceLock unlock];
                for (LNKTask *t in remaining) {
                    [t cancel];
                }
                for (LNKTask *t in probeTasks) {
                    [weakSelf untrackLiveRequest:t];
                }
            }
            // Grace pass: try not-yet-raced hosts first for >3 candidates;
            // otherwise walk at most two distinct hosts from preferredCDNIndex.
            // Each attempt is cancellable and honours generation/wants/visible.
            if ([warmData length] == 0 && candidateCount > 0) {
                NSMutableArray *graceOrder = [NSMutableArray array];
                if (candidateCount > 3) {
                    for (NSInteger step = 0; step < candidateCount; step++) {
                        NSInteger raw = preferredIndex + step;
                        NSInteger i = ((raw % candidateCount) + candidateCount) % candidateCount;
                        if ([raceOrder containsObject:@(i)]) continue;
                        [graceOrder addObject:@(i)];
                    }
                } else {
                    NSInteger graceCount = MIN(candidateCount, 2);
                    for (NSInteger step = 0; step < graceCount; step++) {
                        NSInteger raw = preferredIndex + step;
                        NSInteger i = ((raw % candidateCount) + candidateCount) % candidateCount;
                        if (![graceOrder containsObject:@(i)]) [graceOrder addObject:@(i)];
                    }
                }
                for (NSNumber *graceNumber in graceOrder) {
                    PPLivePlayerViewController *guardSelf = weakSelf;
                    if (guardSelf == nil || generation != guardSelf->_startGeneration || !guardSelf->_wantsPlayback || !guardSelf->_visible) break;
                    NSInteger i = [graceNumber integerValue];
                    NSString *candidate = [candidates objectAtIndex:i];
                    dispatch_semaphore_t graceDone = dispatch_semaphore_create(0);
                    __block NSData *gracePayload = nil;
                    __block LNKResponse *graceResponse = nil;
                    __block NSError *graceError = nil;
                    LNKTask *graceTask = [api fetchDataAsyncForURL:candidate headers:warmHeaders timeout:PPLiveGraceTimeout usingLiveClient:YES completion:^(NSData *payload, LNKResponse *response, NSError *error) {
                        gracePayload = payload;
                        graceResponse = response;
                        graceError = error;
                        dispatch_semaphore_signal(graceDone);
                    }];
                    if (graceTask == nil) continue;
                    [guardSelf trackLiveRequest:graceTask generation:generation];
                    long waitedGrace = 0;
                    BOOL graceAborted = NO;
                    while (dispatch_semaphore_wait(graceDone, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC)) != 0) {
                        waitedGrace += 100;
                        guardSelf = weakSelf;
                        if (guardSelf == nil || generation != guardSelf->_startGeneration || !guardSelf->_wantsPlayback || !guardSelf->_visible) {
                            graceAborted = YES;
                            [graceTask cancel];
                            break;
                        }
                        if (waitedGrace > (long long)((PPLiveGraceTimeout + 1.5) * 1000.0)) {
                            [graceTask cancel];
                            if (graceError == nil) {
                                graceError = [NSError errorWithDomain:@"PPLive" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"live fetch timed out"}];
                            }
                            break;
                        }
                    }
                    [weakSelf untrackLiveRequest:graceTask];
                    guardSelf = weakSelf;
                    if (graceAborted || guardSelf == nil || generation != guardSelf->_startGeneration || !guardSelf->_wantsPlayback || !guardSelf->_visible) break;
                    NSInteger graceStatus = graceResponse != nil ? graceResponse.statusCode : -1;
                    (void)graceStatus;
                    BOOL graceOK = ([gracePayload length] > 0 && (graceResponse == nil || graceResponse.statusCode == 200));
                    BOOL graceValid = graceOK && PPLiveIsValidHLSPlaylistData(gracePayload);
                    if (graceOK && !graceValid) {
                        PPLivePlayerATLog(@"LIVE_VC_WARM_INVALID room=%lld cdn_index=%ld status=%ld bytes=%lu", rid, (long)i, (long)graceStatus, (unsigned long)[gracePayload length]);
                    }
                    PPLivePlayerATLog(@"LIVE_VC_WARM_GRACE room=%lld cdn_index=%ld status=%ld bytes=%lu err=%@", rid, (long)i, (long)graceStatus,
                                      (unsigned long)[gracePayload length], graceError != nil ? [graceError localizedDescription] : @"none");
                    if (graceValid) {
                        warmData = gracePayload;
                        warmFinalURL = graceResponse.finalURL != nil ? graceResponse.finalURL : candidate;
                        warmURL = candidate;
                        warmIndex = i;
                        break;
                    }
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPLivePlayerViewController *ss = weakSelf;
                if (ss == nil || generation != ss->_startGeneration || !ss->_wantsPlayback) return;
                // Not on screen yet (the round trip beat viewDidAppear), or never
                // will be: a push+pop inside one run loop makes UIKit skip
                // viewWillDisappear, so a discarded controller still has
                // _wantsPlayback=YES and would otherwise seed the shared proxy and
                // compete with the room that is actually playing.
                // Do not run any side effects here, but release the attempt so
                // viewDidAppear's restart condition fires instead of leaving the
                // HUD spinning forever on _starting=YES (the original stall).
                if (!ss->_visible) {
                    ss->_starting = NO;
                    ss->_wantsPlayback = NO;
                    return;
                }
                PPLivePlayerATLog(@"LIVE_VC_PLAYINFO room=%lld code=%ld live=%ld ts=%d qn=%ld accept=%lu warm_cdn=%ld", rid,
                                  (long)info.apiCode, (long)info.liveStatus, ts != nil ? 1 : 0, (long)chosen,
                                  (unsigned long)[accept count], (long)warmIndex);
                if (info.apiCode != 0 || info.liveStatus != 1 || ts == nil || [candidates count] == 0) {
                    ss->_starting = NO;
                    ss->_ready = NO;
                    [ss->_statusHUD showErrorText:@"直播未开播或取流失败\n点击重试"];
                    [ss updatePlayPauseImage];
                    return;
                }
                // Do not install the quality menu / selected tier until a valid
                // stream actually exists. A failed warm-up keeps the last working
                // tier list and label untouched.
                if ([warmData length] == 0 || [warmURL length] == 0) {
                    ss->_starting = NO;
                    ss->_ready = NO;
                    [ss->_statusHUD showErrorText:@"直播连接失败\n点击重连"];
                    [ss updatePlayPauseImage];
                    return;
                }
                ss->_availableQNs = [ss sortedQNs:([accept count] > 0 ? accept : @[@(chosen)])];
                ss->_selectedQN = chosen;
                ss->_lastGoodQN = chosen;
                [ss updateQualityButton];
                ss->_cdnCandidates = candidates;
                ss->_cdnIndex = warmIndex >= 0 ? warmIndex : 0;
                NSDictionary *session = [[PPLiveProxyServer sharedServer] registerUpstreamPlaylistURL:warmURL
                                                                                              headers:warmHeaders
                                                                                               roomId:[NSString stringWithFormat:@"%lld", rid]];
                NSString *token = [session objectForKey:@"token"];
                NSString *localURL = [session objectForKey:@"localURL"];
                if ([token length] == 0 || [localURL length] == 0) {
                    ss->_starting = NO;
                    ss->_ready = NO;
                    [ss->_statusHUD showErrorText:@"直播代理启动失败\n点击重连"];
                    return;
                }
                ss->_playbackToken = [token copy];
                [[PPLiveProxyServer sharedServer] seedPlaylistCacheForToken:token data:warmData finalURL:warmFinalURL];
                PPLivePlayerATLog(@"LIVE_VC_PREPARE room=%lld qn=%ld cdn=%ld token_len=%lu", rid, (long)chosen,
                                  (long)ss->_cdnIndex, (unsigned long)[token length]);
                NSString *hudText = (qn > 0 && chosen != qn)
                    ? [NSString stringWithFormat:@"正在切换%@...", PPLiveQNName(chosen)]
                    : [NSString stringWithFormat:@"正在起播%@...", PPLiveQNName(chosen)];
                [ss->_statusHUD showText:hudText];
                [[PPPlayerController sharedController] prepareWithURL:[NSURL URLWithString:localURL]
                                                              autoplay:YES
                                                              mediaTag:[NSString stringWithFormat:@"live:%lld", rid]];
                ss->_starting = YES;
                [ss startPrepareWatchdogForGeneration:generation];
                [ss updatePlayPauseImage];
            });
        }
    });
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self installPlayerHandlers];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    _visible = YES;
    PPLivePlayerATLog(@"LIVE_VC_APPEAR room=%lld window=%d ready=%d starting=%d wants=%d", _roomId, self.view.window != nil ? 1 : 0, _ready ? 1 : 0, _starting ? 1 : 0, _wantsPlayback ? 1 : 0);
    // Playback starts at t=0 in viewDidLoad (concurrent with the H5 metadata
    // request); only kick it off here when nothing is in flight yet.
    if (!_ready && !_starting && !_wantsPlayback) {
        _wantsPlayback = YES;
        [self beginPlayback];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    _visible = NO;
    _wantsPlayback = NO;
    _pendingForegroundResume = NO;
    if (_isFullscreenMode) [self exitFullscreen];
    _startGeneration += 1;
    [self stopPlayerAndToken];
    [self clearPlayerHandlers];
    [[PPPlayerController sharedController] detachPlayerLayer];
}

- (void)dealloc {
    [self invalidatePrepareWatchdog];
    [self cancelTrackedLiveRequests];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)appDidEnterBackground:(NSNotification *)notification {
    (void)notification;
    if (!_visible) return;
    _pendingForegroundResume = _wantsPlayback;
    _wantsPlayback = NO;
    _startGeneration += 1;
    if (_isFullscreenMode) [self exitFullscreen];
    [self stopPlayerAndToken];
    [_statusHUD hide];
}

- (void)appDidBecomeActive:(NSNotification *)notification {
    (void)notification;
    if (_visible && _pendingForegroundResume && !_ready && !_starting) {
        _pendingForegroundResume = NO;
        [self beginPlayback];
    }
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
}

- (void)backTapped {
    if (_isFullscreenMode) { [self exitFullscreen]; return; }
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)togglePlayPause {
    if (!_ready) return;
    [[PPPlayerController sharedController] togglePlayPause];
    [self updatePlayPauseImage];
}

- (void)reconnectTapped {
    _cdnIndex = 0;
    [_cycleAttemptedCDNs removeAllObjects];
    [self startPlaybackWithQN:_selectedQN];
}

- (void)qualityTapped {
    if ([_availableQNs count] == 0) return;
    if (_qualityMenu != nil) {
        [_qualityMenu removeFromSuperview];
        _qualityMenu = nil;
    }
    PPQualityMenuView *menu = [[PPQualityMenuView alloc] initWithQualities:_availableQNs current:_selectedQN];
    menu.qualityTitleBlock = ^NSString *(NSInteger quality) {
        return PPLiveQNName(quality);
    };
    _qualityMenu = menu;
    __weak PPLivePlayerViewController *weakSelf = self;
    menu.onSelect = ^(NSInteger quality) {
        PPLivePlayerViewController *ss = weakSelf;
        if (ss == nil) return;
        [ss selectQuality:quality];
    };
    menu.onDismiss = ^{
        PPLivePlayerViewController *ss = weakSelf;
        if (ss != nil) ss->_qualityMenu = nil;
    };
    if (_isFullscreenMode && _fullscreenOverlay != nil) {
        [menu showInView:_fullscreenOverlay];
    } else {
        [menu showInView:_playerContainer];
    }
}

- (void)selectQuality:(NSInteger)quality {
    if (quality == _selectedQN) return;
    if (![_availableQNs containsObject:@(quality)]) return;
    _cdnIndex = 0;
    [_cycleAttemptedCDNs removeAllObjects];
    [self startPlaybackWithQN:quality];
}

- (BOOL)playerTrackIndicatesPortrait:(BOOL *)outKnown {
    if (outKnown) *outKnown = NO;
    AVPlayerItem *item = [PPPlayerController sharedController].player.currentItem;
    if (item == nil) return NO;
    // iOS 6: item.tracks contains AVPlayerItemTrack objects; the underlying
    // AVAssetTrack (with naturalSize / preferredTransform) is `.assetTrack`.
    @try {
        AVAssetTrack *videoTrack = nil;
        for (id rawTrack in item.tracks) {
            AVAssetTrack *track = nil;
            if ([rawTrack isKindOfClass:[AVPlayerItemTrack class]]) {
                AVPlayerItemTrack *itemTrack = (AVPlayerItemTrack *)rawTrack;
                if ([itemTrack respondsToSelector:@selector(assetTrack)]) {
                    track = [itemTrack performSelector:@selector(assetTrack)];
                }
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
    }
    return NO;
}

- (void)refreshOrientationFromPlayerTrack {
    BOOL known = NO;
    BOOL portrait = [self playerTrackIndicatesPortrait:&known];
    if (!known) return;
    _orientationResolved = YES;
    if (portrait != _isPortraitVideo) {
        PPLivePlayerATLog(@"LIVE_VC_ORIENTATION room=%lld portrait=%d", _roomId, portrait ? 1 : 0);
        [self applyPortraitState:portrait];
    }
}

- (void)applyFullscreenOverlayGeometryForPortrait:(BOOL)portrait window:(UIWindow *)window {
    if (_fullscreenOverlay == nil || window == nil) return;
    if (portrait) {
        _fullscreenOverlay.transform = CGAffineTransformIdentity;
        _fullscreenOverlay.frame = window.bounds;
    } else {
        _fullscreenOverlay.bounds = CGRectMake(0.0, 0.0, 480.0, 320.0);
        _fullscreenOverlay.center = window.center;
        _fullscreenOverlay.transform = CGAffineTransformMakeRotation(M_PI_2);
    }
}

- (void)applyPortraitState:(BOOL)portrait {
    _isPortraitVideo = portrait;
    if (_isFullscreenMode && _fullscreenOverlay != nil) {
        if (_qualityMenu != nil) {
            [_qualityMenu removeFromSuperview];
            _qualityMenu = nil;
        }
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        [self applyFullscreenOverlayGeometryForPortrait:portrait window:window];
        _playerContainer.transform = CGAffineTransformIdentity;
        _playerContainer.frame = _fullscreenOverlay.bounds;
        [self layoutPlayerControlsForSize:_fullscreenOverlay.bounds.size];
        [[PPPlayerController sharedController] layoutPlayerLayerInView:_playerContainer];
        return;
    }
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    CGFloat playerHeight = portrait ? PPLivePortraitPlayerHeight : floor(width * 9.0 / 16.0);
    _playerContainer.transform = CGAffineTransformIdentity;
    _playerContainer.frame = CGRectMake(0.0, 0.0, width, playerHeight);
    _infoContainer.frame = CGRectMake(0.0, playerHeight, width, MAX(0.0, bounds.size.height - playerHeight));
    _infoContainer.contentSize = CGSizeMake(width, PPLiveInfoContentHeight);
    [self layoutPlayerControlsForSize:_playerContainer.bounds.size];
    [[PPPlayerController sharedController] layoutPlayerLayerInView:_playerContainer];
    [self.view setNeedsLayout];
}

- (void)fullscreenTapped {
    if (_isFullscreenMode) [self exitFullscreen];
    else [self enterFullscreen];
}

- (void)enterFullscreen {
    if (_isFullscreenMode) return;
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    if (window == nil) return;
    if (!_orientationResolved) [self refreshOrientationFromPlayerTrack];
    _fullscreenOverlay = [[UIView alloc] initWithFrame:CGRectZero];
    _fullscreenOverlay.backgroundColor = [PPTheme playerBackground];
    [self applyFullscreenOverlayGeometryForPortrait:_isPortraitVideo window:window];
    [window addSubview:_fullscreenOverlay];
    [_playerContainer removeFromSuperview];
    _playerContainer.transform = CGAffineTransformIdentity;
    _playerContainer.frame = _fullscreenOverlay.bounds;
    [_fullscreenOverlay addSubview:_playerContainer];
    _isFullscreenMode = YES;
    [self layoutPlayerControlsForSize:_fullscreenOverlay.bounds.size];
    [[PPPlayerController sharedController] layoutPlayerLayerInView:_playerContainer];
    [[UIApplication sharedApplication] setStatusBarHidden:YES withAnimation:UIStatusBarAnimationNone];
    if (self.navigationController != nil) [self.navigationController setNavigationBarHidden:YES animated:NO];
    [_fullscreenButton setImage:[UIImage imageNamed:@"player_fullscreen_exit_white"] forState:UIControlStateNormal];
}

- (void)exitFullscreen {
    if (!_isFullscreenMode) return;
    if (_qualityMenu != nil) {
        [_qualityMenu removeFromSuperview];
        _qualityMenu = nil;
    }
    [_playerContainer removeFromSuperview];
    _playerContainer.transform = CGAffineTransformIdentity;
    [self.view addSubview:_playerContainer];
    [_fullscreenOverlay removeFromSuperview];
    _fullscreenOverlay = nil;
    _isFullscreenMode = NO;
    [self applyPortraitState:_isPortraitVideo];
    [[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:UIStatusBarAnimationNone];
    if (self.navigationController != nil) {
        [self.navigationController setNavigationBarHidden:YES animated:NO];
        [self.navigationController.view setNeedsLayout];
        [self.navigationController.view layoutIfNeeded];
    }
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    [_fullscreenButton setImage:[UIImage imageNamed:@"player_fullscreen_white"] forState:UIControlStateNormal];
}

@end

@implementation PPLivePrepareWatchdogProxy

- (void)timerFired:(NSTimer *)timer {
    PPLivePlayerViewController *owner = self.owner;
    if (owner != nil) [owner prepareWatchdogFiredForTimer:timer];
}

@end
