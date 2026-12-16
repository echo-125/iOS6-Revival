#import "PPWbiSigner.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"
#import "PPQueryCodec.h"

static const NSInteger PPMixinKeyEncTab[32] = {
    46, 47, 18, 2, 53, 8, 23, 32,
    15, 50, 10, 31, 58, 3, 45, 35,
    27, 43, 5, 49, 33, 9, 42, 19,
    29, 28, 14, 39, 12, 38, 41, 13
};

static NSString * const PPWBIMixinKeyDefaultsKey = @"PPWBIMixinKey";
static NSString * const PPWBICacheDateDefaultsKey = @"PPWBICacheDate";

static NSString *PPWBICurrentDateString(void) {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd"];
    [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
    [formatter setTimeZone:[NSTimeZone localTimeZone]];
    return [formatter stringFromDate:[NSDate date]];
}

static NSError *PPWBIError(NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:@"com.piliplus.ios6.wbi"
                              code:code
                          userInfo:@{NSLocalizedDescriptionKey: reason}];
}

@interface PPWbiSigner () {
    NSString *_mixinKey;
    NSString *_cacheDate;
}
@end

@implementation PPWbiSigner

+ (instancetype)sharedSigner {
    static PPWbiSigner *sharedSigner = nil;
    if (sharedSigner == nil) {
        sharedSigner = [[PPWbiSigner alloc] init];
    }
    return sharedSigner;
}

- (id)init {
    self = [super init];
    if (self) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        _mixinKey = [[defaults stringForKey:PPWBIMixinKeyDefaultsKey] copy];
        _cacheDate = [[defaults stringForKey:PPWBICacheDateDefaultsKey] copy];
    }
    return self;
}

- (NSString *)cachedMixinKey {
    NSString *today = PPWBICurrentDateString();
    if ([_cacheDate isEqualToString:today] && [_mixinKey length] > 0) {
        return _mixinKey;
    }
    return nil;
}

+ (NSString *)canonicalQueryStringForParameters:(NSDictionary *)parameters {
    return PPQueryStringFromParameters(parameters, YES);
}

+ (NSDictionary *)signParameters:(NSDictionary *)parameters
                         mixinKey:(NSString *)mixinKey
                        timestamp:(long long)timestamp {
    if ([mixinKey length] == 0) {
        return nil;
    }
    NSMutableDictionary *signedParameters = [parameters mutableCopy];
    [signedParameters setObject:@(timestamp) forKey:@"wts"];
    NSString *canonical = [self canonicalQueryStringForParameters:signedParameters];
    NSString *wRid = PPMD5Hex([canonical stringByAppendingString:mixinKey]);
    [signedParameters setObject:wRid forKey:@"w_rid"];
    return [signedParameters copy];
}

- (BOOL)fetchMixinKeyWithError:(NSError **)error {
    @synchronized (self) {
        NSString *today = PPWBICurrentDateString();
        if ([_cacheDate isEqualToString:today] && [_mixinKey length] > 0) {
            return YES;
        }

        PPNetworkClient *network = [PPNetworkClient sharedClient];
        [network prepare];
        NSString *navURL = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/nav"];
        NSInteger status = -1;
        NSError *requestError = nil;
        id json = [network GETJSONSynchronousURL:navURL
                                     parameters:nil
                                           kind:PPNetworkRequestKindWeb
                                        timeout:20.0
                                     statusCode:&status
                                          error:&requestError];
        NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [(NSDictionary *)json objectForKey:@"data"] : nil;
        NSDictionary *wbiImages = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"wbi_img"] : nil;
        NSString *imgURL = ([wbiImages isKindOfClass:[NSDictionary class]]) ? [wbiImages objectForKey:@"img_url"] : nil;
        NSString *subURL = ([wbiImages isKindOfClass:[NSDictionary class]]) ? [wbiImages objectForKey:@"sub_url"] : nil;
        if (status < 200 || status >= 300 || ![imgURL isKindOfClass:[NSString class]] ||
            ![subURL isKindOfClass:[NSString class]] || [imgURL length] == 0 || [subURL length] == 0) {
            (void)requestError;
            if (error != NULL) {
                *error = PPWBIError(1, @"cannot fetch WBI image keys");
            }
            return NO;
        }
        NSString *imgKey = [[imgURL lastPathComponent] stringByDeletingPathExtension];
        NSString *subKey = [[subURL lastPathComponent] stringByDeletingPathExtension];
        NSString *original = [imgKey stringByAppendingString:subKey];
        if ([original length] < 64) {
            if (error != NULL) {
                *error = PPWBIError(2, @"WBI key material is too short");
            }
            return NO;
        }
        NSMutableString *mixin = [NSMutableString stringWithCapacity:32];
        for (NSUInteger index = 0; index < 32; index++) {
            NSInteger sourceIndex = PPMixinKeyEncTab[index];
            if (sourceIndex < 0 || sourceIndex >= (NSInteger)[original length]) {
                if (error != NULL) {
                    *error = PPWBIError(3, @"WBI key permutation out of range");
                }
                return NO;
            }
            [mixin appendFormat:@"%C", [original characterAtIndex:(NSUInteger)sourceIndex]];
        }
        _mixinKey = [mixin copy];
        _cacheDate = [today copy];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults setObject:_mixinKey forKey:PPWBIMixinKeyDefaultsKey];
        [defaults setObject:_cacheDate forKey:PPWBICacheDateDefaultsKey];
        return YES;
    }
}

- (NSDictionary *)signedParametersForParameters:(NSDictionary *)parameters error:(NSError **)error {
    if (![self fetchMixinKeyWithError:error]) {
        return nil;
    }
    long long timestamp = (long long)[[NSDate date] timeIntervalSince1970];
    NSDictionary *signedParameters = [[self class] signParameters:parameters
                                                         mixinKey:_mixinKey
                                                        timestamp:timestamp];
    if (signedParameters == nil && error != NULL) {
        *error = PPWBIError(4, @"WBI signing failed");
    }
    return signedParameters;
}

@end
