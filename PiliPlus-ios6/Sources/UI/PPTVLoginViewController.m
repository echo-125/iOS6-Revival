#import "PPTVLoginViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPTheme.h"
#import "PPAuthAPI.h"
#import "PPQRCodeGenerator.h"
#import "PPCookieStore.h"

@implementation PPTVLoginViewController {
    UIImageView *_qrImageView;
    UILabel *_statusLabel;
    UILabel *_hintLabel;
    NSTimer *_pollTimer;
    NSString *_authCode;
    BOOL _polling;
    BOOL _requesting;
    BOOL _autoRefreshing;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"TV 扫码登录";
    self.view.backgroundColor = [PPTheme pageBackground];
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    _qrImageView = [[UIImageView alloc] initWithFrame:CGRectMake((width - 200.0) / 2.0, 28.0, 200.0, 200.0)];
    _qrImageView.backgroundColor = [UIColor whiteColor];
    _qrImageView.contentMode = UIViewContentModeCenter;
    _qrImageView.opaque = YES;
    [self.view addSubview:_qrImageView];
    UIView *frame = [[UIView alloc] initWithFrame:CGRectMake(_qrImageView.frame.origin.x - 4.0, 24.0, 208.0, 208.0)];
    frame.backgroundColor = [PPTheme pageBackground];
    frame.layer.borderColor = [PPTheme separatorColor].CGColor;
    frame.layer.borderWidth = 1.0;
    [self.view insertSubview:frame belowSubview:_qrImageView];
    _statusLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 244.0, width - 32.0, 52.0)
                                     font:[PPTheme fontOfSize:13.5]
                                    color:[PPTheme textColor]];
    _statusLabel.textAlignment = NSTextAlignmentCenter;
    _statusLabel.numberOfLines = 0;
    _statusLabel.text = @"正在申请二维码...";
    [self.view addSubview:_statusLabel];
    _hintLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 304.0, width - 32.0, 70.0)
                                    font:[PPTheme fontOfSize:11.5]
                                   color:[PPTheme weakTextColor]];
    _hintLabel.textAlignment = NSTextAlignmentCenter;
    _hintLabel.numberOfLines = 0;
    _hintLabel.text = @"请使用哔哩哔哩手机客户端扫码并在手机上确认。\n二维码约 180 秒有效，过期会自动刷新。\n登录凭据仅保存在本机应用数据中，不会写入日志。";
    [self.view addSubview:_hintLabel];
    [self requestNewCode];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (_pollTimer != nil) { [_pollTimer invalidate]; _pollTimer = nil; }
}

- (void)dealloc {
    if (_pollTimer != nil) [_pollTimer invalidate];
}

- (void)requestNewCode {
    if (_requesting) return;
    _requesting = YES;
    _authCode = nil;
    _qrImageView.image = nil;
    _statusLabel.text = @"正在申请二维码...";
    __weak PPTVLoginViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPAuthQRCodeResult *qr = [[PPAuthAPI sharedAPI] requestTVQRCodeWithError:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPTVLoginViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_requesting = NO;
                strongSelf->_autoRefreshing = NO;
                if (qr.apiCode == 0 && [qr.authCode length] > 0 && [qr.qrURL length] > 0) {
                    strongSelf->_authCode = [qr.authCode copy];
                    UIImage *image = [PPQRCodeGenerator qrImageForString:qr.qrURL pixelSize:190.0];
                    if (image != nil) {
                        strongSelf->_qrImageView.image = image;
                        strongSelf->_statusLabel.text = @"请扫码登录（纯 C 位图二维码）";
                    } else {
                        strongSelf->_statusLabel.text = @"二维码生成失败，请返回重试或使用 Cookie 导入";
                    }
                    [strongSelf startPolling];
                } else {
                    strongSelf->_statusLabel.text = [NSString stringWithFormat:@"申请二维码失败（%ld）\n请返回重试或使用 Cookie 导入", (long)qr.apiCode];
                }
            });
        }
    });
}

- (void)startPolling {
    if (_pollTimer != nil) [_pollTimer invalidate];
    _pollTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self selector:@selector(pollTimerFired:) userInfo:nil repeats:YES];
}

- (void)pollTimerFired:(NSTimer *)timer {
    (void)timer;
    if (_polling || _requesting || _autoRefreshing || [_authCode length] == 0) return;
    _polling = YES;
    NSString *authCode = [_authCode copy];
    __weak PPTVLoginViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPAuthPollResult *poll = [[PPAuthAPI sharedAPI] pollTVQRCode:authCode error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPTVLoginViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_polling = NO;
                if (poll.apiCode == 0) {
                    if (strongSelf->_pollTimer != nil) { [strongSelf->_pollTimer invalidate]; strongSelf->_pollTimer = nil; }
                    NSMutableDictionary *values = [NSMutableDictionary dictionary];
                    for (id cookie in poll.cookies) {
                        if (![cookie isKindOfClass:[NSDictionary class]]) continue;
                        id name = [cookie objectForKey:@"name"];
                        id value = [cookie objectForKey:@"value"];
                        if ([name isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]] &&
                            [(NSString *)name length] > 0 && [(NSString *)value length] > 0) {
                            [values setObject:value forKey:name];
                        }
                    }
                    NSString *uid = [poll.mid length] > 0 ? poll.mid : @"tv_login";
                    NSString *name = [poll.uname length] > 0 ? poll.uname : [@"B站账号 " stringByAppendingString:uid];
                    BOOL saved = [[PPCookieStore sharedStore] addAccountWithUID:uid name:name face:poll.face values:values accessKey:poll.accessToken refreshToken:poll.refreshToken];
                    strongSelf->_qrImageView.image = nil;
                    strongSelf->_statusLabel.text = saved ? @"登录成功，已切换为当前账号\n点击左上角返回即可使用" : @"登录成功但账号保存失败，请重试";
                } else if (poll.apiCode == 86039) {
                    strongSelf->_statusLabel.text = @"等待扫码确认...";
                } else if (poll.apiCode == 86038) {
                    if (strongSelf->_autoRefreshing) return;
                    strongSelf->_autoRefreshing = YES;
                    strongSelf->_statusLabel.text = @"二维码已过期，正在刷新...";
                    strongSelf->_qrImageView.image = nil;
                    [strongSelf requestNewCode];
                } else {
                    strongSelf->_statusLabel.text = [NSString stringWithFormat:@"等待登录结果（%ld）%@", (long)poll.apiCode, poll.message ?: @""];
                }
            });
        }
    });
}

@end
