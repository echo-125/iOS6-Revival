#import <Foundation/Foundation.h>

// One place that decides whether a request may carry credentials. Lumone never
// downgrades a credentialed request to plaintext, and never carries cookies or
// authorization across origins.
@interface LMCredentialPolicy : NSObject

+ (NSString *)originOfURL:(NSString *)url;
+ (BOOL)isHTTPSURL:(NSString *)url;
+ (BOOL)requestCarriesCredentials:(NSDictionary *)headers;

// Credentials only on HTTPS requests whose origin matches `origin`.
+ (BOOL)shouldAttachCredentialsForURL:(NSString *)url origin:(NSString *)origin;

// Explicit allow-list for the few media sources that only speak plaintext.
// Never used for anything that carries a session cookie.
+ (BOOL)isAllowedPlaintextURL:(NSString *)url;

@end
