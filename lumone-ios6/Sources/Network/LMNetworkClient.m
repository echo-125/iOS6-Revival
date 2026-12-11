#import "LMNetworkClient.h"
#import "LegacyNetworkKit.h"
#import "LMCredentialPolicy.h"
#import "LMDefines.h"

@interface LMNetworkClient ()
@property (nonatomic, strong) LNKClient *client;
@end

@implementation LMNetworkClient

+ (NSString *)defaultCABundlePath {
	return [[NSBundle mainBundle] pathForResource:@"ca-bundle" ofType:@"crt"];
}

+ (instancetype)controlClient {
	static LMNetworkClient *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMNetworkClient alloc] initWithCABundlePath:[self defaultCABundlePath]];
	});
	return shared;
}

+ (instancetype)mediaClient {
	static LMNetworkClient *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMNetworkClient alloc] initWithCABundlePath:[self defaultCABundlePath]];
	});
	return shared;
}

- (instancetype)init {
	return [self initWithCABundlePath:[[self class] defaultCABundlePath]];
}

- (instancetype)initWithCABundlePath:(NSString *)path {
	self = [super init];
	if (self) {
		_caBundlePath = [path copy];
		_client = [LNKClient clientWithCABundlePath:path];
	}
	return self;
}

- (void)start {
	[self.client start];
}

- (NSError *)credentialErrorForURL:(NSString *)url headers:(NSDictionary *)headers {
	if (![LMCredentialPolicy requestCarriesCredentials:headers])
		return nil;
	if ([LMCredentialPolicy isHTTPSURL:url])
		return nil;
	return [NSError errorWithDomain:@"LMNetworkErrorDomain"
		code:-1001
		userInfo:@{NSLocalizedDescriptionKey:
			@"refusing to send credentials over a non-HTTPS URL"}];
}

- (LNKTask *)GET:(NSString *)url
         headers:(NSDictionary *)headers
      completion:(LMNetworkRawCompletion)completion {
	NSError *credErr = [self credentialErrorForURL:url headers:headers];
	if (credErr != nil) {
		if (completion) completion(nil, nil, credErr);
		return nil;
	}
	LNKRequest *req = [LNKRequest requestWithURL:url];
	req.timeout = 25;
	for (NSString *name in headers) {
		[req setHeader:headers[name] forName:name];
	}
	return [self.client sendRequest:req completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		if (completion) completion(resp, data, e);
	}];
}

- (LNKTask *)GETJSON:(NSString *)url
             headers:(NSDictionary *)headers
          completion:(LMNetworkCompletion)completion {
	return [self GET:url headers:headers completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		id json = nil;
		if (e == nil && [data length] > 0)
			json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (completion) completion(json, resp ? resp.statusCode : -1, e);
	}];
}

- (LNKTask *)POSTJSON:(NSString *)url
                 body:(NSData *)body
              headers:(NSDictionary *)headers
           completion:(LMNetworkCompletion)completion {
	NSError *credErr = [self credentialErrorForURL:url headers:headers];
	if (credErr != nil) {
		if (completion) completion(nil, -1, credErr);
		return nil;
	}
	LNKRequest *req = [LNKRequest requestWithURL:url method:LNKMethodPOST];
	req.body = body;
	req.timeout = 30;
	for (NSString *name in headers) {
		[req setHeader:headers[name] forName:name];
	}
	return [self.client sendRequest:req completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		id json = nil;
		if (e == nil && [data length] > 0)
			json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (completion) completion(json, resp ? resp.statusCode : -1, e);
	}];
}

@end
