#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

typedef void (^LMAuthQRCompletion)(NSString *key, UIImage *image, NSError *error);
typedef void (^LMAuthPollCompletion)(NSInteger code, NSString *nickname, NSError *error);

// QR-login flow against NetEase eapi:
//   /login/qrcode/unikey (800/801/802/803 poll via /login/qrcode/client/login)
@interface LMNetEaseAuth : NSObject

+ (instancetype)shared;

- (void)createQRCodeWithCompletion:(LMAuthQRCompletion)completion;
- (void)checkQRWithKey:(NSString *)key completion:(LMAuthPollCompletion)completion;
- (BOOL)isLoggedIn;

// Scheme C: if not logged in and a legacy session file exists, probe its cookies
// against /api/nuser/account/get. Valid -> migrateLegacySession (rename .bak);
// invalid -> archiveLegacySessionWithoutImporting. Completion tells whether the
// result is a usable login.
- (void)resolveInitialSessionWithCompletion:(void (^)(BOOL loggedIn, BOOL migrated, NSError *error))completion;

@end
