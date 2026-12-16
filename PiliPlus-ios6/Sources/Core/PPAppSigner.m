#import "PPAppSigner.h"
#import "PPQueryCodec.h"

static NSString * const PPAppKey = @"dfca71928277209b";
static NSString * const PPAppSecret = @"b5475a8825547a4fc26c7d518eaaa02e";

@implementation PPAppSigner

+ (NSString *)appKey { return PPAppKey; }
+ (NSString *)appSecret { return PPAppSecret; }

+ (instancetype)sharedSigner {
    static PPAppSigner *sharedSigner = nil;
    if (sharedSigner == nil) {
        sharedSigner = [[PPAppSigner alloc] init];
    }
    return sharedSigner;
}

+ (NSDictionary *)signedParametersForParameters:(NSDictionary *)parameters timestamp:(long long)timestamp {
    NSMutableDictionary *signedParameters = [parameters mutableCopy];
    [signedParameters setObject:PPAppKey forKey:@"appkey"];
    [signedParameters setObject:[NSString stringWithFormat:@"%lld", timestamp] forKey:@"ts"];
    NSString *canonical = PPQueryStringFromParameters(signedParameters, NO);
    NSString *sign = PPMD5Hex([canonical stringByAppendingString:PPAppSecret]);
    [signedParameters setObject:sign forKey:@"sign"];
    return [signedParameters copy];
}

- (NSDictionary *)signedParametersForParameters:(NSDictionary *)parameters {
    long long timestamp = (long long)[[NSDate date] timeIntervalSince1970];
    return [[self class] signedParametersForParameters:parameters timestamp:timestamp];
}

@end
