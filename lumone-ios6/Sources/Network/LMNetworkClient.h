#import <Foundation/Foundation.h>

@class LNKTask;
@class LNKResponse;
@class LNKMediaStream;
@class LNKMediaResponse;
@class LNKRequest;

typedef void (^LMNetworkCompletion)(id json, NSInteger status, NSError *error);
typedef void (^LMNetworkRawCompletion)(LNKResponse *response, NSData *data, NSError *error);

// Thin wrapper over LegacyNetworkKit. Two independent instances exist by design:
//   controlClient — JSON/API/login traffic
//   mediaClient   — audio byte streams
// Each owns its own LNKClient (its own network thread + curl multi handle), so a
// stalled media transfer cannot head-of-line block the control plane.
@interface LMNetworkClient : NSObject

+ (instancetype)controlClient;
+ (instancetype)mediaClient;

- (instancetype)initWithCABundlePath:(NSString *)path;

@property (nonatomic, copy) NSString *caBundlePath;

- (void)start;

- (LNKTask *)GET:(NSString *)url
         headers:(NSDictionary *)headers
      completion:(LMNetworkRawCompletion)completion;

- (LNKTask *)GETJSON:(NSString *)url
             headers:(NSDictionary *)headers
          completion:(LMNetworkCompletion)completion;

- (LNKTask *)POSTJSON:(NSString *)url
                 body:(NSData *)body
              headers:(NSDictionary *)headers
           completion:(LMNetworkCompletion)completion;

// Raw POST: returns the LNKResponse so callers can read metrics/setCookieHeaders.
- (LNKTask *)POST:(NSString *)url
             body:(NSData *)body
          headers:(NSDictionary *)headers
       completion:(LMNetworkRawCompletion)completion;

// Same, with an explicit wall-clock timeout (0 keeps the 30 s default).
- (LNKTask *)POST:(NSString *)url
             body:(NSData *)body
          headers:(NSDictionary *)headers
          timeout:(NSTimeInterval)timeout
       completion:(LMNetworkRawCompletion)completion;

// Media streaming on this specific client (the audio proxy MUST use mediaClient,
// i.e. the second independent LNKClient instance).
- (LNKMediaStream *)mediaStreamRequest:(LNKRequest *)request
                            onResponse:(void (^)(LNKMediaResponse *response))onResponse
                                onData:(void (^)(NSData *chunk))onData
                            onComplete:(void (^)(NSError *error))onComplete;

@end
