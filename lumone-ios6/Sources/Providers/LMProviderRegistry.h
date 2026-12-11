#import <Foundation/Foundation.h>
#import "LMProviderProtocol.h"

@interface LMProviderRegistry : NSObject

+ (instancetype)shared;

- (void)registerProvider:(id<LMProviderProtocol>)provider;
- (id<LMProviderProtocol>)providerForIdentifier:(NSString *)identifier;
- (id<LMProviderProtocol>)defaultProvider;

@property (nonatomic, copy) NSString *defaultIdentifier;

@end
