#import "RRNowPlayingViewController.h"
#import "RRTheme.h"
#import "RRAudioEngine.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRStreamRelay.h"
#import "RRImageCache.h"
#import <MediaPlayer/MediaPlayer.h>

@interface RRNowPlayingViewController () <UIActionSheetDelegate> {
	UIImageView *_backdropView;
	UIImageView *_artworkView;
	UIImageView *_ledView;
	UILabel *_signalLabel;
	UILabel *_trackLabel;
	UIImageView *_deckView;
	UIButton *_favBtn;
	UIButton *_sleepBtn;
	UIButton *_infoBtn;
	UIButton *_prevBtn;
	UIButton *_playBtn;
	UIButton *_nextBtn;
	MPVolumeView *_volumeView;

	UILabel *_navTitleLabel;
	UILabel *_navSubLabel;
	NSString *_loadedIconURL;
}
@end

@implementation RRNowPlayingViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];
	[self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
	self.navigationController.navigationBar.barStyle = UIBarStyleBlack;

	// Custom two-line title view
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

	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"收起"
																			 style:UIBarButtonItemStyleBordered
																			target:self
																			action:@selector(onClose)];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"收藏"
																			  style:UIBarButtonItemStyleBordered
																			 target:self
																			 action:@selector(onToggleFav)];

	// Strict 320x416 layout below 20pt status bar + 44pt nav bar
	CGRect b = CGRectMake(0, 0, 320, 416);
	_backdropView = [[UIImageView alloc] initWithFrame:b];
	_backdropView.image = [RRTheme nowPlayingBackdropImage];
	[self.view addSubview:_backdropView];

	_artworkView = [[UIImageView alloc] initWithFrame:CGRectMake(68, 12, 184, 184)];
	_artworkView.backgroundColor = [UIColor clearColor];
	_artworkView.opaque = NO;
	_artworkView.image = [RRTheme vintageRadioArtworkOfSize:184.0];
	[self.view addSubview:_artworkView];

	// Signal / buffering LED row
	_ledView = [[UIImageView alloc] initWithFrame:CGRectMake(60, 207, 14, 14)];
	_ledView.backgroundColor = [UIColor clearColor];
	_ledView.opaque = NO;
	[self.view addSubview:_ledView];

	_signalLabel = [[UILabel alloc] initWithFrame:CGRectMake(78, 204, 196, 20)];
	_signalLabel.backgroundColor = [UIColor clearColor];
	_signalLabel.opaque = NO;
	_signalLabel.font = [RRTheme monoFontOfSize:11.5 bold:YES];
	_signalLabel.textColor = [RRTheme amberGlowColor];
	_signalLabel.textAlignment = NSTextAlignmentLeft;
	_signalLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:_signalLabel];

	// Current ICY track label (2 lines)
	_trackLabel = [[UILabel alloc] initWithFrame:CGRectMake(18, 226, 284, 38)];
	_trackLabel.backgroundColor = [UIColor clearColor];
	_trackLabel.opaque = NO;
	_trackLabel.font = [UIFont boldSystemFontOfSize:14.0];
	_trackLabel.textColor = [UIColor whiteColor];
	_trackLabel.textAlignment = NSTextAlignmentCenter;
	_trackLabel.numberOfLines = 2;
	_trackLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:_trackLabel];

	// Bottom brushed-metal control deck (y=272, h=144 -> ends at 416)
	_deckView = [[UIImageView alloc] initWithFrame:CGRectMake(0, 272, 320, 144)];
	_deckView.image = [RRTheme controlDeckBackgroundImage];
	_deckView.userInteractionEnabled = YES;
	[self.view addSubview:_deckView];

	// Utility row (y=6, h=28)
	_favBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	_favBtn.frame = CGRectMake(14, 6, 92, 28);
	_favBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
	[_favBtn setTitle:@"☆ 收藏" forState:UIControlStateNormal];
	[_favBtn setTitleColor:[UIColor colorWithWhite:0.88 alpha:1.0] forState:UIControlStateNormal];
	[_favBtn addTarget:self action:@selector(onToggleFav) forControlEvents:UIControlEventTouchUpInside];
	[_deckView addSubview:_favBtn];

	_sleepBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	_sleepBtn.frame = CGRectMake(114, 6, 92, 28);
	_sleepBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
	[_sleepBtn setTitle:@"定时: 关" forState:UIControlStateNormal];
	[_sleepBtn setTitleColor:[UIColor colorWithWhite:0.88 alpha:1.0] forState:UIControlStateNormal];
	[_sleepBtn addTarget:self action:@selector(onSleepTap) forControlEvents:UIControlEventTouchUpInside];
	[_deckView addSubview:_sleepBtn];

	_infoBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	_infoBtn.frame = CGRectMake(214, 6, 92, 28);
	_infoBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
	[_infoBtn setTitle:@"流信息" forState:UIControlStateNormal];
	[_infoBtn setTitleColor:[UIColor colorWithWhite:0.88 alpha:1.0] forState:UIControlStateNormal];
	[_infoBtn addTarget:self action:@selector(onInfoTap) forControlEvents:UIControlEventTouchUpInside];
	[_deckView addSubview:_infoBtn];

	// Transport row (y=44, h=56)
	_prevBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	_prevBtn.frame = CGRectMake(50, 48, 48, 48);
	[_prevBtn setImage:[RRTheme transportSkipImageNext:NO size:36.0] forState:UIControlStateNormal];
	[_prevBtn addTarget:self action:@selector(onPrev) forControlEvents:UIControlEventTouchUpInside];
	[_deckView addSubview:_prevBtn];

	_playBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	_playBtn.frame = CGRectMake(132, 44, 56, 56);
	[_playBtn setImage:[RRTheme transportPlayImagePlaying:NO size:56.0] forState:UIControlStateNormal];
	[_playBtn addTarget:self action:@selector(onTogglePlay) forControlEvents:UIControlEventTouchUpInside];
	[_deckView addSubview:_playBtn];

	_nextBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	_nextBtn.frame = CGRectMake(222, 48, 48, 48);
	[_nextBtn setImage:[RRTheme transportSkipImageNext:YES size:36.0] forState:UIControlStateNormal];
	[_nextBtn addTarget:self action:@selector(onNext) forControlEvents:UIControlEventTouchUpInside];
	[_deckView addSubview:_nextBtn];

	// Native iOS 6 MPVolumeView (y=108, h=28)
	_volumeView = [[MPVolumeView alloc] initWithFrame:CGRectMake(20, 108, 280, 28)];
	_volumeView.backgroundColor = [UIColor clearColor];
	[_deckView addSubview:_volumeView];

	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineStateDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineMetadataDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineStationDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(refreshUI) name:RRAudioEngineSleepTimerDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(refreshUI) name:RRStationStoreDidChangeNotification object:nil];

	[self refreshUI];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGFloat h = self.view.bounds.size.height;
	if (h < 380) return;
	// Adjust bottom deck cleanly for both 3.5" (416pt) and taller viewports
	_deckView.frame = CGRectMake(0, h - 144, 320, 144);
	_backdropView.frame = CGRectMake(0, 0, 320, h);
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refreshUI {
	RRAudioEngine *e = [RRAudioEngine sharedEngine];
	RRStation *st = e.currentStation;
	RRStreamRelay *relay = [RRStreamRelay sharedRelay];

	_navTitleLabel.text = st ? st.name : @"RetroRadio";
	_navSubLabel.text = st ? [NSString stringWithFormat:@"LIVE · %@", [st subtitleSummary]] : @"准备就绪";

	// LED + signal status
	NSInteger led = 3;
	NSString *statusTxt = [e stateDisplayText];
	if (e.state == RRAudioStatePlaying) {
		led = 0;
		statusTxt = [NSString stringWithFormat:@"LIVE · %.0fms%@",
			e.lastStartLatencyMs, (relay.lastMetaint > 0 ? @" · ICY" : @"")];
		_signalLabel.textColor = [UIColor colorWithRed:0.42 green:0.95 blue:0.55 alpha:1.0];
	} else if (e.state == RRAudioStateBuffering || e.state == RRAudioStateResolving || e.state == RRAudioStateReconnecting) {
		led = 1;
		_signalLabel.textColor = [RRTheme amberGlowColor];
	} else if (e.state == RRAudioStateFailed) {
		led = 2;
		statusTxt = e.lastErrorMessage ?: @"连接失败";
		_signalLabel.textColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.42 alpha:1.0];
	} else {
		led = 3;
		_signalLabel.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
	}
	_ledView.image = [RRTheme ledImageForState:led];
	_signalLabel.text = statusTxt;
	// Center LED dot + signal label together horizontally
	CGSize textSz = [statusTxt sizeWithFont:_signalLabel.font];
	CGFloat clampedW = MIN(textSz.width + 2.0, 260.0);
	CGFloat totalW = 14.0 + 5.0 + clampedW;
	CGFloat startX = floorf((320.0 - totalW) * 0.5);
	_ledView.frame = CGRectMake(startX, 207, 14, 14);
	_signalLabel.frame = CGRectMake(startX + 19.0, 204, clampedW, 20);

	if ([e.currentStreamTitle length] > 0) {
		_trackLabel.text = e.currentStreamTitle;
	} else if (st) {
		_trackLabel.text = ([st.tags length] > 0) ? [NSString stringWithFormat:@"%@ · %@", st.name, st.tags] : st.name;
	} else {
		_trackLabel.text = @"请选择一个电台开始收听";
	}

	BOOL playing = (e.state == RRAudioStatePlaying || e.state == RRAudioStateBuffering || e.state == RRAudioStateReconnecting);
	[_playBtn setImage:[RRTheme transportPlayImagePlaying:playing size:56.0] forState:UIControlStateNormal];

	BOOL fav = (st && [[RRStationStore sharedStore] isFavorite:st]);
	[_favBtn setTitle:(fav ? @"★ 已收藏" : @"☆ 收藏") forState:UIControlStateNormal];
	[_favBtn setTitleColor:(fav ? [RRTheme amberGlowColor] : [UIColor colorWithWhite:0.88 alpha:1.0]) forState:UIControlStateNormal];
	self.navigationItem.rightBarButtonItem.title = fav ? @"已藏" : @"收藏";

	NSInteger rem = e.sleepTimerRemainingSeconds;
	if (rem > 0) {
		[_sleepBtn setTitle:[NSString stringWithFormat:@"定时 %ld:%02ld", (long)(rem / 60), (long)(rem % 60)] forState:UIControlStateNormal];
		[_sleepBtn setTitleColor:[RRTheme amberGlowColor] forState:UIControlStateNormal];
	} else {
		[_sleepBtn setTitle:@"定时: 关" forState:UIControlStateNormal];
		[_sleepBtn setTitleColor:[UIColor colorWithWhite:0.88 alpha:1.0] forState:UIControlStateNormal];
	}

	NSString *iconURL = st.faviconURL ?: @"";
	if (![_loadedIconURL isEqualToString:iconURL]) {
		_loadedIconURL = [iconURL copy];
		UIImage *fallback = [RRTheme vintageRadioArtworkOfSize:184.0];
		_artworkView.image = fallback;
		[e updateNowPlayingArtwork:fallback];
		if ([iconURL length] > 0) {
			__weak RRNowPlayingViewController *weakSelf = self;
			[[RRImageCache sharedCache] loadIconForURL:iconURL size:184.0 completion:^(UIImage *image, NSString *urlString) {
				RRNowPlayingViewController *ss = weakSelf;
				if (ss && image && [ss->_loadedIconURL isEqualToString:urlString]) {
					ss->_artworkView.image = image;
					[[RRAudioEngine sharedEngine] updateNowPlayingArtwork:image];
				}
			}];
		}
	}
}

- (void)onClose {
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)onToggleFav {
	RRStation *st = [RRAudioEngine sharedEngine].currentStation;
	if (!st) return;
	[[RRStationStore sharedStore] toggleFavorite:st];
}

- (void)onSleepTap {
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
}

- (void)onInfoTap {
	RRAudioEngine *e = [RRAudioEngine sharedEngine];
	RRStation *st = e.currentStation;
	RRStreamRelay *r = [RRStreamRelay sharedRelay];
	NSString *msg = [NSString stringWithFormat:
		@"电台: %@\n协议: %@\n码率: %@\nICY 间隔: %ld\n起播延迟: %.0f ms\n已转发: %.1f KB\n地址: %@",
		st.name ?: @"-",
		st.hls ? @"HLS (.m3u8)" : ([st.streamURL hasPrefix:@"https://"] ? @"HTTPS TLS 1.2+" : @"HTTP/ICY"),
		[st qualitySummary],
		(long)r.lastMetaint,
		e.lastStartLatencyMs,
		(double)r.totalBytesForwarded / 1024.0,
		st.streamURL ?: @"-"];
	UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"流信息" message:msg delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
	[av show];
}

- (void)onPrev { [[RRAudioEngine sharedEngine] playPrevious]; }
- (void)onNext { [[RRAudioEngine sharedEngine] playNext]; }
- (void)onTogglePlay { [[RRAudioEngine sharedEngine] togglePlayPause]; }

@end
