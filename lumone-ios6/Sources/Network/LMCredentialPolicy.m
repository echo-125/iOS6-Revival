#import "LMCredentialPolicy.h"

@implementation LMCredentialPolicy

+ (NSString *)originOfURL:(NSString *)url {
	if (![url isKindOfClass:[NSString class]])
		return nil;
	NSRange schemeEnd = [url rangeOfString:@"://"];
	if (schemeEnd.location == NSNotFound)
		return nil;
	NSString *scheme = [[url substringToIndex:schemeEnd.location] lowercaseString];
	NSString *rest = [url substringFromIndex:schemeEnd.location + 3];
	NSRange slash = [rest rangeOfString:@"/"];
	NSString *authority = (slash.location == NSNotFound) ? rest : [rest substringToIndex:slash.location];
	return [NSString stringWithFormat:@"%@://%@", scheme, [authority lowercaseString]];
}

+ (BOOL)isHTTPSURL:(NSString *)url {
	return [[url lowercaseString] hasPrefix:@"https://"];
}

+ (BOOL)requestCarriesCredentials:(NSDictionary *)headers {
	for (id rawName in headers) {
		// Header dictionaries reach here from provider JSON; a non-string key
		// would make -lowercaseString an unrecognized selector.
		if (![rawName isKindOfClass:[NSString class]])
			continue;
		NSString *lower = [(NSString *)rawName lowercaseString];
		if ([lower isEqualToString:@"cookie"] || [lower isEqualToString:@"authorization"])
			return YES;
	}
	return NO;
}

+ (BOOL)shouldAttachCredentialsForURL:(NSString *)url origin:(NSString *)origin {
	if (![self isHTTPSURL:url])
		return NO;
	if ([origin length] == 0)
		return YES; // caller asserts a single trusted origin
	return [[self originOfURL:url] isEqualToString:[origin lowercaseString]];
}

+ (BOOL)isAllowedPlaintextURL:(NSString *)url {
	NSString *origin = [self originOfURL:url];
	if (origin == nil)
		return NO;
	static NSArray *allow = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		allow = @[@"http://mobilecdn.kugou.com", @"http://trackercdn.kugou.com"];
	});
	// Exact host match (with an optional explicit port). The old hasPrefix: test
	// accepted any host whose *name* starts with an allow-listed one, so
	// "http://mobilecdn.kugou.com.attacker.tld/" looked allow-listed.
	for (NSString *allowed in allow) {
		if ([origin isEqualToString:allowed])
			return YES;
		if ([origin hasPrefix:[allowed stringByAppendingString:@":"]])
			return YES;
	}
	return NO;
}

@end
