#import <Foundation/Foundation.h>

extern NSString *const kKMSessionDidExpireNotification;

// Persists eapi cookies, device_id, and user profile in the App sandbox
// (Library/Application Support/kumone_session.json, chmod 0600).
// Keychain is intentionally avoided because ldid -S pseudo-signing causes
// errSecMissingEntitlement (-25243) on iOS 6.
@interface KMSessionStore : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly, copy) NSString *sessionFilePath;
@property (nonatomic, readonly, copy) NSString *deviceId;
@property (nonatomic, readonly, copy) NSString *uid;
@property (nonatomic, readonly, copy) NSString *nickname;
@property (nonatomic, readonly, copy) NSString *avatarUrl;
@property (nonatomic, readonly) BOOL loggedIn;
@property (nonatomic, readonly) BOOL sessionExpired;

- (NSDictionary *)cookiesSnapshot;
- (NSString *)cookieHeaderWithExtra:(NSDictionary *)extra;

- (void)absorbSetCookieHeadersFromResponse:(NSHTTPURLResponse *)response forURL:(NSURL *)url;
- (void)ingestCookies:(NSDictionary *)cookies;
- (void)setProfileDictionary:(NSDictionary *)profile;
- (void)markSessionExpired;
- (void)clearSessionExpired;
- (void)clearAuthentication;

// Reloads from disk (useful if an external test harness updates session.json).
- (void)reloadFromDisk;

@end
