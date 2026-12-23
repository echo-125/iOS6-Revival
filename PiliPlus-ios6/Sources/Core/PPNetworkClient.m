#import "PPNetworkClient.h"
#import "LegacyNetworkKit.h"
#import "PPAPIConstants.h"
#import "PPCookieStore.h"
#import "PPQueryCodec.h"

static NSString *PPURLWithParameters(NSString *url, NSDictionary *parameters) {
    if ([parameters count] == 0) {
        return url;
    }
    NSString *query = PPQueryStringFromParameters(parameters, NO);
    if ([query length] == 0) {
        return url;
    }
    NSString *separator = ([url rangeOfString:@"?"].location == NSNotFound) ? @"?" : @"&";
    return [url stringByAppendingFormat:@"%@%@", separator, query];
}

static NSError *PPSanitizedTransportError(NSError *error) {
    if (error == nil) {
        return nil;
    }
    NSDictionary *info = @{NSLocalizedDescriptionKey: @"LegacyNetworkKit request failed"};
    return [NSError errorWithDomain:@"com.piliplus.ios6.network" code:[error code] userInfo:info];
}

static BOOL PPWaitForSemaphore(dispatch_semaphore_t semaphore, NSTimeInterval timeout) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    if (![NSThread isMainThread]) {
        long result = dispatch_semaphore_wait(semaphore,
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
        return result == 0;
    }
    while (dispatch_semaphore_wait(semaphore, DISPATCH_TIME_NOW) != 0) {
        if ([deadline timeIntervalSinceNow] <= 0.0) {
            return NO;
        }
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                 beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return YES;
}

@interface PPNetworkClient () {
    BOOL _prepared;
    BOOL _legacyNetworkKitLinked;
    BOOL _caBundleReady;
    NSString *_caBundlePath;
    LNKClient *_controlClient;
    LNKClient *_mediaClient;
    LNKClient *_liveClient;
    LNKClient *_imageClient;
}
@end

@implementation PPNetworkClient

+ (instancetype)sharedClient {
    static PPNetworkClient *sharedClient = nil;
    @synchronized (self) {
        if (sharedClient == nil) sharedClient = [[PPNetworkClient alloc] init];
    }
    return sharedClient;
}

- (id)init {
    self = [super init];
    if (self) {
        _prepared = NO;
        _legacyNetworkKitLinked = NO;
        _caBundleReady = NO;
        _caBundlePath = [@"" copy];
    }
    return self;
}

- (BOOL)isLegacyNetworkKitLinked { return _legacyNetworkKitLinked; }
- (BOOL)isCABundleReady { return _caBundleReady; }
- (NSString *)caBundlePath { return _caBundlePath; }
- (LNKClient *)controlClient { [self prepare]; return _controlClient; }
- (LNKClient *)mediaClient { [self prepare]; return _mediaClient; }
- (BOOL)liveClientEnabled {
    return ![[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/piliplus_liveclient.off"];
}
- (LNKClient *)liveClient {
    [self prepare];
    if (!self.liveClientEnabled) return _mediaClient;
    @synchronized (self) {
        if (_liveClient == nil) {
            _liveClient = [LNKClient clientWithCABundlePath:_caBundlePath];
            [_liveClient start];
        }
        return _liveClient;
    }
}
- (BOOL)imageClientEnabled {
    return ![[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/piliplus_imageclient.off"];
}
- (LNKClient *)imageClient {
    [self prepare];
    if (!self.imageClientEnabled) return _controlClient;
    @synchronized (self) {
        if (_imageClient == nil) {
            _imageClient = [LNKClient clientWithCABundlePath:_caBundlePath];
            [_imageClient start];
        }
        return _imageClient;
    }
}

- (void)prepare {
    @synchronized (self) {
        if (_prepared) {
            return;
        }
        NSString *path = [[NSBundle mainBundle] pathForResource:@"ca-bundle.crt" ofType:nil];
        if ([path length] > 0) {
            _caBundlePath = [path copy];
            NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
            _caBundleReady = (attributes != nil && [attributes fileSize] > 0);
        } else {
            _caBundlePath = [@"" copy];
            _caBundleReady = NO;
        }

        _controlClient = [LNKClient clientWithCABundlePath:_caBundlePath];
        _mediaClient = [LNKClient clientWithCABundlePath:_caBundlePath];
        // _liveClient and _imageClient start lazily on first use so unused paths
        // do not keep idle curl_multi threads running.
        [LNKClient setLogEnabled:[[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/LNK.timing.on"]]; // timing log gated by marker file (no creds)
        [_controlClient start];
        [_mediaClient start];
        _legacyNetworkKitLinked = (_controlClient != nil && _mediaClient != nil);
        _prepared = YES;
    }
}

- (NSString *)diagnosticSummary {
    [self prepare];
    return [NSString stringWithFormat:@"LegacyNetworkKit=%@ ca-bundle=%@ path=%@",
        _legacyNetworkKitLinked ? @"linked" : @"missing",
        _caBundleReady ? @"ready" : @"missing",
        _caBundlePath];
}

- (NSMutableDictionary *)baseHeadersForURL:(NSString *)url kind:(PPNetworkRequestKind)kind {
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    headers[@"Accept-Encoding"] = PPAPIAcceptEncoding;
    headers[@"Referer"] = PPAPIReferer;
    if (kind == PPNetworkRequestKindApp) {
        headers[@"User-Agent"] = PPAPIUserAgentApp;
        headers[@"app-key"] = @"android_hd";
        headers[@"env"] = @"prod";
    } else {
        headers[@"User-Agent"] = PPAPIUserAgentWeb;
    }
    NSString *cookie = [[PPCookieStore sharedStore] cookieHeaderForURL:url];
    if ([cookie length] > 0) {
        headers[@"Cookie"] = cookie;
    }
    return headers;
}

- (void)applyResponseCookies:(LNKResponse *)response URL:(NSString *)url {
    if ([response.setCookieHeaders count] > 0) {
        [[PPCookieStore sharedStore] applySetCookieHeaders:response.setCookieHeaders forURL:url];
    }
}

- (LNKTask *)GETJSONURL:(NSString *)url
             parameters:(NSDictionary *)parameters
                   kind:(PPNetworkRequestKind)kind
                timeout:(NSTimeInterval)timeout
             completion:(PPNetworkJSONCompletion)completion {
    [self prepare];
    NSString *requestURL = PPURLWithParameters(url, parameters);
    LNKRequest *request = [LNKRequest requestWithURL:requestURL];
    request.timeout = timeout > 0.0 ? timeout : 20.0;
    request.connectTimeout = 15.0;
    NSDictionary *defaults = [self baseHeadersForURL:requestURL kind:kind];
    for (NSString *name in defaults) {
        [request setHeader:defaults[name] forName:name];
    }
    return [_controlClient sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *error) {
        [self applyResponseCookies:response URL:requestURL];
        id json = nil;
        NSError *resultError = PPSanitizedTransportError(error);
        if (resultError == nil && [data length] > 0) {
            NSError *jsonError = nil;
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
            if (json == nil && jsonError != nil) {
                resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network.json"
                                                  code:1
                                              userInfo:@{NSLocalizedDescriptionKey: @"invalid JSON response"}];
            }
        }
        if (completion) {
            completion(json, response ? response.statusCode : -1, response.headers, resultError);
        }
    }];
}

- (id)GETJSONSynchronousURL:(NSString *)url
                   parameters:(NSDictionary *)parameters
                         kind:(PPNetworkRequestKind)kind
                      timeout:(NSTimeInterval)timeout
                   statusCode:(NSInteger *)statusCode
                        error:(NSError **)error {
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block id resultJSON = nil;
    __block NSInteger resultStatus = -1;
    __block NSError *resultError = nil;
    [self GETJSONURL:url parameters:parameters kind:kind timeout:timeout completion:^(id json, NSInteger status, NSDictionary *headers, NSError *requestError) {
        (void)headers;
        resultJSON = json;
        resultStatus = status;
        resultError = requestError;
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL finished = PPWaitForSemaphore(semaphore, (timeout > 0.0 ? timeout : 20.0) + 5.0);
    if (!finished && resultError == nil) {
        resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network"
                                         code:-1001
                                     userInfo:@{NSLocalizedDescriptionKey: @"request timed out"}];
    }
    if (statusCode != NULL) {
        *statusCode = resultStatus;
    }
    if (error != NULL) {
        *error = resultError;
    }
    return resultJSON;
}

- (LNKTask *)POSTJSONURL:(NSString *)url
                bodyObject:(NSDictionary *)bodyObject
                      kind:(PPNetworkRequestKind)kind
                   timeout:(NSTimeInterval)timeout
                completion:(PPNetworkJSONCompletion)completion {
    [self prepare];
    NSData *body = nil;
    NSError *serializationError = nil;
    if (bodyObject != nil) {
        body = [NSJSONSerialization dataWithJSONObject:bodyObject options:0 error:&serializationError];
    }
    if (body == nil) {
        NSError *finalError = [NSError errorWithDomain:@"com.piliplus.ios6.network.json"
                                                  code:2
                                              userInfo:@{NSLocalizedDescriptionKey: @"cannot encode JSON body"}];
        if (completion) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, -1, nil, finalError);
            });
        }
        (void)serializationError;
        return nil;
    }
    LNKRequest *request = [LNKRequest requestWithURL:url method:LNKMethodPOST];
    request.body = body;
    request.timeout = timeout > 0.0 ? timeout : 20.0;
    request.connectTimeout = 15.0;
    NSMutableDictionary *headers = [self baseHeadersForURL:url kind:kind];
    headers[@"Content-Type"] = @"application/json";
    for (NSString *name in headers) {
        [request setHeader:headers[name] forName:name];
    }
    return [_controlClient sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *error) {
        [self applyResponseCookies:response URL:url];
        id json = nil;
        NSError *resultError = PPSanitizedTransportError(error);
        if (resultError == nil && [data length] > 0) {
            NSError *jsonError = nil;
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
            if (json == nil && jsonError != nil) {
                resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network.json"
                                                  code:1
                                              userInfo:@{NSLocalizedDescriptionKey: @"invalid JSON response"}];
            }
        }
        if (completion) {
            completion(json, response ? response.statusCode : -1, response.headers, resultError);
        }
    }];
}

- (id)POSTJSONSynchronousURL:(NSString *)url
                    bodyObject:(NSDictionary *)bodyObject
                          kind:(PPNetworkRequestKind)kind
                       timeout:(NSTimeInterval)timeout
                    statusCode:(NSInteger *)statusCode
                         error:(NSError **)error {
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block id resultJSON = nil;
    __block NSInteger resultStatus = -1;
    __block NSError *resultError = nil;
    [self POSTJSONURL:url bodyObject:bodyObject kind:kind timeout:timeout completion:^(id json, NSInteger status, NSDictionary *headers, NSError *requestError) {
        (void)headers;
        resultJSON = json;
        resultStatus = status;
        resultError = requestError;
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL finished = PPWaitForSemaphore(semaphore, (timeout > 0.0 ? timeout : 20.0) + 5.0);
    if (!finished && resultError == nil) {
        resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network"
                                         code:-1001
                                     userInfo:@{NSLocalizedDescriptionKey: @"request timed out"}];
    }
    if (statusCode != NULL) {
        *statusCode = resultStatus;
    }
    if (error != NULL) {
        *error = resultError;
    }
    return resultJSON;
}

- (LNKTask *)GETJSONURL:(NSString *)url
             parameters:(NSDictionary *)parameters
                   kind:(PPNetworkRequestKind)kind
           extraHeaders:(NSDictionary *)extraHeaders
                timeout:(NSTimeInterval)timeout
             completion:(PPNetworkJSONCompletion)completion {
    [self prepare];
    NSString *requestURL = PPURLWithParameters(url, parameters);
    LNKRequest *request = [LNKRequest requestWithURL:requestURL];
    request.timeout = timeout > 0.0 ? timeout : 20.0;
    request.connectTimeout = 15.0;
    NSMutableDictionary *headers = [self baseHeadersForURL:requestURL kind:kind];
    if ([extraHeaders isKindOfClass:[NSDictionary class]]) {
        [headers addEntriesFromDictionary:extraHeaders];
    }
    for (NSString *name in headers) {
        [request setHeader:headers[name] forName:name];
    }
    return [_controlClient sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *error) {
        [self applyResponseCookies:response URL:requestURL];
        id json = nil;
        NSError *resultError = PPSanitizedTransportError(error);
        if (resultError == nil && [data length] > 0) {
            NSError *jsonError = nil;
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
            if (json == nil && jsonError != nil) {
                resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network.json"
                                                  code:1
                                              userInfo:@{NSLocalizedDescriptionKey: @"invalid JSON response"}];
            }
        }
        if (completion) completion(json, response ? response.statusCode : -1, response.headers, resultError);
    }];
}

- (id)GETJSONSynchronousURL:(NSString *)url
                   parameters:(NSDictionary *)parameters
                         kind:(PPNetworkRequestKind)kind
                 extraHeaders:(NSDictionary *)extraHeaders
                      timeout:(NSTimeInterval)timeout
                   statusCode:(NSInteger *)statusCode
                        error:(NSError **)error {
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block id resultJSON = nil;
    __block NSInteger resultStatus = -1;
    __block NSError *resultError = nil;
    [self GETJSONURL:url parameters:parameters kind:kind extraHeaders:extraHeaders timeout:timeout completion:^(id json, NSInteger status, NSDictionary *headers, NSError *requestError) {
        (void)headers;
        resultJSON = json;
        resultStatus = status;
        resultError = requestError;
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL finished = PPWaitForSemaphore(semaphore, (timeout > 0.0 ? timeout : 20.0) + 5.0);
    if (!finished && resultError == nil) {
        resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"request timed out"}];
    }
    if (statusCode != NULL) *statusCode = resultStatus;
    if (error != NULL) *error = resultError;
    return resultJSON;
}

- (id)POSTQueryJSONSynchronousURL:(NSString *)url
                          parameters:(NSDictionary *)parameters
                                kind:(PPNetworkRequestKind)kind
                        extraHeaders:(NSDictionary *)extraHeaders
                             timeout:(NSTimeInterval)timeout
                          statusCode:(NSInteger *)statusCode
                               error:(NSError **)error {
    [self prepare];
    NSString *requestURL = PPURLWithParameters(url, parameters);
    LNKRequest *request = [LNKRequest requestWithURL:requestURL method:LNKMethodPOST];
    request.timeout = timeout > 0.0 ? timeout : 20.0;
    request.connectTimeout = 15.0;
    NSMutableDictionary *headers = [self baseHeadersForURL:requestURL kind:kind];
    if ([extraHeaders isKindOfClass:[NSDictionary class]]) {
        [headers addEntriesFromDictionary:extraHeaders];
    }
    for (NSString *name in headers) {
        [request setHeader:headers[name] forName:name];
    }
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block id resultJSON = nil;
    __block NSInteger resultStatus = -1;
    __block NSError *resultError = nil;
    [_controlClient sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *transportError) {
        [self applyResponseCookies:response URL:requestURL];
        id json = nil;
        NSError *sanitized = PPSanitizedTransportError(transportError);
        if (sanitized == nil && [data length] > 0) {
            NSError *jsonError = nil;
            json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
            if (json == nil && jsonError != nil) {
                sanitized = [NSError errorWithDomain:@"com.piliplus.ios6.network.json" code:1 userInfo:@{NSLocalizedDescriptionKey: @"invalid JSON response"}];
            }
        }
        resultJSON = json;
        resultStatus = response ? response.statusCode : -1;
        resultError = sanitized;
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL finished = PPWaitForSemaphore(semaphore, (timeout > 0.0 ? timeout : 20.0) + 5.0);
    if (!finished && resultError == nil) {
        resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"request timed out"}];
    }
    if (statusCode != NULL) *statusCode = resultStatus;
    if (error != NULL) *error = resultError;
    return resultJSON;
}

- (LNKTask *)GETDataURL:(NSString *)url
                headers:(NSDictionary *)headers
                timeout:(NSTimeInterval)timeout
       usingImageClient:(BOOL)useImageClient
             completion:(void (^)(NSData *data, NSInteger statusCode, NSDictionary *responseHeaders, NSError *error))completion {
    [self prepare];
    LNKRequest *request = [LNKRequest requestWithURL:url];
    request.timeout = timeout > 0.0 ? timeout : 30.0;
    request.connectTimeout = 10.0;
    for (NSString *name in headers) {
        id value = [headers objectForKey:name];
        if ([value isKindOfClass:[NSString class]]) [request setHeader:value forName:name];
    }
    LNKClient *client = useImageClient ? [self imageClient] : _controlClient;
    return [client sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *transportError) {
        if (!useImageClient) [self applyResponseCookies:response URL:url];
        if (completion) {
            completion([data copy], response ? response.statusCode : -1, [response.headers copy], PPSanitizedTransportError(transportError));
        }
    }];
}

- (NSData *)GETDataSynchronousURL:(NSString *)url
                          headers:(NSDictionary *)headers
                          timeout:(NSTimeInterval)timeout
                       statusCode:(NSInteger *)statusCode
                  responseHeaders:(NSDictionary **)responseHeaders
                            error:(NSError **)error {
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *resultData = nil;
    __block NSInteger resultStatus = -1;
    __block NSDictionary *resultHeaders = nil;
    __block NSError *resultError = nil;
    [self GETDataURL:url headers:headers timeout:timeout usingImageClient:NO completion:^(NSData *data, NSInteger status, NSDictionary *respHeaders, NSError *transportError) {
        resultData = data;
        resultStatus = status;
        resultHeaders = respHeaders;
        resultError = transportError;
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL finished = PPWaitForSemaphore(semaphore, (timeout > 0.0 ? timeout : 30.0) + 5.0);
    if (!finished && resultError == nil) {
        resultError = [NSError errorWithDomain:@"com.piliplus.ios6.network" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"request timed out"}];
    }
    if (statusCode != NULL) *statusCode = resultStatus;
    if (responseHeaders != NULL) *responseHeaders = resultHeaders;
    if (error != NULL) *error = resultError;
    return resultData;
}

- (LNKMediaStream *)mediaStreamRequestWithURL:(NSString *)url
                                      method:(NSString *)method
                                 rangeHeader:(NSString *)rangeHeader
                                     timeout:(NSTimeInterval)timeout
                                 bufferBytes:(NSUInteger)bufferBytes
                                connectTimeout:(NSTimeInterval)connectTimeout
                                  onResponse:(PPNetworkMediaResponseBlock)onResponse
                                      onData:(PPNetworkMediaDataBlock)onData
                                  onComplete:(PPNetworkMediaCompleteBlock)onComplete {
    [self prepare];
    LNKRequest *request = [LNKRequest requestWithURL:url method:method ?: LNKMethodGET];
    // For media streams LNKClient maps request.timeout to CURLOPT_LOW_SPEED_TIME
    // and uses connectTimeout for CURLOPT_CONNECTTIMEOUT. The video proxy passes
    // 5 s / 4 s so one stalled CDN node cannot hold startup forever.
    request.timeout = timeout > 0.0 ? timeout : 5.0;
    request.connectTimeout = connectTimeout > 0.0 ? connectTimeout : 4.0;
    request.mediaBufferBytes = bufferBytes > 0 ? bufferBytes : (256 * 1024);
    [request setHeader:PPAPIReferer forName:@"Referer"];
    [request setHeader:PPAPIUserAgentWeb forName:@"User-Agent"];
    [request setHeader:@"identity" forName:@"Accept-Encoding"];
    if ([rangeHeader length] > 0) {
        [request setHeader:rangeHeader forName:@"Range"];
    }
    return [_mediaClient mediaStreamRequest:request
                                onResponse:onResponse
                                    onData:onData
                                onComplete:onComplete];
}

- (LNKMediaStream *)mediaStreamRequestWithURL:(NSString *)url
                                      method:(NSString *)method
                                 rangeHeader:(NSString *)rangeHeader
                                     timeout:(NSTimeInterval)timeout
                                 bufferBytes:(NSUInteger)bufferBytes
                                  onResponse:(PPNetworkMediaResponseBlock)onResponse
                                      onData:(PPNetworkMediaDataBlock)onData
                                  onComplete:(PPNetworkMediaCompleteBlock)onComplete {
    return [self mediaStreamRequestWithURL:url
                                   method:method
                              rangeHeader:rangeHeader
                                  timeout:timeout
                              bufferBytes:bufferBytes
                           connectTimeout:4.0
                               onResponse:onResponse
                                   onData:onData
                               onComplete:onComplete];
}


- (void)warmConnectionForURL:(NSString *)url {
    [self prepare];
    if (![url isKindOfClass:[NSString class]] || [url length] == 0) return;
    LNKRequest *request = [LNKRequest requestWithURL:url];
    request.timeout = 3.0;
    request.connectTimeout = 2.5;
    [request setHeader:PPAPIReferer forName:@"Referer"];
    [request setHeader:PPAPIUserAgentWeb forName:@"User-Agent"];
    [request setHeader:@"identity" forName:@"Accept-Encoding"];
    [request setHeader:@"bytes=0-1" forName:@"Range"];
    [_mediaClient sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *error) {
        (void)response; (void)data; (void)error;
    }];
}

- (void)fetchDataWithMediaClientURL:(NSString *)url
                              headers:(NSDictionary *)headers
                              timeout:(NSTimeInterval)timeout
                           completion:(void (^)(NSData *, NSDictionary *, NSInteger, NSError *))completion {
    [self prepare];
    if (![url isKindOfClass:[NSString class]] || [url length] == 0) {
        if (completion) completion(nil, nil, -1, [NSError errorWithDomain:@"com.piliplus.ios6.network" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"empty url"}]);
        return;
    }
    LNKRequest *request = [LNKRequest requestWithURL:url];
    request.timeout = timeout > 0.0 ? timeout : 8.0;
    request.connectTimeout = 2.5;
    for (NSString *name in headers) {
        id value = [headers objectForKey:name];
        if ([value isKindOfClass:[NSString class]]) [request setHeader:value forName:name];
    }
    [_mediaClient sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *error) {
        if (completion) completion(data, [response.headers copy], response ? response.statusCode : -1, PPSanitizedTransportError(error));
    }];
}


- (LNKMediaStream *)speedTestURL:(NSString *)url
                        maxBytes:(NSUInteger)maxBytes
                  connectTimeout:(NSTimeInterval)connectTimeout
                         timeout:(NSTimeInterval)timeout
                      completion:(void (^)(NSInteger, double, double, long long, NSError *))completion {
    [self prepare];
    if (![url isKindOfClass:[NSString class]] || [url length] == 0) {
        if (completion) completion(-1, -1, 0, 0, [NSError errorWithDomain:@"com.piliplus.ios6.network" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"empty url"}]);
        return nil;
    }
    NSUInteger cap = maxBytes > 0 ? maxBytes : (1024 * 1024);
    NSTimeInterval start = CFAbsoluteTimeGetCurrent();
    __block double firstByteAt = 0.0;
    __block long long received = 0;
    __block NSInteger status = -1;
    __block BOOL finished = NO;
    __block LNKMediaStream *stream = nil;
    __weak LNKMediaStream *weakStream = nil;
    NSString *range = [NSString stringWithFormat:@"bytes=0-%lu", (unsigned long)(cap - 1)];
    stream = [self mediaStreamRequestWithURL:url
                                      method:@"GET"
                                 rangeHeader:range
                                     timeout:timeout > 0 ? timeout : 7.0
                                 bufferBytes:128 * 1024
                                connectTimeout:connectTimeout > 0 ? connectTimeout : 3.0
                                  onResponse:^(LNKMediaResponse *response) { status = response.statusCode; }
                                      onData:^(NSData *chunk) {
        if (firstByteAt <= 0.0) firstByteAt = CFAbsoluteTimeGetCurrent();
        received += (long long)[chunk length];
        LNKMediaStream *s = weakStream;
        if (received >= (long long)cap && s != nil) [s cancel];
    }
                                  onComplete:^(NSError *error) {
        if (finished) return;
        finished = YES;
        double now = CFAbsoluteTimeGetCurrent();
        double ttfb = firstByteAt > 0.0 ? (firstByteAt - start) * 1000.0 : -1.0;
        double throughput = (firstByteAt > 0.0 && now > firstByteAt) ? (double)received / (now - firstByteAt) : 0.0;
        double mbps = throughput / (1024.0 * 1024.0);
        if (completion) completion(status, ttfb, mbps, received, error);
    }];
    weakStream = stream;
    return stream;
}

@end
