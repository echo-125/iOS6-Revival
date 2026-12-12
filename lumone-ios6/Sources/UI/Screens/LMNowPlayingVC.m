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
#import "LMRootTabController.h"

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
	NSString *display = text ?: @"";
	self.label.text = display;
	self.label.textColor = color ?: LMColorTextSecondary();
	self.dot.image = LMImageDot(6.0, color ?: LMColorTextSecondary());
	CGSize size = [display sizeWithFont:LMFontCaption()];
	CGFloat textW = ceilf(size.width);
	if (textW > 106.0) textW = 106.0;
	CGFloat width = textW + 30.0;
	if (width < 68.0) width = 68.0;
	if (width > 140.0) width = 140.0;
	CGRect frame = self.frame;
	frame.size.width = width;
	frame.origin.x = floorf((kLMScreenWidth - width) / 2.0);
	self.frame = frame;

	CGFloat contentW = 6.0 + 5.0 + textW;
	CGFloat startX = floorf((width - contentW) / 2.0);
	if (startX < 9.0) startX = 9.0;
	self.dot.frame = CGRectMake(startX, 9.0, 6.0, 6.0);
	CGFloat labelX = startX + 11.0;
	CGFloat labelW = textW + 2.0;
	CGFloat maxLabelW = width - labelX - 8.0;
	if (labelW > maxLabelW) labelW = maxLabelW;
	if (labelW < 10.0) labelW = 10.0;
	self.label.frame = CGRectMake(labelX, 4.0, labelW, 16.0);
}
@end

@interface LMNowPlayingVC ()
@property (nonatomic, strong) UIView *viewport;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) LMLyricView *lyricView;
@property (nonatomic, strong) UIImageView *lyricTopFade;
@property (nonatomic, strong) UIImageView *lyricBottomFade;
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
@property (nonatomic, strong) UIView *sleepOverlay;
@property (nonatomic, strong) UIView *sleepCard;
@property (nonatomic, strong) UILabel *sleepSheetStatusLabel;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, strong) LMImageRequest *coverRequest;
@property (nonatomic, assign) BOOL showingLyrics;
@property (nonatomic, assign) BOOL translationsOn;
@property (nonatomic, assign) BOOL lastPlaying;
@property (nonatomic, copy) NSString *lyricTrackKey;
@property (nonatomic, copy) NSString *lastTrackKey;
@property (nonatomic, copy) NSString *lastBadgeSignature;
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
	self.lyricTrackKey = nil;
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateHeart)
		name:kLMLikedTracksDidChangeNotification object:nil];
	[self refresh];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self.timer invalidate];
	[self.coverRequest cancel];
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
	self.sleepRemainingLabel.font = LMFontMonoSized(9.0);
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

	self.lyricView = [[LMLyricView alloc] initWithFrame:CGRectMake(0.0, 0.0, kLMScreenWidth, 248.0)];
	self.lyricView.tag = LMTagPlayerLyrics;
	self.lyricView.hidden = YES;
	[self.viewport addSubview:self.lyricView];

	self.lyricTopFade = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, kLMScreenWidth, 24.0)];
	self.lyricTopFade.image = LMImageVerticalFade(24.0, LMColorSunken(), NO);
	self.lyricTopFade.opaque = NO;
	self.lyricTopFade.userInteractionEnabled = NO;
	self.lyricTopFade.hidden = YES;
	[self.viewport addSubview:self.lyricTopFade];

	self.lyricBottomFade = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 224.0, kLMScreenWidth, 24.0)];
	self.lyricBottomFade.image = LMImageVerticalFade(24.0, LMColorSunken(), YES);
	self.lyricBottomFade.opaque = NO;
	self.lyricBottomFade.userInteractionEnabled = NO;
	self.lyricBottomFade.hidden = YES;
	[self.viewport addSubview:self.lyricBottomFade];

	self.translationButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.translationButton.frame = CGRectMake(270.0, 6.0, 36.0, 22.0);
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

	self.artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 342.0, 240.0, 22.0)];
	self.artistLabel.tag = LMTagPlayerArtist;
	self.artistLabel.backgroundColor = LMColorSunken();
	self.artistLabel.opaque = YES;
	self.artistLabel.font = LMFontPlayerArtist();
	self.artistLabel.textColor = LMColorTextSecondary();
	self.artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	self.artistLabel.userInteractionEnabled = YES;
	UITapGestureRecognizer *artistTap = [[UITapGestureRecognizer alloc]
		initWithTarget:self action:@selector(artistTapped)];
	[self.artistLabel addGestureRecognizer:artistTap];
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
	// Invalidate before creating: a presented player that is re-presented (or
	// whose appearance is replayed) would otherwise stack a second 0.5 Hz timer
	// on top of the first and double the AVPlayer polling rate.
	[self.timer invalidate];
	self.timer = nil;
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
	if (c.currentTrack.isLocal || c.currentIsLocal || [source isEqualToString:@"local"]) {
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

- (void)updateBadgePill {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	UIColor *badgeColor = LMColorTextSecondary();
	NSString *badgeText = track ? [self badgeTextAndColor:&badgeColor] : @"待机";
	NSString *sig = [NSString stringWithFormat:@"%@|%@", badgeText, LMColorCacheKey(badgeColor)];
	if ([sig isEqualToString:self.lastBadgeSignature]) return;
	self.lastBadgeSignature = sig;
	[self.badgePill setBadgeText:badgeText dotColor:(track ? badgeColor : LMColorTextMuted())];
}

- (void)refresh {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	self.titleLabel.text = track.name ?: @"未在播放";
	self.artistLabel.text = track.artist ?: @"";
	[self updateBadgePill];

	BOOL playing = [[LMPlaybackCoordinator shared] isPlaying];
	self.lastPlaying = playing;
	[self.playButton setImage:LMImagePlayCircle(playing, 56.0) forState:UIControlStateNormal];
	[self.lyricsButton setTitleColor:(self.showingLyrics ? LMColorAccent() : LMColorTextSecondary())
		forState:UIControlStateNormal];
	[self updateModeButton];
	[self updateHeart];

	NSString *key = track ? [track globalKey] : nil;
	BOOL newTrack = !(key == nil ? self.lastTrackKey == nil : [key isEqualToString:(self.lastTrackKey ?: @"")]);
	if (newTrack) {
		self.lastTrackKey = key;
		self.lyricTrackKey = nil;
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
	// Anything still in flight belongs to the previous track; without this a
	// slow 500px cover could land after the next track's cover and stick.
	[self.coverRequest cancel];
	self.coverRequest = nil;
	NSString *key = [track globalKey];
	if (track.isLocal) {
		UIImage *art = [[LMLocalMusicService shared] cachedArtworkForTrack:track size:CGSizeMake(248.0, 248.0)];
		if (art != nil) {
			self.coverView.image = [[LMImageLoader shared] prebakedArtwork:art
				cacheKey:[NSString stringWithFormat:@"local:%@:248", track.localPersistentID]
				side:248.0 radius:10.0 canvas:LMColorSunken()];
			self.coverView.opaque = YES;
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
					LMNowPlayingVC *self_ = weakSelf;
					if (self_ == nil) return;
					// Dropped the artwork if the queue moved on while MediaPlayer
					// was extracting the asset.
					if (key != nil && ![key isEqualToString:(self_.lastTrackKey ?: @"")]) return;
					self_.coverView.image = baked;
					self_.coverView.opaque = YES;
				});
			});
		}
		return;
	}
	if ([track.coverPath length] == 0) return;
	NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:500];
	if (url == nil) return;
	__weak LMNowPlayingVC *weakSelf = self;
	self.coverRequest = [[LMImageLoader shared] loadImageWithURL:url side:248.0 radius:10.0
		canvas:LMColorSunken()
		completion:^(UIImage *image) {
			LMNowPlayingVC *self_ = weakSelf;
			if (self_ == nil || image == nil) return;
			if (key != nil && ![key isEqualToString:(self_.lastTrackKey ?: @"")]) return;
			self_.coverView.image = image;
			self_.coverView.opaque = YES;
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
		return;
	}
	BOOL playing = [[LMPlaybackCoordinator shared] isPlaying];
	if (playing != self.lastPlaying) {
		self.lastPlaying = playing;
		[self.playButton setImage:LMImagePlayCircle(playing, 56.0) forState:UIControlStateNormal];
	}
	// Paused: nothing advances, so a 2 Hz redraw of the slider, the two time
	// labels and the lyrics highlight is pure battery burn. The sleep countdown
	// is the only thing that still moves, and only while it is armed.
	if (!playing) {
		BOOL sleepActive = [[LMPlaybackCoordinator shared] sleepTimerActive];
		if (sleepActive) {
			[self refreshProgress];
			[self.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
		}
		if (self.sleepOverlay != nil && !self.sleepOverlay.hidden) {
			[self updateSleepSheetStatus];
		}
		return;
	}
	[self refreshProgress];
	[self updateBadgePill];
	[self updateModeButton];
	if (self.showingLyrics) {
		[self.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
	}
	if (self.sleepOverlay != nil && !self.sleepOverlay.hidden) {
		[self updateSleepSheetStatus];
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
		icon = LMIconRepeatOne;
		color = LMColorAccent();
	}
	[self.modeButton setImage:[LMIconFactory icon:icon color:color size:22.0]
		forState:UIControlStateNormal];
}

- (void)updateHeart {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	BOOL liked = NO;
	if (track != nil) {
		if (!track.isLocal && track.trackId > 0) {
			liked = [[LMNetEaseProvider shared] isTrackLiked:track.trackId];
			[[LMNetEaseProvider shared] refreshLikedTrackIDsIfNeeded];
		} else if ([track.trackIdString length] > 0) {
			liked = [[NSUserDefaults standardUserDefaults] boolForKey:
				[NSString stringWithFormat:@"lumone.liked.%@", track.trackIdString]];
		}
	}
	self.hearted = liked;
	[self.heartButton setImage:[LMIconFactory icon:(liked ? LMIconHeartFilled : LMIconHeart)
		color:(liked ? LMColorDanger() : LMColorHeartIdle()) size:22.0]
		forState:UIControlStateNormal];
}

#pragma mark - actions

- (void)coverTapped { [self toggleLyrics]; }

- (void)artistTapped {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	NSString *artist = [track.artist stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([artist length] == 0 || [artist isEqualToString:@"未知歌手"]) return;
	NSRange sep = [artist rangeOfString:@" / "];
	if (sep.location != NSNotFound && sep.location > 0) {
		artist = [artist substringToIndex:sep.location];
	}
	NSDictionary *info = @{@"keyword": artist, @"typeIndex": @(0)};
	[self dismissViewControllerAnimated:YES completion:^{
		[[NSNotificationCenter defaultCenter] postNotificationName:kLMRequestSearchNotification
			object:nil userInfo:info];
	}];
}

- (void)toggleLyrics {
	self.showingLyrics = !self.showingLyrics;
	BOOL target = self.showingLyrics;
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	[self.lyricsButton setTitleColor:(target ? LMColorAccent() : LMColorTextSecondary())
		forState:UIControlStateNormal];
	if (target) {
		[self loadLyricsIfNeeded:track];
		self.lyricView.alpha = 0.0;
		self.lyricView.hidden = NO;
		self.lyricTopFade.hidden = NO;
		self.lyricBottomFade.hidden = NO;
		[self.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
		[UIView animateWithDuration:0.15 animations:^{
			self.lyricView.alpha = 1.0; self.coverView.alpha = 0.0;
		} completion:^(BOOL finished) {
			(void)finished;
			// A second tap during the fade already flipped the state back: the
			// cover must stay visible or the page goes blank behind the lyrics.
			if (self.showingLyrics) {
				self.coverView.hidden = YES;
				self.coverView.alpha = 1.0;
			}
		}];
	} else {
		self.translationButton.hidden = YES;
		self.lyricTopFade.hidden = YES;
		self.lyricBottomFade.hidden = YES;
		self.coverView.hidden = NO;
		self.coverView.alpha = 0.0;
		[UIView animateWithDuration:0.15 animations:^{
			self.coverView.alpha = 1.0; self.lyricView.alpha = 0.0;
		} completion:^(BOOL finished) {
			(void)finished;
			if (!self.showingLyrics) {
				self.lyricView.hidden = YES;
				self.lyricView.alpha = 1.0;
			}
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
	NSString *key = [track globalKey];
	if ([key length] > 0 && [key isEqualToString:(self.lyricTrackKey ?: @"")]) {
		[self.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
		[self updateTranslationAffordance];
		return;
	}
	self.lyricTrackKey = key;
	__weak LMNowPlayingVC *weakSelf = self;
	if (track.isLocal) {
		[[LMLocalMusicService shared] fetchLyricsForLocalTrack:track
			completion:^(NSArray *lines, BOOL matchedOnline) {
				(void)matchedOnline;
				LMNowPlayingVC *self_ = weakSelf;
				if (self_ == nil) return;
				if (![key isEqualToString:(self_.lastTrackKey ?: @"")]) return;
				self_.lyricView.lines = lines;
				[self_.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
				[self_ updateTranslationAffordance];
			}];
		return;
	}
	[[LMLyricService shared] linesForTrackId:track.trackId completion:^(NSArray *lines, NSError *error) {
		(void)error;
		LMNowPlayingVC *self_ = weakSelf;
		if (self_ == nil) return;
		if (![key isEqualToString:(self_.lastTrackKey ?: @"")]) return;
		self_.lyricView.lines = lines;
		[self_.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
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
		LMTrack *cur = [c currentTrack];
		if (cur != nil && !cur.isLocal && cur.trackId > 0) {
			[[LMNetEaseProvider shared] fmTrashTrackId:cur.trackId completion:nil];
		}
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
	if (track == nil) return;
	if (!track.isLocal && track.trackId > 0) {
		BOOL nextLiked = ![[LMNetEaseProvider shared] isTrackLiked:track.trackId];
		[[LMNetEaseProvider shared] setTrackId:track.trackId liked:nextLiked completion:nil];
		[self updateHeart];
		return;
	}
	if ([track.trackIdString length] == 0) return;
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

- (void)ensureSleepSheet {
	if (self.sleepOverlay != nil) return;
	UIView *overlay = [[UIView alloc] initWithFrame:self.view.bounds];
	overlay.backgroundColor = [UIColor colorWithRed:0.0 green:0.0 blue:0.0 alpha:0.65];
	overlay.opaque = NO;
	overlay.hidden = YES;

	UIButton *backdrop = [UIButton buttonWithType:UIButtonTypeCustom];
	backdrop.frame = overlay.bounds;
	[backdrop addTarget:self action:@selector(dismissSleepSheet) forControlEvents:UIControlEventTouchUpInside];
	[overlay addSubview:backdrop];

	CGFloat cardH = 310.0;
	UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0.0, overlay.bounds.size.height,
		kLMScreenWidth, cardH)];
	card.backgroundColor = LMColorSurface();
	card.opaque = YES;

	UIView *topBorder = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kLMScreenWidth, 1.0)];
	topBorder.backgroundColor = LMColorLineStrong();
	topBorder.opaque = YES;
	[card addSubview:topBorder];

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 12.0, 160.0, 20.0)];
	title.backgroundColor = LMColorSurface();
	title.opaque = YES;
	title.font = LMFontSection();
	title.textColor = LMColorTextPrimary();
	title.text = @"睡眠定时";
	[card addSubview:title];

	UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(140.0, 13.0, 164.0, 18.0)];
	status.backgroundColor = LMColorSurface();
	status.opaque = YES;
	status.font = LMFontCaption();
	status.textColor = LMColorAccent();
	status.textAlignment = NSTextAlignmentRight;
	[card addSubview:status];
	self.sleepSheetStatusLabel = status;

	CGFloat btnW = (kLMScreenWidth - 32.0 - 16.0) / 3.0;
	NSArray *quickTitles = @[@"15 分钟", @"30 分钟", @"60 分钟"];
	NSArray *quickTags = @[@15, @30, @60];
	for (NSUInteger i = 0; i < 3; i++) {
		UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
		btn.frame = CGRectMake(16.0 + i * (btnW + 8.0), 44.0, btnW, 40.0);
		btn.tag = [[quickTags objectAtIndex:i] integerValue];
		btn.backgroundColor = LMColorSurface();
		btn.opaque = YES;
		[btn setBackgroundImage:LMImageCapsuleOnCanvas(LMColorElevated(), LMColorLineStrong(),
			40.0, LMColorSurface()) forState:UIControlStateNormal];
		[btn setTitle:[quickTitles objectAtIndex:i] forState:UIControlStateNormal];
		[btn setTitleColor:LMColorTextPrimary() forState:UIControlStateNormal];
		btn.titleLabel.font = LMFontSub();
		[btn addTarget:self action:@selector(sleepOptionTapped:) forControlEvents:UIControlEventTouchUpInside];
		[card addSubview:btn];
	}

	NSArray *rowTitles = @[@"播完本曲停止", @"关闭定时", @"取消"];
	NSArray *rowTags = @[@(-1), @0, @(-2)];
	for (NSUInteger i = 0; i < 3; i++) {
		NSInteger tag = [[rowTags objectAtIndex:i] integerValue];
		UIColor *fill = (tag == -2) ? LMColorBase() : LMColorElevated();
		UIColor *border = LMColorLineStrong();
		UIColor *fg = (tag == 0) ? LMColorDanger() : ((tag == -2) ? LMColorTextSecondary() : LMColorTextPrimary());
		UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
		btn.frame = CGRectMake(16.0, 96.0 + i * 50.0, kLMScreenWidth - 32.0, 42.0);
		btn.tag = tag;
		btn.backgroundColor = LMColorSurface();
		btn.opaque = YES;
		[btn setBackgroundImage:LMImageCapsuleOnCanvas(fill, border, 42.0, LMColorSurface())
			forState:UIControlStateNormal];
		[btn setTitle:[rowTitles objectAtIndex:i] forState:UIControlStateNormal];
		[btn setTitleColor:fg forState:UIControlStateNormal];
		btn.titleLabel.font = LMFontBody();
		[btn addTarget:self action:@selector(sleepOptionTapped:) forControlEvents:UIControlEventTouchUpInside];
		[card addSubview:btn];
	}

	[overlay addSubview:card];
	[self.view addSubview:overlay];
	self.sleepOverlay = overlay;
	self.sleepCard = card;
}

- (void)updateSleepSheetStatus {
	LMPlaybackCoordinator *c = [LMPlaybackCoordinator shared];
	if ([c sleepTimerActive]) {
		NSInteger secs = (NSInteger)[c sleepRemainingSeconds];
		if (secs < 0) secs = 0;
		self.sleepSheetStatusLabel.text = [NSString stringWithFormat:@"剩余 %ld:%02ld",
			(long)(secs / 60), (long)(secs % 60)];
	} else if ([c sleepAfterTrack]) {
		self.sleepSheetStatusLabel.text = @"播完本曲停止";
	} else {
		self.sleepSheetStatusLabel.text = @"未开启";
	}
}

- (void)openSleep {
	[self ensureSleepSheet];
	[self updateSleepSheetStatus];
	[self.view bringSubviewToFront:self.sleepOverlay];
	self.sleepOverlay.hidden = NO;
	self.sleepOverlay.alpha = 0.0;
	CGRect endFrame = self.sleepCard.frame;
	endFrame.origin.y = self.sleepOverlay.bounds.size.height - endFrame.size.height;
	CGRect startFrame = endFrame;
	startFrame.origin.y = self.sleepOverlay.bounds.size.height;
	self.sleepCard.frame = startFrame;
	[UIView animateWithDuration:0.2 animations:^{
		self.sleepOverlay.alpha = 1.0;
		self.sleepCard.frame = endFrame;
	}];
}

- (void)dismissSleepSheet {
	if (self.sleepOverlay == nil || self.sleepOverlay.hidden) return;
	CGRect offFrame = self.sleepCard.frame;
	offFrame.origin.y = self.sleepOverlay.bounds.size.height;
	[UIView animateWithDuration:0.18 animations:^{
		self.sleepOverlay.alpha = 0.0;
		self.sleepCard.frame = offFrame;
	} completion:^(BOOL finished) {
		(void)finished;
		self.sleepOverlay.hidden = YES;
		self.sleepOverlay.alpha = 1.0;
	}];
}

- (void)sleepOptionTapped:(UIButton *)sender {
	NSInteger tag = sender.tag;
	if (tag > 0) {
		[[LMPlaybackCoordinator shared] startSleepTimer:(NSTimeInterval)(tag * 60)];
	} else if (tag == -1) {
		[[LMPlaybackCoordinator shared] startSleepAfterCurrentTrack];
	} else if (tag == 0) {
		[[LMPlaybackCoordinator shared] cancelSleepTimer];
	}
	[self dismissSleepSheet];
	[self refreshProgress];
}

@end