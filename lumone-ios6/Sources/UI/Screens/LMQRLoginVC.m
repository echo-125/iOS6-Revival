#import "LMQRLoginVC.h"
#import "LMTheme.h"
#import "LMNetEaseAuth.h"
#import "LMNetEaseProvider.h"
#import "LMSessionStore.h"
#import "LMLibraryService.h"
#import "LMPlaybackCoordinator.h"
#import "LMMediaEngine.h"
#import "LMTrack.h"
#import "LMDiagnostics.h"
#import "LMBackButton.h"

@interface LMQRLoginVC ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIImageView *qrView;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, copy) NSString *currentKey;
@property (nonatomic, assign) NSInteger pollTicks;
- (BOOL)isLoggedInNow;
@end

@implementation LMQRLoginVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"我的";
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;
	[LMBackButton installBackOn:self];

	// Content area on a 4s is ~367pt tall (480 - status 20 - nav 44 - tab 49).
	// Keep every control above y=330 so nothing hides behind the tab bar.
	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 6.0, 288.0, 22.0)];
	title.backgroundColor = LMColorBase();
	title.opaque = YES;
	title.textColor = LMColorTextPrimary();
	title.font = LMFontTitle();
	title.text = @"账号（P2 临时页）";
	[self.view addSubview:title];

	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 30.0, 288.0, 34.0)];
	self.statusLabel.backgroundColor = LMColorBase();
	self.statusLabel.opaque = YES;
	self.statusLabel.numberOfLines = 2;
	self.statusLabel.textColor = LMColorTextSecondary();
	self.statusLabel.font = LMFontSub();
	self.statusLabel.text = @"检查登录状态…";
	[self.view addSubview:self.statusLabel];

	self.qrView = [[UIImageView alloc] initWithFrame:CGRectMake(90.0, 70.0, 140.0, 140.0)];
	self.qrView.backgroundColor = [UIColor whiteColor];
	self.qrView.opaque = YES;
	self.qrView.contentMode = UIViewContentModeScaleToFill;
	[self.view addSubview:self.qrView];

	UIButton *qrButton = [UIButton buttonWithType:UIButtonTypeCustom];
	qrButton.frame = CGRectMake(16.0, 218.0, 288.0, 34.0);
	qrButton.backgroundColor = LMColorRaised();
	qrButton.opaque = YES;
	[qrButton setTitle:@"生成登录二维码" forState:UIControlStateNormal];
	[qrButton setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	[qrButton addTarget:self action:@selector(onCreateQR) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:qrButton];

	UIButton *probeButton = [UIButton buttonWithType:UIButtonTypeCustom];
	probeButton.frame = CGRectMake(16.0, 256.0, 288.0, 34.0);
	probeButton.backgroundColor = LMColorRaised();
	probeButton.opaque = YES;
	[probeButton setTitle:@"拉取样例（歌单/搜索/云盘）" forState:UIControlStateNormal];
	[probeButton setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	[probeButton addTarget:self action:@selector(onProbe) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:probeButton];

	// Minimal P3 playback debug row.
	NSArray *titles = @[@"播放", @"暂停", @"下一", @"+30s"];
	for (NSUInteger i = 0; i < [titles count]; i++) {
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.frame = CGRectMake(8.0 + i * 78.0, 298.0, 70.0, 30.0);
		b.backgroundColor = LMColorRaised();
		b.opaque = YES;
		[b setTitle:[titles objectAtIndex:i] forState:UIControlStateNormal];
		[b setTitleColor:LMColorAccent() forState:UIControlStateNormal];
		b.tag = (NSInteger)i;
		[b addTarget:self action:@selector(onPlaybackAction:) forControlEvents:UIControlEventTouchUpInside];
		[self.view addSubview:b];
	}

	[self refreshStatus];
	if (![[LMSessionStore shared] loggedIn]) {
		__weak LMQRLoginVC *weakSelf = self;
		[[LMNetEaseAuth shared] resolveInitialSessionWithCompletion:^(BOOL loggedIn, BOOL migrated, NSError *error) {
			LMQRLoginVC *self_ = weakSelf;
			if (self_ == nil) return;
			[self_ refreshStatus];
			if (![self_ isLoggedInNow]) {
				[self_ onCreateQR];
			}
		}];
	}
}

- (BOOL)isLoggedInNow {
	return [[LMSessionStore shared] loggedIn];
}

- (void)refreshStatus {
	LMSessionStore *store = [LMSessionStore shared];
	if ([store loggedIn]) {
		NSString *nick = [store nickname];
		self.statusLabel.text = [NSString stringWithFormat:@"已登录 uid=%@ nick=%@",
			[store uid], ([nick length] > 0 ? nick : @"(未拉取)")];
	} else {
		self.statusLabel.text = @"未登录";
	}
}

- (void)onCreateQR {
	self.statusLabel.text = @"请求二维码…";
	__weak LMQRLoginVC *weakSelf = self;
	[[LMNetEaseAuth shared] createQRCodeWithCompletion:^(NSString *key, UIImage *image, NSError *error) {
		LMQRLoginVC *self_ = weakSelf;
		if (self_ == nil) return;
		if (error != nil || [key length] == 0 || image == nil) {
			self_.statusLabel.text = @"二维码获取失败，请重试";
			return;
		}
		self_.currentKey = key;
		self_.qrView.image = image;
		self_.statusLabel.text = @"等待扫码…";
		[self_ startPolling];
	}];
}

- (void)startPolling {
	[self stopPolling];
	self.pollTicks = 0;
	self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:2.0
		target:self selector:@selector(onPollTick) userInfo:nil repeats:YES];
}

- (void)stopPolling {
	if (self.pollTimer != nil) {
		[self.pollTimer invalidate];
		self.pollTimer = nil;
	}
}

- (void)onPollTick {
	if ([self.currentKey length] == 0) {
		[self stopPolling];
		return;
	}
	self.pollTicks++;
	if (self.pollTicks > 150) {
		[self stopPolling];
		self.statusLabel.text = @"二维码已过期，请重新生成";
		return;
	}
	__weak LMQRLoginVC *weakSelf = self;
	[[LMNetEaseAuth shared] checkQRWithKey:self.currentKey
		completion:^(NSInteger code, NSString *nickname, NSError *error) {
			LMQRLoginVC *self_ = weakSelf;
			if (self_ == nil) return;
			if (error != nil) {
				self_.statusLabel.text = @"轮询出错（继续）";
				return;
			}
			switch (code) {
				case 800:
					self_.statusLabel.text = @"二维码已过期，重新获取…";
					[self_ stopPolling];
					[self_ onCreateQR];
					break;
				case 801:
					self_.statusLabel.text = @"等待扫码…";
					break;
				case 802:
					self_.statusLabel.text = @"已扫码，请在手机上确认…";
					break;
				case 803: {
					[self_ stopPolling];
					NSString *nick = ([nickname length] > 0) ? nickname : @"(已登录)";
					self_.statusLabel.text = [NSString stringWithFormat:@"登录成功：%@", nick];
					self_.qrView.image = nil;
					break;
				}
				default:
					self_.statusLabel.text = [NSString stringWithFormat:@"未知状态 %ld", (long)code];
					break;
			}
		}];
}

- (void)onProbe {
	self.statusLabel.text = @"拉取中…";
	__weak LMQRLoginVC *weakSelf = self;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:5
		completion:^(NSArray *playlists, BOOL hasMore, NSError *playlistError) {
			LMQRLoginVC *self_ = weakSelf;
			if (self_ == nil) return;
			NSString *plDesc = playlistError ? @"失败" :
				[NSString stringWithFormat:@"%lu", (unsigned long)[playlists count]];
			[[LMLibraryService shared] searchWithKeywords:@"周杰伦" type:LMSearchTypeSong
				limit:5 offset:0
				completion:^(NSArray *items, BOOL more, NSError *searchError) {
					LMQRLoginVC *self2 = weakSelf;
					if (self2 == nil) return;
					NSString *searchDesc = searchError ? @"失败" :
						[NSString stringWithFormat:@"%lu", (unsigned long)[items count]];
					self2.statusLabel.text = [NSString stringWithFormat:@"歌单=%@ 搜索=%@",
						plDesc, searchDesc];
				}];
		}];
}

- (void)onPlaybackAction:(UIButton *)sender {
	LMPlaybackCoordinator *c = [LMPlaybackCoordinator shared];
	if (sender.tag == 0) {
		if ([[c queue] count] == 0) {
			self.statusLabel.text = @"解析可播曲目…";
			__weak LMQRLoginVC *weakSelf = self;
			[[LMNetEaseProvider shared] searchWithKeywords:@"周杰伦" type:LMSearchTypeSong
				limit:5 offset:0
				completion:^(NSArray *items, BOOL hasMore, NSError *error) {
					LMQRLoginVC *self_ = weakSelf;
					if (self_ == nil) return;
					if ([items count] == 0) {
						self_.statusLabel.text = @"未找到可播曲目";
						return;
					}
					[c setQueue:items startIndex:0];
					[c play];
					self_.statusLabel.text = [NSString stringWithFormat:@"播放：%@",
						[(LMTrack *)[items objectAtIndex:0] name]];
				}];
		} else {
			[c play];
			self.statusLabel.text = @"▶ 播放";
		}
	} else if (sender.tag == 1) {
		[c pause];
		self.statusLabel.text = @"⏸ 暂停";
	} else if (sender.tag == 2) {
		[c next];
		self.statusLabel.text = @"⏭ 下一首";
	} else {
		double t = [[LMMediaEngine shared] currentTime] + 30.0;
		[c seekTo:t];
		self.statusLabel.text = [NSString stringWithFormat:@"Seek %.0fs", t];
	}
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self stopPolling];
}

@end
