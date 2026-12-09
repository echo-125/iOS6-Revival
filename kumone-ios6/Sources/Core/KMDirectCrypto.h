#import <Foundation/Foundation.h>

// Direct eapi cryptography and upstream constants, ported from DPCrypto and
// gateway/app/crypto.py so the iOS 6 client talks to upstream with no gateway.
@interface KMDirectCrypto : NSObject

// Decoded hostnames & protocol identifiers (matching Upstream.swift / crypto.py).
+ (NSString *)webHost;
+ (NSString *)interfaceHost;
+ (NSString *)cdnSuffix;
+ (NSString *)eapiUserAgent;
+ (NSString *)webUserAgent;

// AES-128-ECB + PKCS7 over "<apiPath>-36cd479b6b5-<json>-36cd479b6b5-<md5>",
// returned as uppercase hex. `apiPath` carries the /api prefix.
+ (NSString *)eapiEncryptWithAPIPath:(NSString *)apiPath payload:(NSDictionary *)payload;

// The `header` dictionary expected inside every eapi JSON payload.
+ (NSDictionary *)eapiHeaderWithDeviceId:(NSString *)deviceId cookies:(NSDictionary *)cookies;

// Form encoding matching Python's quote(value, safe="-._~"): alphanumerics plus -._~.
+ (NSString *)encodeForm:(NSDictionary *)fields;
+ (NSString *)percentEscape:(NSString *)value;

// 52 uppercase hex characters.
+ (NSString *)newDeviceId;

// Lowercase hex MD5 of a UTF-8 string.
+ (NSString *)md5HexOfString:(NSString *)text;

// Parses `;;`-joined cookie strings (QR check response) into name->value.
+ (NSDictionary *)parseCookieString:(NSString *)raw;

@end
