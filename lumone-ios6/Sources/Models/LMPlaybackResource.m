#import "LMPlaybackResource.h"

@implementation LMPlaybackResource

- (BOOL)isExpiredAt:(NSTimeInterval)now {
	if (self.expiresAt <= 0)
		return NO;
	return now >= self.expiresAt;
}

- (BOOL)isUsableAt:(NSTimeInterval)now {
	return [self.urlString length] > 0 && ![self isExpiredAt:now];
}

@end
