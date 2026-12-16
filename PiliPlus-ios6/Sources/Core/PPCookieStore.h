#import <Foundation/Foundation.h>

extern NSString * const PPCookieKeyBuvid3;
extern NSString * const PPCookieKeyBuvid4;
extern NSString * const PPCookieKeyBNut;
extern NSString * const PPCookieKeySESSDATA;
extern NSString * const PPCookieKeyBiliJct;
extern NSString * const PPCookieKeyAccessKey;
extern NSString * const PPCookieKeyRefreshToken;

@interface PPCookieStore : NSObject

+ (instancetype)sharedStore;

@property (nonatomic, copy, readonly) NSString *plistPath;
@property (nonatomic, copy, readonly) NSString *pocAuthPath;
@property (nonatomic, copy, readonly) NSString *accessKey;
@property (nonatomic, copy, readonly) NSString *refreshToken;

- (void)reload;
- (NSString *)valueForKey:(NSString *)key;
- (void)setValue:(NSString *)value forKey:(NSString *)key;
- (void)removeValueForKey:(NSString *)key;
- (void)save;
- (NSDictionary *)snapshot;

// Returns nil for image CDNs (hdslb.com / biliimg.com) and non-Bilibili hosts.
- (NSString *)cookieHeaderForURL:(NSString *)urlString;
- (void)applySetCookieHeaders:(NSArray *)setCookieHeaders forURL:(NSString *)urlString;
- (BOOL)loadPocAuthIfAvailable;
- (BOOL)reloadPocAuthInjection;
- (void)removeAllValues;

@end
