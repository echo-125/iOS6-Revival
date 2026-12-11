#import "LMProviderRegistry.h"

@interface LMProviderRegistry ()
@property (nonatomic, strong) NSMutableDictionary *providers;
@end

@implementation LMProviderRegistry

+ (instancetype)shared {
	static LMProviderRegistry *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMProviderRegistry alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_providers = [NSMutableDictionary dictionary];
		_defaultIdentifier = @"netease";
	}
	return self;
}

- (void)registerProvider:(id<LMProviderProtocol>)provider {
	if (provider == nil) {
		return;
	}
	NSString *identifier = [provider providerIdentifier];
	if ([identifier length] == 0) {
		return;
	}
	[self.providers setObject:provider forKey:identifier];
}

- (id<LMProviderProtocol>)providerForIdentifier:(NSString *)identifier {
	if ([identifier length] == 0) {
		return nil;
	}
	return [self.providers objectForKey:identifier];
}

- (id<LMProviderProtocol>)defaultProvider {
	id<LMProviderProtocol> provider = [self.providers objectForKey:self.defaultIdentifier];
	if (provider == nil) {
		// Fall back to any registered provider so a mis-set default never breaks.
		NSArray *all = [self.providers allValues];
		provider = ([all count] > 0) ? [all objectAtIndex:0] : nil;
	}
	return provider;
}

@end
