#import "PPCookieImportViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPTheme.h"
#import "PPCookieStore.h"
#import "PPPersonalAPI.h"

@implementation PPCookieImportViewController {
    UITextView *_textView;
    UIButton *_submitButton;
    UILabel *_statusLabel;
    BOOL _submitting;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"导入 Cookie";
    self.view.backgroundColor = [PPTheme pageBackground];
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    UILabel *prompt = [PPTheme labelWithFrame:CGRectMake(12.0, 8.0, width - 24.0, 18.0)
                                        font:[PPTheme fontOfSize:12.0]
                                       color:[PPTheme secondaryTextColor]];
    prompt.text = @"粘贴浏览器中的 Cookie（需包含 SESSDATA 与 bili_jct）";
    [self.view addSubview:prompt];
    _textView = [[UITextView alloc] initWithFrame:CGRectMake(12.0, 30.0, width - 24.0, 150.0)];
    _textView.font = [PPTheme fontOfSize:12.0];
    _textView.textColor = [PPTheme textColor];
    _textView.backgroundColor = [PPTheme groupBackground];
    _textView.layer.cornerRadius = 6.0;
    _textView.clipsToBounds = YES;
    _textView.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _textView.autocorrectionType = UITextAutocorrectionTypeNo;
    _textView.returnKeyType = UIReturnKeyDone;
    [self.view addSubview:_textView];
    _submitButton = [UIButton buttonWithType:UIButtonTypeCustom];
    _submitButton.frame = CGRectMake(12.0, 192.0, width - 24.0, 40.0);
    _submitButton.backgroundColor = [PPTheme pinkColor];
    _submitButton.layer.cornerRadius = 6.0;
    _submitButton.titleLabel.font = [PPTheme fontOfSize:14.0];
    [_submitButton setTitle:@"校验并登录" forState:UIControlStateNormal];
    [_submitButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [_submitButton addTarget:self action:@selector(submitTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_submitButton];
    _statusLabel = [PPTheme labelWithFrame:CGRectMake(12.0, 242.0, width - 24.0, 70.0)
                                     font:[PPTheme fontOfSize:12.5]
                                    color:[PPTheme secondaryTextColor]];
    _statusLabel.numberOfLines = 0;
    _statusLabel.text = @"校验通过后会保存为独立账号；Cookie 不会写入日志或证据文件。";
    [self.view addSubview:_statusLabel];
}

- (void)submitTapped {
    if (_submitting) return;
    NSString *cookieHeader = [_textView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([cookieHeader length] == 0) {
        _statusLabel.text = @"请输入 Cookie";
        return;
    }
    [_textView resignFirstResponder];
    _submitting = YES;
    _submitButton.enabled = NO;
    _statusLabel.text = @"正在校验 Cookie...";
    __weak PPCookieImportViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSDictionary *data = [[PPPersonalAPI sharedAPI] validateCookieHeader:cookieHeader error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPCookieImportViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_submitting = NO;
                strongSelf->_submitButton.enabled = YES;
                if (data == nil) {
                    strongSelf->_statusLabel.text = @"Cookie 无效、已过期或不是完整的登录 Cookie";
                    return;
                }
                NSDictionary *parsed = [PPCookieStore parseCookieHeaderString:cookieHeader];
                NSString *uid = [data objectForKey:@"mid"];
                if (![uid isKindOfClass:[NSString class]]) uid = [NSString stringWithFormat:@"%@", [data objectForKey:@"mid"] ?: @""];
                NSString *name = [data objectForKey:@"uname"];
                if (![name isKindOfClass:[NSString class]]) name = [data objectForKey:@"name"];
                if (![name isKindOfClass:[NSString class]]) name = @"";
                NSString *face = [data objectForKey:@"face"];
                if (![face isKindOfClass:[NSString class]]) face = @"";
                NSString *accessKey = [parsed objectForKey:PPCookieKeyAccessKey];
                NSString *refreshToken = [parsed objectForKey:PPCookieKeyRefreshToken];
                BOOL saved = (uid != nil && [uid length] > 0 && [uid length] < 32 &&
                              [[PPCookieStore sharedStore] addAccountWithUID:uid name:name face:face values:parsed accessKey:accessKey refreshToken:refreshToken]);
                if (saved) {
                    strongSelf->_textView.text = @"";
                    strongSelf->_statusLabel.text = [NSString stringWithFormat:@"登录成功：%@\n可点击左上角返回使用", [name length] > 0 ? name : uid];
                } else {
                    strongSelf->_statusLabel.text = @"账号信息不完整，无法保存登录";
                }
            });
        }
    });
}

@end
