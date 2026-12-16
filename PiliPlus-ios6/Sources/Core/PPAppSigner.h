#import <Foundation/Foundation.h>

@interface PPAppSigner : NSObject

+ (NSString *)appKey;
+ (NSString *)appSecret;
+ (NSDictionary *)signedParametersForParameters:(NSDictionary *)parameters timestamp:(long long)timestamp;

+ (instancetype)sharedSigner;
- (NSDictionary *)signedParametersForParameters:(NSDictionary *)parameters;

@end
