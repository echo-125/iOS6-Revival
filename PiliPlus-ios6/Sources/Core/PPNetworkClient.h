#import <Foundation/Foundation.h>

@class LNKTask;
@class LNKResponse;
@class LNKClient;
@class LNKMediaStream;
@class LNKMediaResponse;

typedef NS_ENUM(NSInteger, PPNetworkRequestKind) {
    PPNetworkRequestKindWeb = 0,
    PPNetworkRequestKindApp = 1
};

typedef void (^PPNetworkJSONCompletion)(id json, NSInteger statusCode, NSDictionary *headers, NSError *error);
typedef void (^PPNetworkRawCompletion)(LNKResponse *response, NSData *data, NSError *error);
typedef void (^PPNetworkMediaResponseBlock)(LNKMediaResponse *response);
typedef void (^PPNetworkMediaDataBlock)(NSData *chunk);
typedef void (^PPNetworkMediaCompleteBlock)(NSError *error);

@interface PPNetworkClient : NSObject

@property (nonatomic, assign, readonly, getter=isLegacyNetworkKitLinked) BOOL legacyNetworkKitLinked;
@property (nonatomic, assign, readonly, getter=isCABundleReady) BOOL caBundleReady;
@property (nonatomic, copy, readonly) NSString *caBundlePath;
@property (nonatomic, strong, readonly) LNKClient *controlClient;
@property (nonatomic, strong, readonly) LNKClient *mediaClient;
// v1.4.1 (review P1-01): dedicated client for the live HLS path so its playlist
// and segment transfers do not queue behind VOD proxy/prefetch work.
@property (nonatomic, strong, readonly) LNKClient *liveClient;
// A/B switch: <c>/var/mobile/piliplus_liveclient.off</c> forces the shared media
// client (measurement + rollback), anything else keeps the isolated client.
@property (nonatomic, assign, readonly) BOOL liveClientEnabled;
// Dedicated lazy-started client for cover/avatar image downloads so control-plane
// API JSON (viewInfo/playurl/playInfo) never queues behind 10 concurrent images.
// A/B switch: <c>/var/mobile/piliplus_imageclient.off</c> falls back to controlClient.
@property (nonatomic, strong, readonly) LNKClient *imageClient;
@property (nonatomic, assign, readonly) BOOL imageClientEnabled;

+ (instancetype)sharedClient;
- (void)prepare;
- (NSString *)diagnosticSummary;

- (LNKTask *)GETJSONURL:(NSString *)url
             parameters:(NSDictionary *)parameters
                   kind:(PPNetworkRequestKind)kind
                timeout:(NSTimeInterval)timeout
             completion:(PPNetworkJSONCompletion)completion;

- (id)GETJSONSynchronousURL:(NSString *)url
                   parameters:(NSDictionary *)parameters
                         kind:(PPNetworkRequestKind)kind
                      timeout:(NSTimeInterval)timeout
                   statusCode:(NSInteger *)statusCode
                        error:(NSError **)error;

- (LNKTask *)POSTJSONURL:(NSString *)url
                bodyObject:(NSDictionary *)bodyObject
                      kind:(PPNetworkRequestKind)kind
                   timeout:(NSTimeInterval)timeout
                completion:(PPNetworkJSONCompletion)completion;

- (id)POSTJSONSynchronousURL:(NSString *)url
                    bodyObject:(NSDictionary *)bodyObject
                          kind:(PPNetworkRequestKind)kind
                       timeout:(NSTimeInterval)timeout
                    statusCode:(NSInteger *)statusCode
                         error:(NSError **)error;

- (LNKTask *)GETJSONURL:(NSString *)url
             parameters:(NSDictionary *)parameters
                   kind:(PPNetworkRequestKind)kind
           extraHeaders:(NSDictionary *)extraHeaders
                timeout:(NSTimeInterval)timeout
             completion:(PPNetworkJSONCompletion)completion;

- (id)GETJSONSynchronousURL:(NSString *)url
                   parameters:(NSDictionary *)parameters
                         kind:(PPNetworkRequestKind)kind
                 extraHeaders:(NSDictionary *)extraHeaders
                      timeout:(NSTimeInterval)timeout
                   statusCode:(NSInteger *)statusCode
                        error:(NSError **)error;

- (id)POSTQueryJSONSynchronousURL:(NSString *)url
                          parameters:(NSDictionary *)parameters
                                kind:(PPNetworkRequestKind)kind
                        extraHeaders:(NSDictionary *)extraHeaders
                             timeout:(NSTimeInterval)timeout
                          statusCode:(NSInteger *)statusCode
                               error:(NSError **)error;

- (NSData *)GETDataSynchronousURL:(NSString *)url
                          headers:(NSDictionary *)headers
                          timeout:(NSTimeInterval)timeout
                       statusCode:(NSInteger *)statusCode
                  responseHeaders:(NSDictionary **)responseHeaders
                            error:(NSError **)error;

- (LNKTask *)GETDataURL:(NSString *)url
                headers:(NSDictionary *)headers
                timeout:(NSTimeInterval)timeout
       usingImageClient:(BOOL)useImageClient
             completion:(void (^)(NSData *data, NSInteger statusCode, NSDictionary *responseHeaders, NSError *error))completion;

- (LNKMediaStream *)mediaStreamRequestWithURL:(NSString *)url
                                      method:(NSString *)method
                                 rangeHeader:(NSString *)rangeHeader
                                     timeout:(NSTimeInterval)timeout
                                 bufferBytes:(NSUInteger)bufferBytes
                                connectTimeout:(NSTimeInterval)connectTimeout
                                  onResponse:(PPNetworkMediaResponseBlock)onResponse
                                      onData:(PPNetworkMediaDataBlock)onData
                                  onComplete:(PPNetworkMediaCompleteBlock)onComplete;

- (LNKMediaStream *)mediaStreamRequestWithURL:(NSString *)url
                                      method:(NSString *)method
                                 rangeHeader:(NSString *)rangeHeader
                                     timeout:(NSTimeInterval)timeout
                                 bufferBytes:(NSUInteger)bufferBytes
                                  onResponse:(PPNetworkMediaResponseBlock)onResponse
                                      onData:(PPNetworkMediaDataBlock)onData
                                  onComplete:(PPNetworkMediaCompleteBlock)onComplete;


// P0-3: warm a DNS/TCP/TLS connection on the MEDIA client (so the subsequent
// proxy mediaStream can reuse it), and fetch small media data through the same
// media client for early head prefetch. Both are best-effort diagnostics helpers.
- (void)warmConnectionForURL:(NSString *)url;
- (void)fetchDataWithMediaClientURL:(NSString *)url
                              headers:(NSDictionary *)headers
                              timeout:(NSTimeInterval)timeout
                           completion:(void (^)(NSData *data, NSDictionary *responseHeaders, NSInteger statusCode, NSError *error))completion;

- (LNKMediaStream *)speedTestURL:(NSString *)url
                        maxBytes:(NSUInteger)maxBytes
                  connectTimeout:(NSTimeInterval)connectTimeout
                         timeout:(NSTimeInterval)timeout
                      completion:(void (^)(NSInteger statusCode, double ttfbMilliseconds, double speedMBps, long long bytes, NSError *error))completion;

@end
