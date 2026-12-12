#import "LMQRLoginVC.h"
#import "LMTheme.h"
#import "LMNetEaseAuth.h"
#import "LMSessionStore.h"
#import "LMBackButton.h"

enum {
	LMTagQRCode = 5701,
	LMTagQRStatus = 5702,
	LMTagQRGenerate = 5703,
};

@interface LMQRLoginVC ()
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIImageView *qrView;
@property (nonatomic, strong) UIImageView *qrCard;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, copy) NSString *currentKey;
@property (nonatomic, assign) NSInteger pollTicks;
- (BOOL)isLoggedInNow;
@end

@implementation LMQRLoginVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"账号登录";
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;
	[LMBackButton installBackOn:self];

	UIImageView *statusCard = [[UIImageView alloc] initWithFrame:CGRectMake(12, 12, 296, 64)];
	statusCard.image = LMImageCard(10.0);
	statusCard.opaque = YES;
	[self.view addSubview:statusCard];

	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(28, 21, 264, 46)];
	self.statusLabel.tag = LMTagQRStatus;
	self.statusLabel.backgroundColor = LMColorSurface();
	self.statusLabel.opaque = YES;
	self.statusLabel.numberOfLines = 2;
	self.statusLabel.textColor = LMColorTextSecondary();
	self.statusLabel.font = LMFontSub();
	self.statusLabel.text = @"检查登录状态…";
	[self.view addSubview:self.statusLabel];

	self.qrCard = [[UIImageView alloc] initWithFrame:CGRectMake(12, 88, 296, 180)];
	self.qrCard.image = LMImageCardFilled(10.0, LMColorElevated(), LMColorLineStrong());
	self.qrCard.opaque = YES;
	[self.view addSubview:self.qrCard];

	self.qrView = [[UIImageView alloc] initWithFrame:CGRectMake(90, 107, 140, 140)];
	self.qrView.tag = LMTagQRCode;
	self.qrView.backgroundColor = [UIColor whiteColor];
	self.qrView.opaque = YES;
	self.qrView.contentMode = UIViewContentModeScaleToFill;
	[self.view addSubview:self.qrView];

	UIButton *qrButton = [UIButton buttonWithType:UIButtonTypeCustom];
	qrButton.frame = CGRectMake(12, 282, 296, 38);
	qrButton.tag = LMTagQRGenerate;
	qrButton.backgroundColor = LMColorBase();
	qrButton.opaque = YES;
	[qrButton setBackgroundImage:LMImageCapsule(LMColorAccent(), LMColorAccent(), 38.0)
		forState:UIControlStateNormal];
	[qrButton setTitle:@"生成登录二维码" forState:UIControlStateNormal];
	[qrButton setTitleColor:LMColorSunken() forState:UIControlStateNormal];
	qrButton.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:15.0];
	[qrButton addTarget:self action:@selector(onCreateQR) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:qrButton];

	UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16, 332, 288, 36)];
	hint.backgroundColor = LMColorBase();
	hint.opaque = YES;
	hint.numberOfLines = 2;
	hint.font = LMFontCaption();
	hint.textColor = LMColorTextMuted();
	hint.text = @"用网易云音乐 App 扫码，并在手机上确认登录；登录态保存在本机，清理缓存不会丢失。";
	[self.view addSubview:hint];

	[self refreshStatus];
	if (![[LMSessionStore shared] loggedIn]) {
		__weak LMQRLoginVC *weakSelf = self;
		[[LMNetEaseAuth shared] resolveInitialSessionWithCompletion:
			^(BOOL loggedIn, BOOL migrated, NSError *error) {
				LMQRLoginVC *self_ = weakSelf;
				if (self_ == nil) return;
				[self_ refreshStatus];
				if (![self_ isLoggedInNow]) [self_ onCreateQR];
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
		self.statusLabel.text = [NSString stringWithFormat:@"已登录 · %@\nuid=%@",
			([nick length] > 0 ? nick : @"网易云用户"), [store uid]];
		self.statusLabel.textColor = LMColorTextPrimary();
		self.statusLabel.backgroundColor = LMColorSurface();
	} else {
		self.statusLabel.text = @"未登录\n生成二维码后扫码登录";
		self.statusLabel.textColor = LMColorTextSecondary();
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
		self_.statusLabel.textColor = LMColorTextSecondary();
		// The QR request is a network round-trip; the user may have popped the
		// screen while it was in flight. Starting a 2 Hz poll timer on a
		// controller with no window would keep it (and its block) alive forever.
		if (self_.view.window == nil) return;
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
					self_.statusLabel.text = [NSString stringWithFormat:@"登录成功 · %@", nick];
					self_.statusLabel.textColor = LMColorSuccess();
					self_.qrView.image = nil;
					break;
				}
				default:
					self_.statusLabel.text = [NSString stringWithFormat:@"未知状态 %ld", (long)code];
					break;
			}
		}];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self stopPolling];
}

@end