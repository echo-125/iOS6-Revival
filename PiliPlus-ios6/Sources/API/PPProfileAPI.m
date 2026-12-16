#import "PPProfileAPI.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"

static NSString *PPProfileString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static NSInteger PPProfileInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}
static long long PPProfileLongLong(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}

@interface PPUserProfile ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, assign, readwrite) BOOL isLogin;
@property (nonatomic, assign, readwrite) long long mid;
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSString *face;
@property (nonatomic, assign, readwrite) NSInteger level;
@property (nonatomic, assign, readwrite) long long coins;
@property (nonatomic, copy, readwrite) NSString *vipLabel;
@end
@implementation PPUserProfile
@end

@implementation PPProfileAPI
+ (instancetype)sharedAPI {
    static PPProfileAPI *sharedAPI = nil;
    if (sharedAPI == nil) sharedAPI = [[PPProfileAPI alloc] init];
    return sharedAPI;
}
- (PPUserProfile *)fetchProfileWithError:(NSError **)error {
    PPUserProfile *profile = [[PPUserProfile alloc] init];
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/nav"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url parameters:nil kind:PPNetworkRequestKindWeb timeout:20.0 statusCode:&status error:&requestError];
    profile.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        profile.apiCode = -1;
        profile.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return profile;
    }
    NSDictionary *root = json;
    profile.apiCode = PPProfileInteger([root objectForKey:@"code"]);
    profile.message = PPProfileString([root objectForKey:@"message"]) ?: @"";
    NSDictionary *data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        profile.isLogin = [[data objectForKey:@"isLogin"] boolValue];
        profile.mid = PPProfileLongLong([data objectForKey:@"mid"]);
        profile.name = PPProfileString([data objectForKey:@"uname"]) ?: @"";
        profile.face = PPProfileString([data objectForKey:@"face"]) ?: @"";
        profile.coins = PPProfileLongLong([data objectForKey:@"money"]);
        NSDictionary *levelInfo = [data objectForKey:@"level_info"];
        if ([levelInfo isKindOfClass:[NSDictionary class]]) profile.level = PPProfileInteger([levelInfo objectForKey:@"current_level"]);
        NSDictionary *vip = [data objectForKey:@"vip_label"];
        if ([vip isKindOfClass:[NSDictionary class]]) profile.vipLabel = PPProfileString([vip objectForKey:@"text"]) ?: @"";
    }
    return profile;
}
@end
