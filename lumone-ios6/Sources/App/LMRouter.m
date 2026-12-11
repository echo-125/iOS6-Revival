#import "LMRouter.h"
#import "LMDefines.h"

@implementation LMRouter

+ (BOOL)isLumoneURL:(NSURL *)url {
	if (![url isKindOfClass:[NSURL class]])
		return NO;
	return [[[url scheme] lowercaseString] isEqualToString:LM_URL_SCHEME];
}

+ (NSString *)routeForURL:(NSURL *)url {
	if (![self isLumoneURL:url])
		return nil;
	NSString *host = [[url host] lowercaseString];
	if ([host length] == 0)
		return @"";
	return host;
}

@end
