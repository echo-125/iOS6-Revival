#import "LMNowPlayingVC.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import "LMLyricView.h"
#import "LMProgressSlider.h"
#import "LMQueueVC.h"
#import "LMTrack.h"
#import "LMPlaybackCoordinator.h"
#import "LMMediaEngine.h"
#import "LMNetEaseProvider.h"
#import "LMImageLoader.h"
#import "LMLyricService.h"
#import "LMLocalMusicService.h"
#import "LMIconFactory.h"

@interface LMNowPlayingVC () <UIActionSheetDelegate>
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) LMLyricView *lyricView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) LMProgressSlider *slider;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *modeButton;
@property (nonatomic, strong) UIButton *heartButton;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, assign) BOOL showingLyrics;
@property (nonatomic, assign) long long lyricTrackId;
@end

@implementation LMNowPlayingVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = LMColorSunken();
	self.view.opaque = YES;

	UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
	close.frame = CGRectMake(8, 8, 40, 40);
	close.backgroundColor = LMColorSunken();
	close.opaque = YES;
	[close setImage:[LMIconFactory icon:LMIconBack color:LMColorTextPrimary() size:22] forState:UIControlStateNormal];
	[close addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:close];

	UIButton *queue = [UIButton buttonWithType:UIButtonTypeCustom];
	queue.frame = CGRectMake(232, 8, 40, 40);
	queue.backgroundColor = LMColorSunken();
	queue.opaque = YES;
	[queue setImage:[LMIconFactory icon:LMIconQueue color:LMColorTextPrimary() size:22] forState:UIControlStateNormal];
	[queue addTarget:self action:@selector(openQueue) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:queue];

	UIButton *sleep = [UIButton buttonWithType:UIButtonTypeCustom];
	sleep.frame = CGRectMake(272, 8, 40, 40);
	sleep.backgroundColor = LMColorSunken();
	sleep.opaque = YES;
	[sleep setImage:[LMIconFactory icon:LMIconAlarm color:LMColorTextPrimary() size:22] forState:UIControlStateNormal];
	[sleep addTarget:self action:@selector(openSleep) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:sleep];

	self.coverView = [[UIImageView alloc] initWithFrame:CGRectMake(40, 44, 240, 240)];
	self.coverView.backgroundColor = LMColorRaised();
	self.coverView.opaque = YES;
	self.coverView.contentMode = UIViewContentModeScaleAspectFill;
	[self.view addSubview:self.coverView];

	self.lyricView = [[LMLyricView alloc] initWithFrame:CGRectMake(40, 44, 240, 240)];
	self.lyricView.hidden = YES;
	[self.view addSubview:self.lyricView];

	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(toggleLyrics)];
	[self.coverView addGestureRecognizer:tap];
	self.coverView.userInteractionEnabled = YES;

	self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 296, 288, 24)];
	self.titleLabel.backgroundColor = LMColorSunken(); self.titleLabel.opaque = YES;
	self.titleLabel.font = LMFontPlayerTitle();
	self.titleLabel.textColor = LMColorTextPrimary();
	[self.view addSubview:self.titleLabel];

	self.artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 320, 220, 18)];
	self.artistLabel.backgroundColor = LMColorSunken(); self.artistLabel.opaque = YES;
	self.artistLabel.font = LMFontPlayerArtist();
	self.artistLabel.textColor = LMColorTextSecondary();
	[self.view addSubview:self.artistLabel];

	self.badgeLabel = [[UILabel alloc] initWithFrame:CGRectMake(236, 320, 68, 18)];
	self.badgeLabel.backgroundColor = LMColorSunken(); self.badgeLabel.opaque = YES;
	self.badgeLabel.font = LMFontMono();
	self.badgeLabel.textColor = LMColorAccentDim();
	self.badgeLabel.textAlignment = NSTextAlignmentRight;
	[self.view addSubview:self.badgeLabel];

	self.slider = [[LMProgressSlider alloc] initWithFrame:CGRectMake(16, 346, 288, 22)];
	[self.view addSubview:self.slider];
	__weak LMNowPlayingVC *weakSelf = self;
	self.slider.onSeek = ^(double seconds) {
		[[LMPlaybackCoordinator shared] seekTo:seconds];
		[weakSelf refresh];
	};

	self.timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 370, 288, 14)];
	self.timeLabel.backgroundColor = LMColorSunken(); self.timeLabel.opaque = YES;
	self.timeLabel.font = LMFontMono();
	self.timeLabel.textColor = LMColorTextTertiary();
	[self.view addSubview:self.timeLabel];

	UIButton *prev = [UIButton buttonWithType:UIButtonTypeCustom];
	prev.frame = CGRectMake(36, 396, 44, 44);
	prev.backgroundColor = LMColorSunken(); prev.opaque = YES;
	[prev setImage:[LMIconFactory icon:LMIconPrev color:LMColorTextPrimary() size:26] forState:UIControlStateNormal];
	[prev addTarget:self action:@selector(prev) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:prev];

	self.playButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.playButton.frame = CGRectMake(132, 388, 56, 56);
	self.playButton.backgroundColor = LMColorAccent();
	self.playButton.opaque = YES;
	[self.playButton addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.playButton];

	UIButton *next = [UIButton buttonWithType:UIButtonTypeCustom];
	next.frame = CGRectMake(240, 396, 44, 44);
	next.backgroundColor = LMColorSunken(); next.opaque = YES;
	[next setImage:[LMIconFactory icon:LMIconNext color:LMColorTextPrimary() size:26] forState:UIControlStateNormal];
	[next addTarget:self action:@selector(nextTrack) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:next];

	self.modeButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.modeButton.frame = CGRectMake(280, 8, 32, 40);
	self.modeButton.hidden = YES; // mode handled via long-press on play? keep hidden for now
	[self.view addSubview:self.modeButton];

	self.heartButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.heartButton.frame = CGRectMake(8, 396, 32, 44);
	self.heartButton.backgroundColor = LMColorSunken(); self.heartButton.opaque = YES;
	[self.heartButton setImage:[LMIconFactory icon:LMIconHeart color:LMColorTextTertiary() size:20] forState:UIControlStateNormal];
	[self.view addSubview:self.heartButton];
}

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

- (void)refresh {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	self.titleLabel.text = track.name ?: @"未在播放";
	self.artistLabel.text = track.artist ?: @"";
	self.badgeLabel.text = track.isLocal ? @"本地" : @"网易云";
	BOOL playing = [[LMPlaybackCoordinator shared] isPlaying];
	[self.playButton setImage:[LMIconFactory icon:(playing ? LMIconPause : LMIconPlay)
		color:LMColorSunken() size:26] forState:UIControlStateNormal];
	self.slider.duration = [[LMMediaEngine shared] duration];
	[self updateTime];
	if (track == nil) {
		self.titleLabel.text = @"未在播放";
		return;
	}
	if (track.isLocal) {
		UIImage *art = [[LMLocalMusicService shared] cachedArtworkForTrack:track size:CGSizeMake(240.0, 240.0)];
		if (art != nil) {
			self.coverView.image = art;
		} else if (track.localPersistentID != nil) {
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *image = [[LMLocalMusicService shared] artworkForTrack:track
					size:CGSizeMake(240.0, 240.0)];
				if (image == nil) return;
				dispatch_async(dispatch_get_main_queue(), ^{ self.coverView.image = image; });
			});
		}
	} else if ([track.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:400];
		UIImage *cached = [[LMImageLoader shared] cachedImageForURL:url];
		if (cached != nil) self.coverView.image = cached;
		else if (url != nil) {
			__weak LMNowPlayingVC *weakSelf = self;
			[[LMImageLoader shared] loadLargeImageWithURL:url completion:^(UIImage *image) {
				if (image != nil) weakSelf.coverView.image = image;
			}];
		}
	}
	if (self.showingLyrics) [self loadLyricsIfNeeded:track];
}

- (void)updateTime {
	double cur = [[LMMediaEngine shared] currentTime];
	double dur = [[LMMediaEngine shared] duration];
	self.slider.duration = dur;
	if (!self.slider.dragging) [self.slider setCurrentTime:cur];
	long c = (long)cur, d = (long)dur;
	self.timeLabel.text = [NSString stringWithFormat:@"%ld:%02ld / %ld:%02ld", c/60, c%60, d/60, d%60];
}

- (void)tick {
	[self updateTime];
	if (self.showingLyrics) [self.lyricView updateToTimeMs:(NSInteger)([[LMMediaEngine shared] currentTime] * 1000.0)];
}

- (void)toggleLyrics {
	self.showingLyrics = !self.showingLyrics;
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	if (self.showingLyrics) {
		[self loadLyricsIfNeeded:track];
		self.lyricView.alpha = 0.0;
		self.lyricView.hidden = NO;
		[UIView animateWithDuration:0.15 animations:^{
			self.lyricView.alpha = 1.0; self.coverView.alpha = 0.0;
		} completion:^(BOOL finished) { self.coverView.hidden = YES; self.coverView.alpha = 1.0; }];
	} else {
		self.coverView.hidden = NO;
		self.coverView.alpha = 0.0;
		[UIView animateWithDuration:0.15 animations:^{
			self.coverView.alpha = 1.0; self.lyricView.alpha = 0.0;
		} completion:^(BOOL finished) { self.lyricView.hidden = YES; self.lyricView.alpha = 1.0; }];
	}
}

- (void)loadLyricsIfNeeded:(LMTrack *)track {
	if (track == nil) return;
	if (track.isLocal) {
		self.lyricView.lines = [[LMLocalMusicService shared] lyricsForLocalTrack:track];
		return;
	}
	if (self.lyricTrackId == track.trackId) return;
	self.lyricTrackId = track.trackId;
	__weak LMNowPlayingVC *weakSelf = self;
	[[LMLyricService shared] linesForTrackId:track.trackId completion:^(NSArray *lines, NSError *error) {
		weakSelf.lyricView.lines = lines;
	}];
}

- (void)togglePlay { [[LMPlaybackCoordinator shared] togglePlayPause]; [self refresh]; }
- (void)nextTrack { [[LMPlaybackCoordinator shared] next]; [self refresh]; }
- (void)prev { [[LMPlaybackCoordinator shared] previous]; [self refresh]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }

- (void)openQueue {
	LMQueueVC *vc = [[LMQueueVC alloc] init];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
	nav.navigationBar.barStyle = UIBarStyleBlackOpaque;
	nav.navigationBar.tintColor = LMColorAccent();
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)openSleep {
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"睡眠定时"
		delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil
		otherButtonTitles:@"15 分钟倒计时", @"播完本曲停止", nil];
	[sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
	if (buttonIndex == 0) {
		[[LMPlaybackCoordinator shared] startSleepTimer:900];
	} else if (buttonIndex == 1) {
		[[LMPlaybackCoordinator shared] startSleepAfterCurrentTrack];
	}
}

@end
