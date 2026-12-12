#import "LMNowPlayingVC.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import "LMLyricView.h"
#import "LMProgressSlider.h"
#import "LMQueueVC.h"
#import "LMNavController.h"
#import "LMTrack.h"
#import "LMPlaybackCoordinator.h"
#import "LMMediaEngine.h"
#import "LMNetEaseProvider.h"
#import "LMImageLoader.h"
#import "LMLyricService.h"
#import "LMLocalMusicService.h"

// View tags double as the automation hooks used by LMAutotest's p4 suite.
enum {
	LMTagPlayerCollapse = 4101,
	LMTagPlayerBadge = 4102,
	LMTagPlayerSleep = 4103,
	LMTagPlayerQueue = 4104,
	LMTagPlayerViewport = 4105,
	LMTagPlayerCover = 4106,
	LMTagPlayerLyrics = 4107,
	LMTagPlayerTitle = 4108,
	LMTagPlayerArtist = 4109,
	LMTagPlayerHeart = 4110,
	LMTagPlayerSlider = 4111,
	LMTagPlayerTimeCurrent = 4112,
	LMTagPlayerTimeTotal = 4113,
	LMTagPlayerMode = 4114,
	LMTagPlayerPrev = 4115,
	LMTagPlayerPlay = 4116,
	LMTagPlayerNext = 4117,
	LMTagPlayerLyricsToggle = 4118,
	LMTagPlayerTranslation = 4119,
	LMTagPlayerSleepRemaining = 4120,
	LMTagPlayerBadgeLabel = 4121,
};

@interface LMBadgePill : UIView
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIImageView *dot;
- (void)setBadgeText:(NSString *)text dotColor:(UIColor *)color;
@end

@implementation LMBadgePill

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = LMColorSunken();
		self.opaque = YES;
		UIImageView *bg = [[UIImageView alloc] initWithFrame:self.bounds];
		bg.image = LMImageCapsuleOnCanvas(LMColorChip(), LMColorLineStrong(), 24.0,
			LMColorSunken());
		bg.opaque = YES;
		bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[self addSubview:bg];
		_dot = [[UIImageView alloc] initWithFrame:CGRectMake(9.0, 9.0, 6.0, 6.0)];
		_dot.image = LMImageDot(6.0, LMColorTextSecondary());
		[self addSubview:_dot];
		_label = [[UILabel alloc] initWithFrame:CGRectMake(19.0, 4.0, 80.0, 16.0)];
		_label.tag = 4121;
		_label.backgroundColor = LMColorChip();
		_label.opaque = YES;
		_label.font = LMFontCaption();
		_label.textColor = LMColorTextSecondary();
		[self addSubview:_label];
	}
	return self;
}

- (void)setBadgeText:(NSString *)text dotColor:(UIColor *)color {
	self.label.text = text ?: @"";
	self.label.textColor = color ?: LMColorTextSecondary();
	self.dot.image = LMImageDot(6.0, color ?: LMColorTextSecondary());
	CGSize size = [text sizeWithFont:LMFontCaption()];
	CGFloat width = size.width + 30.0;
	if (width < 76.0) width = 76.0;
	if (width > 140.0) width = 140.0;
	CGRect frame = self.frame;
	frame.size.width = width;
	frame.origin.x = (kLMScreenWidth - width) / 2.0;
	self.frame = frame;
	self.label.frame = CGRectMake(19.0, 4.0, width - 26.0, 16.0);
}
@end

@interface LMNowPlayingVC () <UIActionSheetDelegate>
@property (nonatomic, strong) UIView *viewport;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) LMLyricView *lyricView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) LMBadgePill *badgePill;
@property (nonatomic, strong) UILabel *timeCurrentLabel;
@property (nonatomic, strong) UILabel *timeTotalLabel;
@property (nonatomic, strong) UILabel *sleepRemainingLabel;
@property (nonatomic, strong) LMProgressSlider *slider;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *modeButton;
@property (nonatomic, strong) UIButton *heartButton;
@property (nonatomic, strong) UIButton *sleepButton;
@property (nonatomic, strong) UIButton *lyricsButton;
@property (nonatomic, strong) UIButton *translationButton;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) BOOL showingLyrics;
@property (nonatomic, assign) BOOL translationsOn;
@property (nonatomic, assign) long long lyricTrackId;
@property (nonatomic, copy) NSString *lastTrackKey;
@property (nonatomic, assign) BOOL hearted;
@end

@implementation LMNowPlayingVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = LMColorSunken();
	self.view.opaque = YES;
	self.view.clipsToBounds = YES;
	self.translationsOn = YES;

	[self buildTopBar];
	[self buildViewport];
	[self buildTrackInfo];
	[self buildProgress];
	[self buildControls];

	self.lastTrackKey = nil;
	self.lyricTrackId = 0;
	[self refresh];
}

#pragma mark - layout

- (void)buildTopBar {
	UIButton *collapse = [UIButton buttonWithType:UIButtonTypeCustom];
	collapse.frame = CGRectMake(4.0, 20.0, 44.0, 44.0);
	collapse.tag = LMTagPlayerCollapse;
	collapse.backgroundColor = LMColorSunken();
	collapse.opaque = YES;
	[collapse setImage:[LMIconFactory icon:LMIconChevronDown color:LMColorTextPrimary() size:22.0]
		forState:UIControlStateNormal];
	[collapse addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
	collapse.accessibilityLabel = @"收起";
	[self.view addSubview:collapse];

	self.badgePill = [[LMBadgePill alloc] initWithFrame:CGRectMake(105.0, 30.0, 84.0, 24.0)];
	self.badgePill.tag = LMTagPlayerBadge;
	[self.view addSubview:self.badgePill];

	self.sleepButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.sleepButton.frame = CGRectMake(232.0, 20.0, 44.0, 44.0);
	self.sleepButton.tag = LMTagPlayerSleep;
	self.sleepButton.backgroundColor = LMColorSunken();
	self.sleepButton.opaque = YES;
	[self.sleepButton setImage:[LMIconFactory icon:LMIconAlarm color:LMColorTextSecondary() size:21.0]
		forState:UIControlStateNormal];
	[self.sleepButton addTarget:self action:@selector(openSleep) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.sleepButton];

	self.sleepRemainingLabel = [[UILabel alloc] initWithFrame:CGRectMake(238.0, 47.0, 34.0, 12.0)];
	self.sleepRemainingLabel.tag = LMTagPlayerSleepRemaining;
	self.sleepRemainingLabel.backgroundColor = LMColorSunken();
	self.sleepRemainingLabel.opaque = YES;
	self.sleepRemainingLabel.font = [UIFont fontWithName:@"Menlo-Regular" size:9.0];
	self.sleepRemainingLabel.textColor = LMColorAccent();
	self.sleepRemainingLabel.textAlignment = NSTextAlignmentLeft;
	self.sleepRemainingLabel.hidden = YES;
	[self.view addSubview:self.sleepRemainingLabel];

	UIButton *queue = [UIButton buttonWithType:UIButtonTypeCustom];
	queue.frame = CGRectMake(276.0, 20.0, 40.0, 44.0);
	queue.tag = LMTagPlayerQueue;
	queue.backgroundColor = LMColorSunken();
	queue.opaque = YES;
	[queue setImage:[LMIconFactory icon:LMIconQueue color:LMColorTextPrimary() size:22.0]
		forState:UIControlStateNormal];
	[queue addTarget:self action:@selector(openQueue) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:queue];
}

- (void)buildViewport {
	self.viewport = [[UIView alloc] initWithFrame:CGRectMake(0.0, 64.0, kLMScreenWidth, 248.0)];
	self.viewport.tag = LMTagPlayerViewport;
	self.viewport.backgroundColor = LMColorSunken();
	self.viewport.opaque = YES;
	self.viewport.clipsToBounds = YES;
	[self.view addSubview:self.viewport];

	self.coverView = [[UIImageView alloc] initWithFrame:CGRectMake(36.0, 0.0, 248.0, 248.0)];
	self.coverView.tag = LMTagPlayerCover;
	self.coverView.backgroundColor = LMColorElevated();
	self.coverView.opaque = YES;
	self.coverView.contentMode = UIViewContentModeScaleAspectFill;
	self.coverView.image = LMImagePlaceholderCoverOnCanvas(248.0, 10.0, LMColorSunken());
	self.coverView.userInteractionEnabled = YES;
	[self.viewport addSubview:self.coverView];

	self.lyricView = [[LMLyricView alloc] initWithFrame:CGRectMake(16.0, 0.0, 288.0, 248.0)];
	self.lyricView.tag = LMTagPlayerLyrics;
	self.lyricView.hidden = YES;
	[self.viewport addSubview:self.lyricView];

	self.translationButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.translationButton.frame = CGRectMake(250.0, 214.0, 34.0, 22.0);
	self.translationButton.tag = LMTagPlayerTranslation;
	self.translationButton.backgroundColor = LMColorSunken();
	self.translationButton.opaque = YES;
	[self.translationButton setBackgroundImage:LMImageCapsuleOnCanvas(LMColorChip(),
			LMColorLineStrong(), 22.0, LMColorSunken())
		forState:UIControlStateNormal];
	[self.translationButton setTitle:@"译" forState:UIControlStateNormal];
	self.translationButton.titleLabel.font = LMFontCaption();
	[self.translationButton setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	self.translationButton.hidden = YES;
	[self.translationButton addTarget:self action:@selector(toggleTranslation)
		forControlEvents:UIControlEventTouchUpInside];
	[self.viewport addSubview:self.translationButton];

	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self
		action:@selector(coverTapped)];
	[self.coverView addGestureRecognizer:tap];
}

- (void)buildTrackInfo {
	self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 318.0, 236.0, 24.0)];
	self.titleLabel.tag = LMTagPlayerTitle;
	self.titleLabel.backgroundColor = LMColorSunken();
	self.titleLabel.opaque = YES;
	self.titleLabel.font = LMFontPlayerTitle();
	self.titleLabel.textColor = LMColorTextPrimary();
	self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:self.titleLabel];

	self.artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 344.0, 240.0, 18.0)];
	self.artistLabel.tag = LMTagPlayerArtist;
	self.artistLabel.backgroundColor = LMColorSunken();
	self.artistLabel.opaque = YES;
	self.artistLabel.font = LMFontPlayerArtist();
	self.artistLabel.textColor = LMColorTextSecondary();
	self.artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:self.artistLabel];

	self.heartButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.heartButton.frame = CGRectMake(264.0, 312.0, 44.0, 44.0);
	self.heartButton.tag = LMTagPlayerHeart;
	self.heartButton.backgroundColor = LMColorSunken();
	self.heartButton.opaque = YES;
	[self.heartButton addTarget:self action:@selector(toggleHeart)
		forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.heartButton];
}

- (void)buildProgress {
	self.slider = [[LMProgressSlider alloc] initWithFrame:CGRectMake(20.0, 368.0, 280.0, 22.0)];
	self.slider.tag = LMTagPlayerSlider;
	__weak LMNowPlayingVC *weakSelf = self;
	self.slider.onSeek = ^(double seconds) {
		[[LMPlaybackCoordinator shared] seekTo:seconds];
		[weakSelf refreshProgress];
	};
	[self.view addSubview:self.slider];

	self.timeCurrentLabel = [[UILabel alloc] initWithFrame:CGRectMake(20.0, 390.0, 84.0, 14.0)];
	self.timeCurrentLabel.tag = LMTagPlayerTimeCurrent;
	self.timeCurrentLabel.backgroundColor = LMColorSunken();
	self.timeCurrentLabel.opaque = YES;
	self.timeCurrentLabel.font = LMFontMono();
	self.timeCurrentLabel.textColor = LMColorTextTime();
	self.timeCurrentLabel.textAlignment = NSTextAlignmentLeft;
	[self.view addSubview:self.timeCurrentLabel];

	self.timeTotalLabel = [[UILabel alloc] initWithFrame:CGRectMake(216.0, 390.0, 84.0, 14.0)];
	self.timeTotalLabel.tag = LMTagPlayerTimeTotal;
	self.timeTotalLabel.backgroundColor = LMColorSunken();
	self.timeTotalLabel.opaque = YES;
	self.timeTotalLabel.font = LMFontMono();
	self.timeTotalLabel.textColor = LMColorTextTime();
	self.timeTotalLabel.textAlignment = NSTextAlignmentRight;
	[self.view addSubview:self.timeTotalLabel];
}

- (void)buildControls {
	self.modeButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.modeButton.frame = CGRectMake(12.0, 404.0, 44.0, 44.0);
	self.modeButton.tag = LMTagPlayerMode;
	self.modeButton.backgroundColor = LMColorSunken();
	self.modeButton.opaque = YES;
	[self.modeButton addTarget:self action:@selector(cycleMode)
		forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.modeButton];

	UIButton *prev = [UIButton buttonWithType:UIButtonTypeCustom];
	prev.frame = CGRectMake(68.0, 404.0, 44.0, 44.0);
	prev.tag = LMTagPlayerPrev;
	prev.backgroundColor = LMColorSunken();
	prev.opaque = YES;
	[prev setImage:[LMIconFactory icon:LMIconPrev color:LMColorTextPrimary() size:24.0]
		forState:UIControlStateNormal];
	[prev addTarget:self action:@selector(previous) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:prev];

	self.playButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.playButton.frame = CGRectMake(132.0, 400.0, 56.0, 56.0);
	self.playButton.tag = LMTagPlayerPlay;
	self.playButton.backgroundColor = LMColorSunken();
	self.playButton.opaque = YES;
	[self.playButton setImage:LMImagePlayCircle(NO, 56.0) forState:UIControlStateNormal];
	[self.playButton addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.playButton];

	UIButton *next = [UIButton buttonWithType:UIButtonTypeCustom];
	next.frame = CGRectMake(204.0, 404.0, 44.0, 44.0);
	next.tag = LMTagPlayerNext;
	next.backgroundColor = LMColorSunken();
	next.opaque = YES;
	[next setImage:[LMIconFactory icon:LMIconNext color:LMColorTextPrimary() size:24.0]
		forState:UIControlStateNormal];
	[next addTarget:self action:@selector(nextTrack) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:next];

	self.lyricsButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.lyricsButton.frame = CGRectMake(260.0, 404.0, 44.0, 44.0);
	self.lyricsButton.tag = LMTagPlayerLyricsToggle;
	self.lyricsButton.backgroundColor = LMColorSunken();
	self.lyricsButton.opaque = YES;
	self.lyricsButton.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:15.0];
	[self.lyricsButton setTitle:@"词" forState:UIControlStateNormal];
	[self.lyricsButton setTitleColor:LMColorTextSecondary() forState:UIControlStateNormal];
	[self.lyricsButton addTarget:self action:@selector(toggleLyrics)
		forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.lyricsButton];
}

#pragma mark - lifecycle

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refresh];
	self.timer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(tick)
		userInfo:nil repeats:YES];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.timer invalidate];
	self.timer = nil;
}

#pragma mark - state

- (NSString *)badgeTextAndColor:(UIColor **)outColor {
	LMPlaybackCoordinator *c = [LMPlaybackCoordinator shared];
	NSString *source = c.currentSource ?: @"netease";
	BOOL proxied = c.currentIsProxied;
	if ([source isEqualToString:@"local"]) {
		if (outColor) *outColor = LMColorSuccess();
		return @"本地曲库";
	}
	if ([source isEqualToString:@"kugou"]) {
		if (outColor) *outColor = LMColorAccent();
		return @"酷狗解锁";
	}
	if ([source isEqualToString:@"kuwo"]) {
		if (outColor) *outColor = LMColorAccent();
		return @"酷我解锁";
	}
	if ([source isEqualToString:@"pyncmd"]) {
		if (outColor) *outColor = LMColorAccent();
		return @"pyncmd 解锁";
	}
	if (proxied) {
		if (outColor) *outColor = LMColorBadgeProxy();
		return @"HTTPS 代理";
	}
	if (outColor) *outColor = LMColorTextSecondary();
	return @"直连";
}

- (void)refresh {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	self.titleLabel.text = track.name ?: @"未在播放";
	self.artistLabel.text = track.artist ?: @"";
	UIColor *badgeColor = LMColorTextSecondary();
	NSString *badgeText = track ? [self badgeTextAndColor:&badgeColor] : @"待机";
	[self.badgePill setBadgeText:badgeText dotColor:(track ? badgeColor : LMColorTextMuted())];

	BOOL playing = [[LMPlaybackCoordinator shared] isPlaying];
	[self.playButton setImage:LMImagePlayCircle(!playing, 56.0) forState:UIControlStateNormal];
	[self updateModeButton];
	[self updateHeart];

	NSString *key = track ? [track globalKey] : nil;
	BOOL newTrack = !(key == nil ? self.lastTrackKey == nil : [key isEqualToString:(self.lastTrackKey ?: @"")]);
	if (newTrack) {
		self.lastTrackKey = key;
		self.lyricTrackId = 0;
		[self.lyricView setLines:@[]];
		self.coverView.image = LMImagePlaceholderCoverOnCanvas(248.0, 10.0, LMColorSunken());
		[self loadCoverForTrack:track];
	}
	if (track == nil) {
		[self.slider setDuration:0.0];
		[self.slider setCurrentTime:0.0];
		return;
	}
	if (self.showingLyrics) [self loadLyricsIfNeeded:track];
	[self refreshProgress];
}

- (void)loadCoverForTrack:(LMTrack *)track {
	if (track == nil) return;
	if (track.isLocal) {
		UIImage *art = [[LMLocalMusicService shared] cachedArtworkForTrack:track size:CGSizeMake(248.0, 248.0)];
		if (art != nil) {
			self.coverView.image = [[LMImageLoader shared] prebakedArtwork:art
				cacheKey:[NSString stringWithFormat:@"local:%@:248", track.localPersistentID]
				side:248.0 radius:10.0 canvas:LMColorSunken()];
		} else if (track.localPersistentID != nil) {
			__weak LMNowPlayingVC *weakSelf = self;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *image = [[LMLocalMusicService shared] artworkForTrack:track
					size:CGSizeMake(248.0, 248.0)];
				if (image == nil) return;
				UIImage *baked = [[LMImageLoader shared] prebakedArtwork:image
					cacheKey:[NSString stringWithFormat:@"local:%@:248", track.localPersistentID]
					side:248.0 radius:10.0 canvas:LMColorSunken()];
				dispatch_async(dispatch_get_main_queue(), ^{
					weakSelf.coverView.image = baked;
				});
			});
		}
		return;
	}
	if ([track.coverPath length] == 0) return;
	NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:400];
	if (url == nil) return;
	__weak LMNowPlayingVC *weakSelf = self;
	[[LMImageLoader shared] loadImageWithURL:url side:248.0 radius:10.0
		canvas:LMColorSunken()
		completion:^(UIImage *image) {
			if (image != nil) weakSelf.coverView.image = image;
		}];
}

- (void)refreshProgress {
	double cur = [[LMMediaEngine shared] currentTime];
	double dur = [[LMMediaEngine shared] duration];
	self.slider.duration = dur;
	if (!self.slider.dragging) [self.slider setCurrentTime:cur];
	long c = (long)cur, d = (long)dur;
	self.timeCurrentLabel.text = [NSString stringWithFormat:@"%ld:%02ld", c / 60, c % 60];
	self.timeTotalLabel.text = [NSString stringWithFormat:@"%ld:%02ld", d / 60, d % 60];

	BOOL sleepActive = [[LMPlaybackCoordinator shared] sleepTimerActive];
	[self.sleepButton setImage:[LMIconFactory icon:LMIconAlarm
		color:(sleepActive ? LMColorAccent() : LMColorTextSecondary()) size:21.0]
		forState:UIControlStateNormal];
	self.sleepRemainingLabel.hidden = !sleepActive;
	if (sleepActive) {
		NSInteger minutes = (NSInteger)([[LMPlaybackCoordinator shared] sleepRemainingSeconds] / 60.0) + 1;
		if (minutes < 0) minutes = 0;
		self.sleepRemainingLabel.text = [NSString stringWithFormat:@"%ldm", (long)minutes];
	}
}

- (void)tick {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	NSString *key = track ? [track globalKey] : nil;
	BOOL same = (key == nil ? self.lastTrackKey == nil : [key isEqualToString:(self.lastTrackKey ?: @"")]);
	if (!same) {
		[self refresh];
	} else {
		[self refreshProgress];
		[self updateModeButton];
		if (self.showingLyrics) {
			[self.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
		}
	}
}

- (void)updateModeButton {
	LMPlaybackCoordinator *c = [LMPlaybackCoordinator shared];
	if ([c.queueContext isEqualToString:@"fm"]) {
		[self.modeButton setImage:[LMIconFactory icon:LMIconTrash color:LMColorTextSecondary() size:20.0]
			forState:UIControlStateNormal];
		return;
	}
	LMIcon icon = LMIconRepeat;
	UIColor *color = LMColorTextMuted();
	if (c.mode == LMPlaybackModeShuffle) {
		icon = LMIconShuffle;
		color = LMColorAccent();
	} else if (c.mode == LMPlaybackModeRepeatOne) {
		color = LMColorAccent();
	}
	[self.modeButton setImage:[LMIconFactory icon:icon color:color size:22.0]
		forState:UIControlStateNormal];
}

- (void)updateHeart {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	BOOL liked = NO;
	if (track != nil && [track.trackIdString length] > 0) {
		liked = [[NSUserDefaults standardUserDefaults] boolForKey:
			[NSString stringWithFormat:@"lumone.liked.%@", track.trackIdString]];
	}
	self.hearted = liked;
	[self.heartButton setImage:[LMIconFactory icon:(liked ? LMIconHeartFilled : LMIconHeart)
		color:(liked ? LMColorDanger() : LMColorHeartIdle()) size:22.0]
		forState:UIControlStateNormal];
}

#pragma mark - actions

- (void)coverTapped { [self toggleLyrics]; }

- (void)toggleLyrics {
	self.showingLyrics = !self.showingLyrics;
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	[self.lyricsButton setTitleColor:(self.showingLyrics ? LMColorAccent() : LMColorTextSecondary())
		forState:UIControlStateNormal];
	if (self.showingLyrics) {
		[self loadLyricsIfNeeded:track];
		self.lyricView.alpha = 0.0;
		self.lyricView.hidden = NO;
		[UIView animateWithDuration:0.15 animations:^{
			self.lyricView.alpha = 1.0; self.coverView.alpha = 0.0;
		} completion:^(BOOL finished) {
			self.coverView.hidden = YES; self.coverView.alpha = 1.0;
		}];
	} else {
		self.translationButton.hidden = YES;
		self.coverView.hidden = NO;
		self.coverView.alpha = 0.0;
		[UIView animateWithDuration:0.15 animations:^{
			self.coverView.alpha = 1.0; self.lyricView.alpha = 0.0;
		} completion:^(BOOL finished) {
			self.lyricView.hidden = YES; self.lyricView.alpha = 1.0;
		}];
	}
}

- (void)toggleTranslation {
	self.translationsOn = !self.translationsOn;
	self.lyricView.showTranslation = self.translationsOn;
	[self.translationButton setTitleColor:
		(self.translationsOn ? LMColorAccent() : LMColorTextMuted()) forState:UIControlStateNormal];
}

- (void)loadLyricsIfNeeded:(LMTrack *)track {
	if (track == nil) return;
	if (track.isLocal) {
		self.lyricView.lines = [[LMLocalMusicService shared] lyricsForLocalTrack:track];
		[self updateTranslationAffordance];
		return;
	}
	if (self.lyricTrackId == track.trackId) {
		[self updateTranslationAffordance];
		return;
	}
	self.lyricTrackId = track.trackId;
	__weak LMNowPlayingVC *weakSelf = self;
	[[LMLyricService shared] linesForTrackId:track.trackId completion:^(NSArray *lines, NSError *error) {
		LMNowPlayingVC *self_ = weakSelf;
		if (self_ == nil) return;
		self_.lyricView.lines = lines;
		[self_ updateTranslationAffordance];
	}];
}

- (void)updateTranslationAffordance {
	self.translationButton.hidden = !(self.showingLyrics && self.lyricView.hasTranslation);
	[self.translationButton setTitleColor:
		(self.translationsOn ? LMColorAccent() : LMColorTextMuted()) forState:UIControlStateNormal];
}

- (void)togglePlay { [[LMPlaybackCoordinator shared] togglePlayPause]; [self refresh]; }
- (void)nextTrack {
	if ([[[LMPlaybackCoordinator shared] queueContext] isEqualToString:@"fm"]) {
		[[LMPlaybackCoordinator shared] next];
		[self refresh];
		return;
	}
	[[LMPlaybackCoordinator shared] next];
	[self refresh];
}
- (void)previous { [[LMPlaybackCoordinator shared] previous]; [self refresh]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)cycleMode {
	LMPlaybackCoordinator *c = [LMPlaybackCoordinator shared];
	if ([c.queueContext isEqualToString:@"fm"]) {
		[c next];
		[self refresh];
		return;
	}
	LMPlaybackMode mode = c.mode;
	mode = (mode == LMPlaybackModeSequential) ? LMPlaybackModeRepeatOne
		: ((mode == LMPlaybackModeRepeatOne) ? LMPlaybackModeShuffle : LMPlaybackModeSequential);
	c.mode = mode;
	[self updateModeButton];
}

- (void)toggleHeart {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	if (track == nil || [track.trackIdString length] == 0) return;
	NSString *key = [NSString stringWithFormat:@"lumone.liked.%@", track.trackIdString];
	BOOL liked = ![[NSUserDefaults standardUserDefaults] boolForKey:key];
	[[NSUserDefaults standardUserDefaults] setBool:liked forKey:key];
	[[NSUserDefaults standardUserDefaults] synchronize];
	[self updateHeart];
}

- (void)openQueue {
	LMQueueVC *vc = [[LMQueueVC alloc] initWithStyle:UITableViewStylePlain];
	LMNavController *nav = [[LMNavController alloc] initWithRootViewController:vc];
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)openSleep {
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"睡眠定时"
		delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil
		otherButtonTitles:@"15 分钟倒计时", @"播完本曲停止", @"关闭定时", nil];
	[sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
	if (buttonIndex == 0) {
		[[LMPlaybackCoordinator shared] startSleepTimer:900];
	} else if (buttonIndex == 1) {
		[[LMPlaybackCoordinator shared] startSleepAfterCurrentTrack];
	} else if (buttonIndex == 2) {
		[[LMPlaybackCoordinator shared] cancelSleepTimer];
	}
	[self refreshProgress];
}

@end