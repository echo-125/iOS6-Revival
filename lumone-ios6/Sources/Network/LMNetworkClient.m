#import "LMNetworkClient.h"
#import "LegacyNetworkKit.h"
#import "LMCredentialPolicy.h"
#import "LMStoragePaths.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

@interface LMNetworkClient ()
@property (nonatomic, strong) LNKClient *client;
@end

@implementation LMNetworkClient

+ (NSString *)defaultCABundlePath {
	// R12: prefer a data-partition override, then fall back to the app bundle.
	NSString *override = [[LMStoragePaths shared] caBundleOverridePath];
	NSFileManager *fm = [NSFileManager defaultManager];
	NSDictionary *attrs = [fm attributesOfItemAtPath:override error:NULL];
	if (attrs != nil && [[attrs objectForKey:NSFileSize] unsignedLongLongValue] > 0) {
		[[LMDiagnostics shared] log:@"ca: using data-partition override %@", override];
		return override;
	}
	NSString *bundled = [[NSBundle mainBundle] pathForResource:@"ca-bundle" ofType:@"crt"];
	[[LMDiagnostics shared] log:@"ca: using bundle %@ (override %@)",
		bundled, (attrs != nil ? @"empty" : @"absent")];
	return bundled;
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
	return [self POST:url body:body headers:headers completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		id json = nil;
		if (e == nil && [data length] > 0)
			json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (completion) completion(json, resp ? resp.statusCode : -1, e);
	}];
}

- (LNKTask *)POST:(NSString *)url
             body:(NSData *)body
          headers:(NSDictionary *)headers
       completion:(LMNetworkRawCompletion)completion {
	return [self POST:url body:body headers:headers timeout:0.0 completion:completion];
}

- (LNKTask *)POST:(NSString *)url
             body:(NSData *)body
          headers:(NSDictionary *)headers
          timeout:(NSTimeInterval)timeout
       completion:(LMNetworkRawCompletion)completion {
	NSError *credErr = [self credentialErrorForURL:url headers:headers];
	if (credErr != nil) {
		if (completion) completion(nil, nil, credErr);
		return nil;
	}
	LNKRequest *req = [LNKRequest requestWithURL:url method:LNKMethodPOST];
	req.body = body;
	req.timeout = (timeout > 0.0) ? timeout : 30.0;
	for (NSString *name in headers) {
		[req setHeader:headers[name] forName:name];
	}
	return [self.client sendRequest:req completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		if (completion) completion(resp, data, e);
	}];
}

- (LNKMediaStream *)mediaStreamRequest:(LNKRequest *)request
                            onResponse:(void (^)(LNKMediaResponse *))onResponse
                                onData:(void (^)(NSData *))onData
                            onComplete:(void (^)(NSError *))onComplete {
	// The media path attaches Cookie/Authorization for the CDN; it must be held
	// to the same no-cleartext-credentials rule as the control path, so the check
	// belongs at the entry point of this method too.
	NSError *credErr = [self credentialErrorForURL:request.url headers:request.headers];
	if (credErr != nil) {
		[[LMDiagnostics shared] log:@"media: refused stream to non-HTTPS URL with credentials"];
		if (onComplete) {
			dispatch_async(dispatch_get_main_queue(), ^{
				onComplete(credErr);
			});
		}
		return nil;
	}
	return [self.client mediaStreamRequest:request
							   onResponse:onResponse
								   onData:onData
							   onComplete:onComplete];
}

@end
