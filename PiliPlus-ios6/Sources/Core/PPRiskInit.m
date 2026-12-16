#import "PPRiskInit.h"
#import "PPAPIConstants.h"
#import "PPCookieStore.h"
#import "PPNetworkClient.h"
#import "PPQueryCodec.h"

static NSError *PPRiskError(NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:@"com.piliplus.ios6.risk"
                              code:code
                          userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static NSInteger PPJSONCode(id json) {
    if (![json isKindOfClass:[NSDictionary class]]) {
        return -1;
    }
    id code = [(NSDictionary *)json objectForKey:@"code"];
    if ([code isKindOfClass:[NSNumber class]]) {
        return [code integerValue];
    }
    if ([code isKindOfClass:[NSString class]]) {
        return [code integerValue];
    }
    return -1;
}

static NSString *PPGeneratedBuvid(void) {
    NSString *uuid = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""];
    unsigned int suffix = (unsigned int)(arc4random() % 100000);
    return [NSString stringWithFormat:@"%@%05uinfoc", [uuid uppercaseString], suffix];
}

@interface PPRiskInit () {
    BOOL _attempted;
    BOOL _activated;
    NSString *_buvidSource;
}
@end

@implementation PPRiskInit

+ (instancetype)sharedInitializer {
    static PPRiskInit *sharedInitializer = nil;
    if (sharedInitializer == nil) {
        sharedInitializer = [[PPRiskInit alloc] init];
    }
    return sharedInitializer;
}

- (id)init {
    self = [super init];
    if (self) {
        _attempted = NO;
        _activated = NO;
        _buvidSource = [@"unknown" copy];
    }
    return self;
}

- (BOOL)isActivated { return _activated; }
- (NSString *)buvidSource { return _buvidSource; }

- (BOOL)initializeIfNeededWithError:(NSError **)error {
    @synchronized (self) {
        if (_attempted) {
            if (_activated) {
                return YES;
            }
            if (error != NULL) {
                *error = PPRiskError(2, @"risk initialization already failed this session");
            }
            return NO;
        }
        _attempted = YES;

        PPCookieStore *store = [PPCookieStore sharedStore];
        PPNetworkClient *network = [PPNetworkClient sharedClient];
        [network prepare];

        NSString *buvid3 = [store valueForKey:PPCookieKeyBuvid3];
        if ([buvid3 length] == 0) {
            NSInteger status = -1;
            NSError *spiError = nil;
            NSString *spiURL = [PPAPIBaseURL stringByAppendingString:@"/x/frontend/finger/spi"];
            id json = [network GETJSONSynchronousURL:spiURL parameters:nil kind:PPNetworkRequestKindWeb timeout:15.0 statusCode:&status error:&spiError];
            NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [(NSDictionary *)json objectForKey:@"data"] : nil;
            NSString *b3 = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"b_3"] : nil;
            NSString *b4 = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"b_4"] : nil;
            if (status >= 200 && status < 300 && [b3 isKindOfClass:[NSString class]] && [b3 length] > 0) {
                [store setValue:b3 forKey:PPCookieKeyBuvid3];
                if ([b4 isKindOfClass:[NSString class]] && [b4 length] > 0) {
                    [store setValue:b4 forKey:PPCookieKeyBuvid4];
                }
                _buvidSource = [@"spi" copy];
            } else {
                (void)spiError;
                NSString *fallback = PPGeneratedBuvid();
                [store setValue:fallback forKey:PPCookieKeyBuvid3];
                [store setValue:PPGeneratedBuvid() forKey:PPCookieKeyBuvid4];
                _buvidSource = [@"fallback" copy];
            }
        } else {
            _buvidSource = [@"existing" copy];
        }

        NSString *bNut = [NSString stringWithFormat:@"%lld", (long long)[[NSDate date] timeIntervalSince1970]];
        [store setValue:bNut forKey:PPCookieKeyBNut];

        NSMutableData *png = [NSMutableData data];
        [png appendData:PPRandomBytes(32)];
        const unsigned char iend[] = {0x00, 0x00, 0x00, 0x00, 'I', 'E', 'N', 'D'};
        [png appendBytes:iend length:sizeof(iend)];
        [png appendData:PPRandomBytes(4)];
        NSString *pngBase64 = PPBase64EncodeData(png);
        NSString *tail = pngBase64;
        if ([tail length] > 50) {
            tail = [tail substringFromIndex:[tail length] - 50];
        }
        NSDictionary *fingerprint = @{
            @"3064": @1,
            @"39c8": @"333.1387.fp.risk",
            @"3c43": @{@"adca": @"Linux", @"bfe9": tail}
        };
        NSData *fingerprintData = [NSJSONSerialization dataWithJSONObject:fingerprint options:0 error:NULL];
        NSString *payload = [[NSString alloc] initWithData:fingerprintData encoding:NSUTF8StringEncoding];
        if ([payload length] == 0) {
            if (error != NULL) {
                *error = PPRiskError(3, @"cannot encode risk payload");
            }
            return NO;
        }

        NSString *activateURL = [PPAPIBaseURL stringByAppendingString:@"/x/internal/gaia-gateway/ExClimbWuzhi"];
        NSInteger activateStatus = -1;
        NSError *activateError = nil;
        id activateJSON = [network POSTJSONSynchronousURL:activateURL
                                               bodyObject:@{@"payload": payload}
                                                     kind:PPNetworkRequestKindWeb
                                                  timeout:15.0
                                               statusCode:&activateStatus
                                                    error:&activateError];
        NSInteger activateCode = PPJSONCode(activateJSON);
        BOOL httpOK = (activateStatus >= 200 && activateStatus < 300);
        BOOL apiOK = (activateCode == 0 || activateCode == -1);
        if (!httpOK || !apiOK) {
            (void)activateError;
            if (error != NULL) {
                *error = PPRiskError(4, @"ExClimbWuzhi activation failed");
            }
            return NO;
        }

        _activated = YES;
        return YES;
    }
}

@end
