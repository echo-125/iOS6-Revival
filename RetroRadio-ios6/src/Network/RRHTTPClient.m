#import "RRHTTPClient.h"
#import "RRLogger.h"

#ifdef RR_ENABLE_LNK
#import "LegacyNetworkKit.h"
#endif

// Conventional mobile Safari-style UA + app token (favicon/CDN friendly).
static NSString *const kRRHTTPUserAgent = @"Mozilla/5.0 (iPhone; CPU iPhone OS 6_1_3 like Mac OS X) AppleWebKit/536.26 (KHTML, like Gecko) Version/6.0 Mobile/10B329 Safari/8536.25 RetroRadio/1.0";

@interface RRHTTPClient () {
#ifdef RR_ENABLE_LNK
    LNKClient *_controlClient;
    LNKClient *_mediaClient;
#endif
}
@end

@implementation RRHTTPClient

+ (instancetype)sharedClient {
    static RRHTTPClient *sClient = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sClient = [[RRHTTPClient alloc] init];
    });
    return sClient;
}

- (instancetype)init {
    self = [super init];
    if (self) {
#ifdef RR_ENABLE_LNK
        NSString *caPath = [[NSBundle mainBundle] pathForResource:@"ca-bundle" ofType:@"crt"];
        _controlClient = [LNKClient clientWithCABundlePath:caPath];
        _controlClient.defaultConnectTimeout = 8.0;
        _controlClient.defaultTimeout = 15.0;
        [_controlClient start];

        _mediaClient = [LNKClient clientWithCABundlePath:caPath];
        _mediaClient.defaultConnectTimeout = 10.0;
        _mediaClient.defaultTimeout = 25.0;
        [_mediaClient start];
        [[RRLogger sharedLogger] logFormat:@"RRHTTPClient initialized isolated LNK control+media channels (ca=%@)", caPath ?: @"MISSING"];
#endif
    }
    return self;
}

- (BOOL)isTLSEnabled {
#ifdef RR_ENABLE_LNK
    return (_controlClient != nil && _mediaClient != nil);
#else
    return NO;
#endif
}

- (id)controlLNKClient {
#ifdef RR_ENABLE_LNK
    return _controlClient;
#else
    return nil;
#endif
}

- (id)mediaLNKClient {
#ifdef RR_ENABLE_LNK
    return _mediaClient;
#else
    return nil;
#endif
}

- (void)GETData:(NSString *)url timeout:(NSTimeInterval)timeout completion:(void (^)(NSData *data, NSInteger statusCode, NSError *error))completion {
    if (!url || [url length] == 0) {
        if (completion) completion(nil, 0, [NSError errorWithDomain:@"RRHTTP" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Empty URL"}]);
        return;
    }
#ifdef RR_ENABLE_LNK
    LNKRequest *req = [LNKRequest requestWithURL:url];
    req.timeout = (timeout > 0) ? timeout : 10.0;
    req.connectTimeout = (timeout > 0) ? MIN(6.0, timeout) : 8.0;
    [req setHeader:kRRHTTPUserAgent forName:@"User-Agent"];
    [req setHeader:@"gzip" forName:@"Accept-Encoding"]; // LNK has no Brotli
    [_controlClient sendRequest:req completion:^(LNKResponse *response, NSData *data, NSError *error) {
        if (completion) {
            completion(data, response ? response.statusCode : 0, error);
        }
    }];
#else
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:(timeout > 0) ? timeout : 10.0];
    [req setValue:kRRHTTPUserAgent forHTTPHeaderField:@"User-Agent"];
    [NSURLConnection sendAsynchronousRequest:req queue:[NSOperationQueue mainQueue] completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
        NSInteger code = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
        if (completion) completion(data, code, error);
    }];
#endif
}

- (void)GETJSON:(NSString *)url timeout:(NSTimeInterval)timeout completion:(void (^)(id json, NSInteger statusCode, NSError *error))completion {
    [self GETData:url timeout:timeout completion:^(NSData *data, NSInteger statusCode, NSError *error) {
        if (error || !data || statusCode < 200 || statusCode >= 300) {
            NSError *outErr = error;
            if (!outErr && (statusCode < 200 || statusCode >= 300)) {
                outErr = [NSError errorWithDomain:@"RRHTTP" code:statusCode userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"HTTP %ld", (long)statusCode]}];
            }
            if (completion) completion(nil, statusCode, outErr);
            return;
        }
        NSError *jsonErr = nil;
        id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
        if (completion) completion(obj, statusCode, jsonErr);
    }];
}

- (void)POSTEmpty:(NSString *)url timeout:(NSTimeInterval)timeout completion:(void (^)(NSData *data, NSInteger statusCode, NSError *error))completion {
    if (!url || [url length] == 0) {
        if (completion) completion(nil, 0, [NSError errorWithDomain:@"RRHTTP" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"Empty URL"}]);
        return;
    }
#ifdef RR_ENABLE_LNK
    LNKRequest *req = [LNKRequest requestWithURL:url method:LNKMethodPOST];
    req.timeout = (timeout > 0) ? timeout : 8.0;
    req.connectTimeout = 6.0;
    [req setHeader:kRRHTTPUserAgent forName:@"User-Agent"];
    [_controlClient sendRequest:req completion:^(LNKResponse *response, NSData *data, NSError *error) {
        if (completion) completion(data, response ? response.statusCode : 0, error);
    }];
#else
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]
                                                       cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                   timeoutInterval:(timeout > 0) ? timeout : 8.0];
    req.HTTPMethod = @"POST";
    [req setValue:kRRHTTPUserAgent forHTTPHeaderField:@"User-Agent"];
    [NSURLConnection sendAsynchronousRequest:req queue:[NSOperationQueue mainQueue] completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
        NSInteger code = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 0;
        if (completion) completion(data, code, error);
    }];
#endif
}

@end
