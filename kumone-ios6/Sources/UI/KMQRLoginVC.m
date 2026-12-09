#import "KMQRLoginVC.h"

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMToast.h"
#import "KMUITheme.h"

static const NSTimeInterval kKMPollInterval = 2.0;
static const CGFloat kKMQRTop = 24.0;
static const CGFloat kKMStatusTop = 240.0;

@interface KMQRLoginVC ()
@property (nonatomic, strong) KMImageView *qrView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, copy) NSString *qrKey;
@property (nonatomic, assign) BOOL finished;
@end

@implementation KMQRLoginVC

- (instancetype)init {
	self = [super initWithNibName:nil bundle:nil];
	if (self) {
		self.title = @"扫码登录";
		_finished = NO;
	}
	return self;
}

- (void)dealloc {
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[self.pollTimer invalidate];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	self.view.opaque = YES;
	self.view.backgroundColor = KMColorPlayerBackground();

	self.qrView = [[KMImageView alloc] initWithFrame:
		CGRectMake((kKMScreenWidth - kKMQRCodeSize) / 2.0, kKMQRTop,
				   kKMQRCodeSize, kKMQRCodeSize)];
	self.qrView.opaque = YES;
	self.qrView.backgroundColor = [UIColor whiteColor];
	self.qrView.contentMode = UIViewContentModeScaleToFill;
	[self.view addSubview:self.qrView];

	self.statusLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(16.0, kKMStatusTop, kKMScreenWidth - 32.0, 22.0)];
	self.statusLabel.opaque = YES;
	self.statusLabel.backgroundColor = KMColorPlayerBackground();
	self.statusLabel.font = [UIFont systemFontOfSize:14.0];
	self.statusLabel.textColor = KMColorText();
	self.statusLabel.textAlignment = NSTextAlignmentCenter;
	self.statusLabel.text = @"正在获取二维码…";
	[self.view addSubview:self.statusLabel];

	self.hintLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(16.0, kKMStatusTop + 28.0, kKMScreenWidth - 32.0, 60.0)];
	self.hintLabel.opaque = YES;
	self.hintLabel.backgroundColor = KMColorPlayerBackground();
	self.hintLabel.font = [UIFont systemFontOfSize:12.0];
	self.hintLabel.textColor = KMColorSubText();
	self.hintLabel.textAlignment = NSTextAlignmentCenter;
	self.hintLabel.numberOfLines = 0;
	self.hintLabel.text = @"用网易云音乐 App 扫描二维码并确认登录";
	[self.view addSubview:self.hintLabel];

	[self startLogin];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[self.pollTimer invalidate];
	self.pollTimer = nil;
}

#pragma mark - Flow

- (void)startLogin {
	__weak KMQRLoginVC *weakSelf = self;
	[[KMAPIClient sharedClient] createQR:^(NSString *key, UIImage *qrImage, NSError *error) {
		KMQRLoginVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		if (error != nil || [key length] == 0 || qrImage == nil) {
			strongSelf.statusLabel.text = [NSString stringWithFormat:@"获取二维码失败：%@",
										   [error localizedDescription] ?: @"未知错误"];
			return;
		}
		strongSelf.qrKey = key;
		strongSelf.qrView.image = qrImage;
		strongSelf.statusLabel.text = @"等待扫码…";
		[strongSelf startPolling];
	}];
}

- (void)startPolling {
	[self.pollTimer invalidate];
	self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:kKMPollInterval
													  target:self
													selector:@selector(poll)
													userInfo:nil
													 repeats:YES];
}

- (void)poll {
	if (self.finished || [self.qrKey length] == 0) {
		return;
	}
	__weak KMQRLoginVC *weakSelf = self;
	[[KMAPIClient sharedClient] checkQRWithKey:self.qrKey completion:^(NSInteger code, NSString *nickname, NSError *error) {
		KMQRLoginVC *strongSelf = weakSelf;
		if (strongSelf == nil || strongSelf.finished) {
			return;
		}
		if (error != nil) {
			[[KMDiagnostics shared] log:@"qr: check failed %@", [error localizedDescription]];
			return;
		}
		switch (code) {
			case 800:
				[strongSelf finishWithMessage:@"二维码已过期，正在重新获取…" success:NO];
				[strongSelf startLogin];
				break;
			case 801:
				strongSelf.statusLabel.text = @"等待扫码…";
				break;
			case 802:
				strongSelf.statusLabel.text = @"已扫码，请在手机上确认";
				break;
			case 803:
				[strongSelf finishWithMessage:[NSString stringWithFormat:@"登录成功 %@", nickname] success:YES];
				break;
			default:
				strongSelf.statusLabel.text = [NSString stringWithFormat:@"未知状态 %ld", (long)code];
				break;
		}
	}];
}

- (void)finishWithMessage:(NSString *)message success:(BOOL)success {
	[self.pollTimer invalidate];
	self.pollTimer = nil;
	self.statusLabel.text = message;
	[[KMDiagnostics shared] log:@"qr: %@", message];

	if (!success) {
		return;
	}
	self.finished = YES;
	[KMToast showMessage:@"登录成功"];
	if (self.loginCompletion) {
		self.loginCompletion();
	}
	[self performSelector:@selector(popSelf) withObject:nil afterDelay:1.0];
}

- (void)popSelf {
	[self.navigationController popViewControllerAnimated:YES];
}

@end
