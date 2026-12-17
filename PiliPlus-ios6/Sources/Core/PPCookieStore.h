#import <Foundation/Foundation.h>

extern NSString * const PPCookieKeyBuvid3;
extern NSString * const PPCookieKeyBuvid4;
extern NSString * const PPCookieKeyBNut;
extern NSString * const PPCookieKeySESSDATA;
extern NSString * const PPCookieKeyBiliJct;
extern NSString * const PPCookieKeyAccessKey;
extern NSString * const PPCookieKeyRefreshToken;
extern NSString * const PPAccountChangedNotification;

// Multi-account cookie store. Cookie values are private and are never logged.
@interface PPCookieStore : NSObject

+ (instancetype)sharedStore;
- (instancetype)initWithStorePath:(NSString *)path;

@property (nonatomic, copy, readonly) NSString *plistPath;
@property (nonatomic, copy, readonly) NSString *pocAuthPath;
@property (nonatomic, copy, readonly) NSString *accessKey;
@property (nonatomic, copy, readonly) NSString *refreshToken;
@property (nonatomic, assign, readonly) BOOL isLoggedIn;
@property (nonatomic, copy, readonly) NSString *activeUID;
@property (nonatomic, copy, readonly) NSString *activeName;
@property (nonatomic, copy, readonly) NSString *activeFace;
@property (nonatomic, assign, readonly) NSUInteger accountCount;

- (void)reload;
- (NSString *)valueForKey:(NSString *)key;
- (void)setValue:(NSString *)value forKey:(NSString *)key;
- (void)removeValueForKey:(NSString *)key;
- (void)save;
- (NSDictionary *)snapshot;
- (NSString *)activeAccountKey;

// Returns nil for image CDNs (hdslb.com / biliimg.com) and non-Bilibili hosts.
- (NSString *)cookieHeaderForURL:(NSString *)urlString;
- (void)applySetCookieHeaders:(NSArray *)setCookieHeaders forURL:(NSString *)urlString;
- (BOOL)loadPocAuthIfAvailable;
- (BOOL)reloadPocAuthInjection;
- (void)removeAllValues;

// Pure parser, exposed for deterministic unit tests.
+ (NSDictionary *)parseCookieHeaderString:(NSString *)cookieHeader;

// Public summaries intentionally contain only uid/name/face (never cookies or tokens).
- (NSArray *)accountSummaries;
- (BOOL)switchToAccountWithUID:(NSString *)uid;
- (void)switchToAnonymous;
- (BOOL)removeAccountWithUID:(NSString *)uid;
- (BOOL)addAccountWithUID:(NSString *)uid
                     name:(NSString *)name
                     face:(NSString *)face
              cookieHeader:(NSString *)cookieHeader
               accessKey:(NSString *)accessKey
            refreshToken:(NSString *)refreshToken;
- (BOOL)addAccountWithUID:(NSString *)uid
                     name:(NSString *)name
                     face:(NSString *)face
                   values:(NSDictionary *)values
                accessKey:(NSString *)accessKey
             refreshToken:(NSString *)refreshToken;
- (void)updateActiveIdentityName:(NSString *)name face:(NSString *)face;

@end
