#import "PPLivePlayerViewController.h"
#import "PPLiveAPI.h"
#import "PPLiveProxyServer.h"
#import "PPPlayerController.h"
#import "PPPlayerStatusHUD.h"
#import "PPImageView.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPTheme.h"
#import "PPAPIConstants.h"
#import "LegacyNetworkKit.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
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

static NSString *PPLiveQNName(NSInteger qn) {
    switch (qn) {
        case 80: return @"流畅";
        case 150: return @"高清";
        case 250: return @"超清";
        case 400: return @"蓝光";
        case 10000: return @"原画";
        case 64: return @"720P";
        case 16: return @"360P";
        default: return [NSString stringWithFormat:@"Q%ld", (long)qn];
    }
}

static NSInteger PPLivePreferredQN(NSArray *accept) {
    if ([accept containsObject:@250]) return 250;
    if ([accept containsObject:@10000]) return 10000;
    if ([accept containsObject:@400]) return 400;
    if ([accept count] > 0) return [[accept objectAtIndex:0] integerValue];
    return 250;
}

@implementation PPLivePlayerViewController {
    UIView *_playerContainer;
    UIView *_infoContainer;
    UIView *_infoCard;
    UIView *_fullscreenOverlay;
    UIView *_liveDot;
    UIImageView *_scrimTop;
    UIImageView *_scrimBottom;
    UIButton *_backButton;
    UIButton *_qualityButton;
    UIButton *_playPauseButton;
    UIButton *_reconnectButton;
    UIButton *_fullscreenButton;
    PPPlayerStatusHUD *_statusHUD;
    PPImageView *_avatar;
    UILabel *_titleLabel;
    UILabel *_ownerLabel;
    UILabel *_statusLabel;
    UILabel *_hintLabel;
    UILabel *_footnoteLabel;
    PPLiveRoomItem *_room;
    long long _roomId;
    NSString *_playbackToken;
    NSArray *_availableQNs;
    NSInteger _selectedQN;
    NSUInteger _startGeneration;
    BOOL _ready;
    BOOL _starting;
    BOOL _wantsPlayback;
    BOOL _visible;
    BOOL _isFullscreenMode;
    BOOL _pendingForegroundResume;
}

- (instancetype)initWithRoom:(PPLiveRoomItem *)room {
    self = [super init];
    if (self) {
        _room = room;
        _roomId = room != nil ? room.roomId : 0;
        _selectedQN = 250;
        _availableQNs = @[@250];
        _startGeneration = 0;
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
        _startGeneration = 0;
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

    _infoContainer = [[UIView alloc] initWithFrame:CGRectMake(0.0, playerHeight, width, bounds.size.height - playerHeight)];
    _infoContainer.backgroundColor = [PPTheme groupBackground];
    [self.view addSubview:_infoContainer];
    _infoCard = [[UIView alloc] initWithFrame:CGRectMake(12.0, 10.0, width - 24.0, 92.0)];
    _infoCard.backgroundColor = [UIColor whiteColor];
    _infoCard.layer.borderWidth = 0.5;
    _infoCard.layer.borderColor = [PPTheme separatorColor].CGColor;
    [_infoContainer addSubview:_infoCard];
    CGFloat cardW = width - 24.0;
    _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(12.0, 14.0, 44.0, 44.0)];
    [_infoCard addSubview:_avatar];
    _titleLabel = [PPTheme labelWithFrame:CGRectMake(68.0, 8.0, cardW - 80.0, 40.0)
                                     font:[PPTheme boldFontOfSize:14.5]
                                    color:[PPTheme textColor]];
    _titleLabel.numberOfLines = 2;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_infoCard addSubview:_titleLabel];
    _ownerLabel = [PPTheme labelWithFrame:CGRectMake(68.0, 48.0, cardW - 80.0, 17.0)
                                     font:[PPTheme fontOfSize:11.5]
                                    color:[PPTheme secondaryTextColor]];
    _ownerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_infoCard addSubview:_ownerLabel];
    _liveDot = [[UIView alloc] initWithFrame:CGRectMake(68.0, 74.0, 6.0, 6.0)];
    _liveDot.backgroundColor = [PPTheme pinkColor];
    [_infoCard addSubview:_liveDot];
    _statusLabel = [PPTheme labelWithFrame:CGRectMake(78.0, 68.0, cardW - 90.0, 17.0)
                                      font:[PPTheme fontOfSize:10.5]
                                     color:[PPTheme weakTextColor]];
    _statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_infoCard addSubview:_statusLabel];
    _hintLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 112.0, width - 32.0, 18.0)
                                    font:[PPTheme fontOfSize:11.0]
                                   color:[PPTheme secondaryTextColor]];
    _hintLabel.textAlignment = NSTextAlignmentCenter;
    _hintLabel.text = @"暂停 / 重连 / 清晰度循环 / 全屏";
    [_infoContainer addSubview:_hintLabel];
    _footnoteLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 136.0, width - 32.0, 18.0)
                                        font:[PPTheme fontOfSize:10.5]
                                       color:[PPTheme weakTextColor]];
    _footnoteLabel.textAlignment = NSTextAlignmentCenter;
    _footnoteLabel.text = @"只读直播 PoC · 无弹幕 / 无聊天室 / 无礼物";
    [_infoContainer addSubview:_footnoteLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidEnterBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(appDidBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self updateRoomInfo];
    if (_room == nil) [self loadRoomMetadata];
}

- (void)buildPlayerControls {
    UIImage *topScrim = [UIImage imageNamed:@"player_scrim_top"];
    _scrimTop = [[UIImageView alloc] initWithImage:topScrim];
    _scrimTop.contentMode = UIViewContentModeScaleToFill;
    _scrimTop.userInteractionEnabled = NO;
    [_playerContainer addSubview:_scrimTop];
    UIImage *bottomScrim = [UIImage imageNamed:@"player_scrim_bottom"];
    _scrimBottom = [[UIImageView alloc] initWithImage:bottomScrim];
    _scrimBottom.contentMode = UIViewContentModeScaleToFill;
    _scrimBottom.userInteractionEnabled = NO;
    [_playerContainer addSubview:_scrimBottom];

    _backButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _backButton.backgroundColor = [UIColor clearColor];
    [_backButton setImage:[UIImage imageNamed:@"player_back_white"] forState:UIControlStateNormal];
    [_backButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [_playerContainer addSubview:_backButton];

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
    _qualityButton.frame = CGRectMake(width - 78.0, 0.0, 74.0, 44.0);
    _playPauseButton.frame = CGRectMake(4.0, height - 44.0, 44.0, 44.0);
    _reconnectButton.frame = CGRectMake(48.0, height - 44.0, 56.0, 44.0);
    _fullscreenButton.frame = CGRectMake(width - 44.0, height - 44.0, 44.0, 44.0);
    _statusHUD.frame = CGRectMake(0.0, 0.0, width, height);
    for (UIView *v in @[_scrimTop, _scrimBottom, _backButton, _qualityButton, _playPauseButton, _reconnectButton, _fullscreenButton, _statusHUD]) {
        [_playerContainer bringSubviewToFront:v];
    }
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
    NSString *area = [(_room.areaName ?: @"") length] > 0 ? _room.areaName : ([(_room.parentAreaName ?: @"") length] > 0 ? _room.parentAreaName : @"直播");
    BOOL live = (_room.liveStatus != 0);
    _liveDot.backgroundColor = live ? [PPTheme pinkColor] : [PPTheme weakTextColor];
    NSMutableString *status = [NSMutableString stringWithFormat:@"%@ · %@", live ? @"直播中" : @"未开播", area];
    if (_room.online > 0) [status appendFormat:@" · %@ 人气", [PPTheme countString:_room.online]];
    _statusLabel.text = status;
    if ([(_room.face ?: @"") length] > 0) {
        [_avatar setAvatarURLString:_room.face diameter:44.0];
    }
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
    player.readyHandler = ^(NSTimeInterval milliseconds) {
        (void)milliseconds;
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil) return;
            PPLivePlayerATLog(@"LIVE_VC_READY room=%lld", ss->_roomId);
            ss->_ready = YES;
            ss->_starting = NO;
            [ss->_statusHUD hide];
            [ss updatePlayPauseImage];
        });
    };
    player.errorHandler = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil) return;
            PPLivePlayerATLog(@"LIVE_VC_ERROR room=%lld error=%@ domain=%@ code=%ld underlying=%@", ss->_roomId, [error localizedDescription] ?: @"-", error.domain ?: @"-", (long)error.code, [error.userInfo objectForKey:NSUnderlyingErrorKey] ?: @"-");
            ss->_ready = NO;
            ss->_starting = NO;
            [ss->_statusHUD showErrorText:@"直播连接中断\n点击重连"];
            [ss updatePlayPauseImage];
        });
    };
    player.timeHandler = ^(NSTimeInterval currentTime, NSTimeInterval duration, NSTimeInterval loadedFraction) {
        (void)currentTime; (void)duration; (void)loadedFraction;
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss != nil) [ss updatePlayPauseImage];
        });
    };
    player.completionHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            PPLivePlayerViewController *ss = weakSelf;
            if (ss == nil) return;
            PPLivePlayerATLog(@"LIVE_VC_COMPLETION room=%lld", ss->_roomId);
            ss->_ready = NO;
            ss->_starting = NO;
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

- (void)stopPlayerAndToken {
    _ready = NO;
    _starting = NO;
    [[PPPlayerController sharedController] stop];
    if ([_playbackToken length] > 0) {
        [[PPLiveProxyServer sharedServer] invalidateToken:_playbackToken];
        _playbackToken = nil;
    }
    [self updatePlayPauseImage];
}

- (void)beginPlayback {
    long long rid = _roomId;
    if (rid <= 0) {
        [_statusHUD showErrorText:@"无效的直播间\n点击重连"];
        return;
    }
    _wantsPlayback = YES;
    PPLivePlayerATLog(@"LIVE_VC_BEGIN room=%lld window=%d qn=%ld", rid, self.view.window != nil ? 1 : 0, (long)_selectedQN);
    _startGeneration += 1;
    NSUInteger generation = _startGeneration;
    _ready = NO;
    _starting = YES;
    [[PPPlayerController sharedController] stop];
    if ([_playbackToken length] > 0) {
        [[PPLiveProxyServer sharedServer] invalidateToken:_playbackToken];
        _playbackToken = nil;
    }
    [self updatePlayPauseImage];
    [_statusHUD showText:@"正在连接直播..."];
    NSInteger requestedQN = _selectedQN;
    __weak PPLivePlayerViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPLiveAPI *api = [PPLiveAPI sharedAPI];
            NSError *error = nil;
            PPLivePlayInfo *info = [api playInfoForRoom:rid platform:@"web" qn:requestedQN error:&error];
            PPLiveStreamEndpoint *ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
            NSArray *accept = ts != nil ? (ts.acceptQN ?: @[]) : @[];
            NSInteger chosen = requestedQN;
            if ([accept count] > 0 && ![accept containsObject:@(chosen)]) {
                chosen = PPLivePreferredQN(accept);
                info = [api playInfoForRoom:rid platform:@"web" qn:chosen error:&error];
                ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
                accept = ts != nil ? (ts.acceptQN ?: accept) : accept;
            }
            if (info.apiCode != 0 || info.liveStatus != 1 || ts == nil || [ts.urls count] == 0) {
                // One quiet retry for a transient API timeout / risk-control blip.
                [NSThread sleepForTimeInterval:0.6];
                info = [api playInfoForRoom:rid platform:@"web" qn:chosen error:&error];
                ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
                if (ts != nil && [ts.acceptQN count] > 0) accept = ts.acceptQN;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPLivePlayerViewController *ss = weakSelf;
                if (ss == nil || generation != ss->_startGeneration || !ss->_wantsPlayback || !ss->_visible) return;
                ss->_starting = NO;
                PPLivePlayerATLog(@"LIVE_VC_PLAYINFO room=%lld code=%ld live=%ld ts=%d qn=%ld accept=%lu", rid, (long)info.apiCode, (long)info.liveStatus, ts != nil ? 1 : 0, (long)chosen, (unsigned long)[accept count]);
                if (info.apiCode != 0 || info.liveStatus != 1 || ts == nil || [ts.urls count] == 0) {
                    ss->_ready = NO;
                    [ss->_statusHUD showErrorText:@"直播未开播或取流失败\n点击重试"];
                    [ss updatePlayPauseImage];
                    return;
                }
                NSArray *qns = [accept count] > 0 ? accept : @[@(chosen)];
                ss->_availableQNs = [ss sortedQNs:qns];
                ss->_selectedQN = chosen;
                [ss updateQualityButton];
                NSDictionary *session = [[PPLiveProxyServer sharedServer] registerUpstreamPlaylistURL:[ts.urls objectAtIndex:0]
                                                                                              headers:@{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"}
                                                                                               roomId:[NSString stringWithFormat:@"%lld", rid]];
                NSString *token = [session objectForKey:@"token"];
                NSString *localURL = [session objectForKey:@"localURL"];
                if ([token length] == 0 || [localURL length] == 0) {
                    ss->_ready = NO;
                    [ss->_statusHUD showErrorText:@"直播代理启动失败\n点击重连"];
                    return;
                }
                ss->_playbackToken = [token copy];
                PPLivePlayerATLog(@"LIVE_VC_PREPARE room=%lld token_len=%lu local=%@", rid, (unsigned long)[token length], localURL);
                // Warm the CDN path (DNS/TLS + edge playlist) on the same media
                // client before handing the local URL to AVPlayer. Without this
                // the first cold playlist fetch can take ~10 s and iOS 6 AVPlayer
                // gives up (AVFoundationErrorDomain -11800 / -11819).
                NSString *upstreamURL = [ts.urls objectAtIndex:0];
                NSDictionary *warmHeaders = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"};
                dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    @autoreleasepool {
                        LNKResponse *warmResponse = nil;
                        NSError *warmError = nil;
                        CFAbsoluteTime warmStart = CFAbsoluteTimeGetCurrent();
                        NSData *warmData = [[PPLiveAPI sharedAPI] fetchDataForURL:upstreamURL headers:warmHeaders timeout:12.0 response:&warmResponse error:&warmError];
                        double warmMs = (CFAbsoluteTimeGetCurrent() - warmStart) * 1000.0;
                        (void)warmMs;
                        (void)warmData;
                        PPLivePlayerATLog(@"LIVE_VC_WARM room=%lld status=%ld bytes=%lu ms=%.0f error=%@", rid, (long)(warmResponse != nil ? warmResponse.statusCode : -1), (unsigned long)[warmData length], warmMs, warmError != nil ? [warmError localizedDescription] : @"none");
                        dispatch_async(dispatch_get_main_queue(), ^{
                            PPLivePlayerViewController *ss2 = weakSelf;
                            if (ss2 == nil || generation != ss2->_startGeneration || !ss2->_wantsPlayback || !ss2->_visible) return;
                            [ss2->_statusHUD showText:@"正在起播直播..."];
                            [[PPPlayerController sharedController] prepareWithURL:[NSURL URLWithString:localURL]
                                                                          autoplay:YES
                                                                          mediaTag:[NSString stringWithFormat:@"live:%lld", rid]];
                            [ss2 updatePlayPauseImage];
                        });
                    }
                });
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
    if (!_ready && !_starting) {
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
    [self beginPlayback];
}

- (void)qualityTapped {
    if ([_availableQNs count] <= 1) return;
    NSUInteger index = [_availableQNs indexOfObject:@(_selectedQN)];
    if (index == NSNotFound) index = 0;
    NSUInteger next = (index + 1) % [_availableQNs count];
    NSInteger nextQN = [[_availableQNs objectAtIndex:next] integerValue];
    _selectedQN = nextQN;
    [self updateQualityButton];
    [self beginPlayback];
}

- (void)fullscreenTapped {
    if (_isFullscreenMode) [self exitFullscreen];
    else [self enterFullscreen];
}

- (void)enterFullscreen {
    if (_isFullscreenMode) return;
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    if (window == nil) return;
    _fullscreenOverlay = [[UIView alloc] initWithFrame:CGRectZero];
    _fullscreenOverlay.backgroundColor = [PPTheme playerBackground];
    _fullscreenOverlay.bounds = CGRectMake(0.0, 0.0, 480.0, 320.0);
    _fullscreenOverlay.center = window.center;
    _fullscreenOverlay.transform = CGAffineTransformMakeRotation(M_PI_2);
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
    [_playerContainer removeFromSuperview];
    _playerContainer.transform = CGAffineTransformIdentity;
    [self.view addSubview:_playerContainer];
    [_fullscreenOverlay removeFromSuperview];
    _fullscreenOverlay = nil;
    _isFullscreenMode = NO;
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    _playerContainer.frame = CGRectMake(0.0, 0.0, width, floor(width * 9.0 / 16.0));
    [self layoutPlayerControlsForSize:_playerContainer.bounds.size];
    [[PPPlayerController sharedController] layoutPlayerLayerInView:_playerContainer];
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
