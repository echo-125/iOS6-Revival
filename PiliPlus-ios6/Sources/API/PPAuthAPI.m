#import "PPAuthAPI.h"
#import "PPAppSigner.h"
#import "PPNetworkClient.h"

static NSString *PPAuthString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static NSInteger PPAuthInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}

@interface PPAuthQRCodeResult ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, copy, readwrite) NSString *authCode;
@property (nonatomic, copy, readwrite) NSString *authCodePrefix;
@property (nonatomic, copy, readwrite) NSString *qrURL;
@property (nonatomic, copy, readwrite) NSString *qrURLHost;
@property (nonatomic, assign, readwrite) NSInteger qrURLLength;
@end
@implementation PPAuthQRCodeResult
@end

@interface PPAuthPollResult ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, copy, readwrite) NSString *accessToken;
@property (nonatomic, copy, readwrite) NSString *refreshToken;
@property (nonatomic, copy, readwrite) NSString *mid;
@property (nonatomic, copy, readwrite) NSString *uname;
@property (nonatomic, copy, readwrite) NSString *face;
@property (nonatomic, copy, readwrite) NSArray *cookies;
@end
@implementation PPAuthPollResult
@end

@implementation PPAuthAPI
+ (instancetype)sharedAPI {
    static PPAuthAPI *sharedAPI = nil;
    if (sharedAPI == nil) sharedAPI = [[PPAuthAPI alloc] init];
    return sharedAPI;
}

- (PPAuthQRCodeResult *)requestTVQRCodeWithError:(NSError **)error {
    PPAuthQRCodeResult *result = [[PPAuthQRCodeResult alloc] init];
    NSDictionary *rawParams = @{@"local_id": @"0", @"platform": @"android", @"mobi_app": @"android_hd"};
    NSDictionary *params = [[PPAppSigner sharedSigner] signedParametersForParameters:rawParams];
    NSString *url = @"https://passport.bilibili.com/x/passport-tv-login/qrcode/auth_code";
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] POSTQueryJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindApp extraHeaders:nil timeout:20.0 statusCode:&status error:&requestError];
    result.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPAuthInteger([root objectForKey:@"code"]);
    result.message = PPAuthString([root objectForKey:@"message"]) ?: @"";
    NSDictionary *data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        result.authCode = PPAuthString([data objectForKey:@"auth_code"]) ?: @"";
        result.qrURL = PPAuthString([data objectForKey:@"url"]) ?: @"";
    } else {
        result.authCode = @"";
        result.qrURL = @"";
    }
    result.authCodePrefix = [result.authCode length] > 6 ? [result.authCode substringToIndex:6] : result.authCode;
    NSURL *qr = [NSURL URLWithString:result.qrURL];
    result.qrURLHost = [qr host] ?: @"";
    result.qrURLLength = (NSInteger)[result.qrURL length];
    return result;
}

- (PPAuthPollResult *)pollTVQRCode:(NSString *)authCode error:(NSError **)error {
    PPAuthPollResult *result = [[PPAuthPollResult alloc] init];
    NSDictionary *params = [[PPAppSigner sharedSigner] signedParametersForParameters:@{@"auth_code": authCode ?: @"", @"local_id": @"0"}];
    NSString *url = @"https://passport.bilibili.com/x/passport-tv-login/qrcode/poll";
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] POSTQueryJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindApp extraHeaders:nil timeout:20.0 statusCode:&status error:&requestError];
    result.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPAuthInteger([root objectForKey:@"code"]);
    result.message = PPAuthString([root objectForKey:@"message"]) ?: @"";
    result.accessToken = @"";
    result.refreshToken = @"";
    result.mid = @"";
    result.uname = @"";
    result.face = @"";
    result.cookies = @[];
    NSDictionary *data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        NSDictionary *tokenInfo = [data objectForKey:@"token_info"];
        if ([tokenInfo isKindOfClass:[NSDictionary class]]) {
            result.accessToken = PPAuthString([tokenInfo objectForKey:@"access_token"]) ?: @"";
            result.refreshToken = PPAuthString([tokenInfo objectForKey:@"refresh_token"]) ?: @"";
            NSString *tokenMid = PPAuthString([tokenInfo objectForKey:@"mid"]);
            if ([tokenMid length] > 0) result.mid = tokenMid;
        }
        NSString *mid = PPAuthString([data objectForKey:@"mid"]);
        if ([mid length] > 0) result.mid = mid;
        result.uname = PPAuthString([data objectForKey:@"uname"]) ?: @"";
        result.face = PPAuthString([data objectForKey:@"face"]) ?: @"";
        NSDictionary *cookieInfo = [data objectForKey:@"cookie_info"];
        if ([cookieInfo isKindOfClass:[NSDictionary class]]) {
            NSArray *cookies = [cookieInfo objectForKey:@"cookies"];
            if ([cookies isKindOfClass:[NSArray class]]) result.cookies = cookies;
        }
    }
    return result;
}
@end
