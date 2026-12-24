#import <Foundation/Foundation.h>

// Provides two isolated LegacyNetworkKit clients:
//  - controlClient: API JSON, M3U imports, and station favicons
//  - mediaClient:   RRStreamRelay HTTPS audio & HLS segments (separate curl_multi thread)
@interface RRHTTPClient : NSObject

+ (instancetype)sharedClient;

- (id)controlLNKClient;
- (id)mediaLNKClient;
- (BOOL)isTLSEnabled;

- (void)GETData:(NSString *)url
		timeout:(NSTimeInterval)timeout
	 completion:(void (^)(NSData *data, NSInteger statusCode, NSError *error))completion;

- (void)GETJSON:(NSString *)url
		timeout:(NSTimeInterval)timeout
	 completion:(void (^)(id json, NSInteger statusCode, NSError *error))completion;

- (void)POSTEmpty:(NSString *)url
		  timeout:(NSTimeInterval)timeout
	   completion:(void (^)(NSData *data, NSInteger statusCode, NSError *error))completion;

@end
