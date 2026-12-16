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

@end
