#import <Foundation/Foundation.h>

@interface PPWbiSigner : NSObject

@property (nonatomic, copy, readonly) NSString *cachedMixinKey;

+ (instancetype)sharedSigner;
+ (NSString *)canonicalQueryStringForParameters:(NSDictionary *)parameters;
+ (NSDictionary *)signParameters:(NSDictionary *)parameters
                         mixinKey:(NSString *)mixinKey
                        timestamp:(long long)timestamp;

- (BOOL)fetchMixinKeyWithError:(NSError **)error;
- (NSDictionary *)signedParametersForParameters:(NSDictionary *)parameters error:(NSError **)error;

@end
