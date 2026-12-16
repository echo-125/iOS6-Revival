#import <Foundation/Foundation.h>

// Strict RFC 3986 percent-encoding for already-stringified values.
NSString *PPPercentEncodeRFC3986(NSString *value);
// Deterministic query construction used by both WBI and AppSign.
NSString *PPQueryStringFromParameters(NSDictionary *parameters, BOOL filterWBICharacters);
NSString *PPMD5Hex(NSString *string);
NSString *PPBase64EncodeData(NSData *data);
NSData *PPRandomBytes(NSUInteger length);
NSString *PPRandomBase64String(NSUInteger minBytes, NSUInteger maxBytes);
NSString *PPRandomHexToken(NSUInteger byteLength);
