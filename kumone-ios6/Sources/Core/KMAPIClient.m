#import "KMAPIClient.h"

#import "KMAlbum.h"
#import "KMArtist.h"
#import "KMDiagnostics.h"
#import "KMDirectCrypto.h"
#import "KMLyricLine.h"
#import "KMLyricParser.h"
#import "KMPlaylist.h"
#import "KMQRCodeGenerator.h"
#import "KMSessionStore.h"
#import "KMTrack.h"
#import "KMUnblockService.h"

NSString *const kKMAPIErrorDomain = @"com.kumone.ios6.api";
NSString *const kKMLikedTracksDidChangeNotification = @"KMLikedTracksDidChangeNotification";

static NSString *const kKMAudioQualityKey = @"kumone.audioQuality";
static NSString *const kKMShowTranslationKey = @"kumone.showLyricTranslation";

static const NSTimeInterval kKMMetadataTimeout = 15.0;
static const NSTimeInterval kKMSearchTimeout = 15.0;
static const NSTimeInterval kKMLyricTimeout = 25.0;
static const NSTimeInterval kKMPlaylistTimeout = 35.0;
static const NSTimeInterval kKMAudioResolveTimeout = 15.0;
static const NSTimeInterval kKMAudioURLCacheTTL = 600.0; // 10 minutes
static const CGFloat kKMQRRenderSize = 200.0;

@implementation KMAudioEntry
@end

#pragma mark - Request wrapper

@interface KMAPIRequest : NSObject <NSURLConnectionDataDelegate>
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, strong) NSMutableData *data;
@property (nonatomic, assign) NSInteger statusCode;
@property (nonatomic, strong) NSHTTPURLResponse *httpResponse;
@property (nonatomic, strong) NSURL *requestURL;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) void (^handler)(NSData *data, NSHTTPURLResponse *response, NSError *error);
@end

@implementation KMAPIRequest

- (NSCachedURLResponse *)connection:(NSURLConnection *)connection
				  willCacheResponse:(NSCachedURLResponse *)cachedResponse {
	return nil;
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
	if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
		self.httpResponse = (NSHTTPURLResponse *)response;
		self.statusCode = [self.httpResponse statusCode];
	}
	[self.data setLength:0];
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
	[self.data appendData:data];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
	[self finishWithError:nil];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
	[self finishWithError:error];
}

- (void)finishWithError:(NSError *)error {
	if (self.finished) {
		return;
	}
	self.finished = YES;
	NSData *data = self.data;
	self.data = nil;
	void (^handler)(NSData *, NSHTTPURLResponse *, NSError *) = self.handler;
	self.handler = nil;
	self.connection = nil;
	if (handler) {
		handler(data, self.httpResponse, error);
	}
}

@end

#pragma mark - Client

@interface KMAPIClient ()
@property (nonatomic, strong) NSOperationQueue *requestQueue;
@property (nonatomic, strong) NSMutableSet *activeRequests;
@property (nonatomic, strong) dispatch_queue_t stateQueue;
@property (nonatomic, strong) dispatch_queue_t playlistCacheQueue;
@property (nonatomic, strong) NSMutableDictionary *audioCache; // @(trackId) -> KMAudioEntry
@property (nonatomic, strong) NSMutableDictionary *inFlightAudio; // @(trackId) -> NSMutableArray of callbacks
@property (nonatomic, strong) NSSet *likedIDsSet;
@property (nonatomic, copy) NSString *playlistCachePath;
@property (nonatomic, copy) NSString *cloudCachePath;
@end

@implementation KMAPIClient

+ (instancetype)sharedClient {
	static KMAPIClient *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMAPIClient alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_requestQueue = [[NSOperationQueue alloc] init];
		[_requestQueue setMaxConcurrentOperationCount:2];
		_activeRequests = [NSMutableSet set];
		_stateQueue = dispatch_queue_create("com.kumone.ios6.apiclient.state", NULL);
		_playlistCacheQueue = dispatch_queue_create("com.kumone.ios6.apiclient.plcache", NULL);
		_audioCache = [NSMutableDictionary dictionary];
		_inFlightAudio = [NSMutableDictionary dictionary];
		_likedIDsSet = [NSSet set];
		_playlistCachePath = [self buildPlaylistsCacheFilePath];
		_cloudCachePath = [self buildCloudCacheFilePath];

		NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
		if ([defaults objectForKey:kKMShowTranslationKey] == nil) {
			[defaults setBool:YES forKey:kKMShowTranslationKey];
			[defaults synchronize];
		}

		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleMemoryWarning:)
													 name:UIApplicationDidReceiveMemoryWarningNotification
												   object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)handleMemoryWarning:(NSNotification *)notification {
	[self clearAudioURLCache];
}

#pragma mark - Preferences

- (KMAudioQuality)audioQuality {
	NSInteger raw = [[NSUserDefaults standardUserDefaults] integerForKey:kKMAudioQualityKey];
	return (raw == KMAudioQualityLowest) ? KMAudioQualityLowest : KMAudioQualityStandard;
}

- (void)setAudioQuality:(KMAudioQuality)audioQuality {
	KMAudioQuality normalized = (audioQuality == KMAudioQualityLowest)
		? KMAudioQualityLowest : KMAudioQualityStandard;
	if (normalized != [self audioQuality]) {
		[[NSUserDefaults standardUserDefaults] setInteger:normalized forKey:kKMAudioQualityKey];
		[[NSUserDefaults standardUserDefaults] synchronize];
		[self clearAudioURLCache];
	}
}

- (BOOL)showLyricTranslation {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if ([defaults objectForKey:kKMShowTranslationKey] == nil) {
		return YES;
	}
	return [defaults boolForKey:kKMShowTranslationKey];
}

- (void)setShowLyricTranslation:(BOOL)showLyricTranslation {
	[[NSUserDefaults standardUserDefaults] setBool:showLyricTranslation forKey:kKMShowTranslationKey];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Liked set

- (NSSet *)likedTrackIDs {
	__block NSSet *copy = nil;
	dispatch_sync(self.stateQueue, ^{
		copy = self.likedIDsSet;
	});
	return copy ?: [NSSet set];
}

- (BOOL)isTrackLiked:(long long)trackId {
	if (trackId <= 0) {
		return NO;
	}
	__block BOOL liked = NO;
	dispatch_sync(self.stateQueue, ^{
		liked = [self.likedIDsSet containsObject:@(trackId)];
	});
	return liked;
}

- (void)replaceLikedSet:(NSSet *)newSet {
	dispatch_sync(self.stateQueue, ^{
		self.likedIDsSet = newSet ?: [NSSet set];
	});
	dispatch_async(dispatch_get_main_queue(), ^{
		[[NSNotificationCenter defaultCenter] postNotificationName:kKMLikedTracksDidChangeNotification
															object:self];
	});
}

#pragma mark - Image CDN URL

- (NSURL *)coverURLForPath:(NSString *)path size:(NSInteger)size {
	if (![path isKindOfClass:[NSString class]] || [path length] == 0) {
		return nil;
	}
	NSString *work = path;
	// Strip existing ?param=... or &param=... if present so CDN applies the requested size.
	NSRange qRange = [work rangeOfString:@"?"];
	if (qRange.location == NSNotFound) {
		return [NSURL URLWithString:[NSString stringWithFormat:@"%@?param=%ldy%ld",
			work, (long)size, (long)size]];
	}
	NSString *base = [work substringToIndex:qRange.location];
	NSString *query = [work substringFromIndex:qRange.location + 1];
	NSMutableArray *kept = [NSMutableArray array];
	for (NSString *part in [query componentsSeparatedByString:@"&"]) {
		if ([part length] == 0 || [part hasPrefix:@"param="]) {
			continue;
		}
		[kept addObject:part];
	}
	[kept addObject:[NSString stringWithFormat:@"param=%ldy%ld", (long)size, (long)size]];
	return [NSURL URLWithString:[NSString stringWithFormat:@"%@?%@",
		base, [kept componentsJoinedByString:@"&"]]];
}

#pragma mark - eapi transport

- (NSError *)errorWithCode:(NSInteger)code message:(NSString *)message {
	return [NSError errorWithDomain:kKMAPIErrorDomain
							   code:code
						   userInfo:@{NSLocalizedDescriptionKey: message ?: @"未知错误"}];
}

- (void)postEAPI:(NSString *)path
		 payload:(NSDictionary *)payload
		 timeout:(NSTimeInterval)timeout
   absorbCookies:(BOOL)absorbCookies
passthroughCodes:(NSSet *)passthroughCodes
	  completion:(void (^)(NSDictionary *json, NSError *error))completion {
	[self postEAPI:path
		   payload:payload
			scheme:@"https"
		   timeout:timeout
	 absorbCookies:absorbCookies
  passthroughCodes:passthroughCodes
	 allowFallback:YES
		completion:completion];
}

- (void)postEAPI:(NSString *)path
		 payload:(NSDictionary *)payload
			scheme:(NSString *)scheme
		 timeout:(NSTimeInterval)timeout
   absorbCookies:(BOOL)absorbCookies
passthroughCodes:(NSSet *)passthroughCodes
	 allowFallback:(BOOL)allowFallback
	  completion:(void (^)(NSDictionary *json, NSError *error))completion {
	NSURLConnection *conn = nil;
	@autoreleasepool {
		KMSessionStore *store = [KMSessionStore shared];
		NSDictionary *cookies = [store cookiesSnapshot];
		NSDictionary *eapiHeader = [KMDirectCrypto eapiHeaderWithDeviceId:store.deviceId cookies:cookies];

		NSMutableDictionary *body = [NSMutableDictionary dictionaryWithDictionary:(payload ?: @{})];
		[body setObject:eapiHeader forKey:@"header"];
		[body setObject:@(NO) forKey:@"e_r"];

		NSString *apiPath = [@"/api" stringByAppendingString:path];
		NSString *params = [KMDirectCrypto eapiEncryptWithAPIPath:apiPath payload:body];
		if (params == nil) {
			NSError *err = [self errorWithCode:-10 message:@"eapi 加密失败"];
			dispatch_async(dispatch_get_main_queue(), ^{
				if (completion) completion(nil, err);
			});
			return;
		}

		NSString *form = [KMDirectCrypto encodeForm:@{@"params": params}];
		NSData *formData = [form dataUsingEncoding:NSUTF8StringEncoding];
		NSString *urlString = [NSString stringWithFormat:@"%@://%@/eapi%@",
			scheme, [KMDirectCrypto interfaceHost], path];
		NSURL *url = [NSURL URLWithString:urlString];

		NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
															  cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
														  timeoutInterval:timeout];
		[request setHTTPMethod:@"POST"];
		[request setValue:@"*/*" forHTTPHeaderField:@"Accept"];
		[request setValue:[KMDirectCrypto eapiUserAgent] forHTTPHeaderField:@"User-Agent"];
		[request setValue:[NSString stringWithFormat:@"https://%@", [KMDirectCrypto webHost]]
	   forHTTPHeaderField:@"Referer"];
		[request setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
		[request setValue:[store cookieHeaderWithExtra:eapiHeader] forHTTPHeaderField:@"Cookie"];
		[request setHTTPBody:formData];

		KMAPIRequest *wrapper = [[KMAPIRequest alloc] init];
		wrapper.data = [NSMutableData data];
		wrapper.requestURL = url;

		__weak KMAPIClient *weakSelf = self;
		__weak KMAPIRequest *weakWrapper = wrapper;
		wrapper.handler = ^(NSData *data, NSHTTPURLResponse *response, NSError *transportError) {
			KMAPIClient *strongSelf = weakSelf;
			KMAPIRequest *strongWrapper = weakWrapper;
			if (strongSelf == nil) {
				return;
			}
			dispatch_sync(strongSelf.stateQueue, ^{
				[strongSelf.activeRequests removeObject:strongWrapper];
			});
			strongWrapper.data = nil;

			if (transportError != nil) {
				if (allowFallback && [scheme isEqualToString:@"https"]) {
					[[KMDiagnostics shared] log:@"eapi %@: https failed (%ld %@), falling back to http",
						path, (long)[transportError code], [transportError localizedDescription]];
					[strongSelf postEAPI:path
								 payload:payload
								  scheme:@"http"
								 timeout:timeout
						   absorbCookies:absorbCookies
						passthroughCodes:passthroughCodes
						   allowFallback:NO
							  completion:completion];
					return;
				}
				dispatch_async(dispatch_get_main_queue(), ^{
					if (completion) completion(nil, transportError);
				});
				return;
			}

			if (absorbCookies && response != nil) {
				[[KMSessionStore shared] absorbSetCookieHeadersFromResponse:response forURL:url];
			}

			NSInteger status = response ? [response statusCode] : 0;
			if (status < 200 || status >= 300) {
				NSError *httpErr = [strongSelf errorWithCode:status
													 message:[NSString stringWithFormat:@"HTTP %ld", (long)status]];
				dispatch_async(dispatch_get_main_queue(), ^{
					if (completion) completion(nil, httpErr);
				});
				return;
			}

			NSDictionary *dict = nil;
			NSError *parseErr = nil;
			@autoreleasepool {
				NSError *jsonErr = nil;
				id obj = ([data length] > 0)
					? [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr]
					: nil;
				if (jsonErr != nil || ![obj isKindOfClass:[NSDictionary class]]) {
					parseErr = [strongSelf errorWithCode:-2 message:@"响应解析失败"];
				} else {
					dict = (NSDictionary *)obj;
				}
			}
			if (parseErr != nil) {
				dispatch_async(dispatch_get_main_queue(), ^{
					if (completion) completion(nil, parseErr);
				});
				return;
			}
			id rawCode = [dict objectForKey:@"code"];
			if ([rawCode isKindOfClass:[NSNumber class]]) {
				NSInteger bizCode = [rawCode integerValue];
				if (bizCode != 200 && ![passthroughCodes containsObject:@(bizCode)]) {
					NSString *msg = [dict objectForKey:@"message"];
					if (![msg isKindOfClass:[NSString class]] || [msg length] == 0) {
						msg = [dict objectForKey:@"msg"];
					}
					if (![msg isKindOfClass:[NSString class]] || [msg length] == 0) {
						msg = (bizCode == 301) ? @"需要登录" :
							[NSString stringWithFormat:@"接口错误 (%ld)", (long)bizCode];
					}
					if (bizCode == 301 && [[KMSessionStore shared] loggedIn]) {
						[[KMSessionStore shared] markSessionExpired];
					}
					NSError *bizErr = [strongSelf errorWithCode:bizCode message:msg];
					dispatch_async(dispatch_get_main_queue(), ^{
						if (completion) completion(nil, bizErr);
					});
					return;
				}
			}

			dispatch_async(dispatch_get_main_queue(), ^{
				@autoreleasepool {
					if (completion) completion(dict, nil);
				}
			});
		};

		conn = [[NSURLConnection alloc] initWithRequest:request
											   delegate:wrapper
									   startImmediately:NO];
		[conn setDelegateQueue:self.requestQueue];
		wrapper.connection = conn;
		dispatch_sync(self.stateQueue, ^{
			[self.activeRequests addObject:wrapper];
		});
	}
	[conn start];
}

#pragma mark - Auth & connectivity

- (void)checkHealth:(KMAPIHealthCompletion)completion {
	KMSessionStore *store = [KMSessionStore shared];
	if (store.loggedIn) {
		[self postEAPI:@"/nuser/account/get"
			   payload:@{}
			   timeout:kKMMetadataTimeout
		 absorbCookies:YES
	  passthroughCodes:nil
			completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(NO, store.loggedIn, store.uid, error);
				return;
			}
			[store clearSessionExpired];
			id profile = [json objectForKey:@"profile"];
			if ([profile isKindOfClass:[NSDictionary class]]) {
				[store setProfileDictionary:profile];
			}
			if (completion) {
				completion(YES, store.loggedIn, store.uid, nil);
			}
		}];
	} else {
		[self postEAPI:@"/search/defaultkeyword/get"
			   payload:@{}
			   timeout:kKMMetadataTimeout
		 absorbCookies:YES
	  passthroughCodes:nil
			completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(NO, NO, @"", error);
				return;
			}
			if (completion) completion(YES, NO, @"", nil);
		}];
	}
}

- (void)createQR:(KMAPIQRCompletion)completion {
	[self postEAPI:@"/login/qrcode/unikey"
		   payload:@{@"type": @3}
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, nil, error);
			return;
		}
		NSString *unikey = [json objectForKey:@"unikey"];
		if (![unikey isKindOfClass:[NSString class]] || [unikey length] == 0) {
			if (completion) completion(nil, nil, [self errorWithCode:-3 message:@"未获取到二维码 key"]);
			return;
		}
		NSString *loginURL = [NSString stringWithFormat:@"https://%@/login?codekey=%@",
			[KMDirectCrypto webHost], unikey];
		UIImage *qrImage = [KMQRCodeGenerator qrImageForString:loginURL pixelSize:kKMQRRenderSize];
		if (qrImage == nil) {
			if (completion) completion(nil, nil, [self errorWithCode:-4 message:@"本地生成二维码失败"]);
			return;
		}
		if (completion) completion(unikey, qrImage, nil);
	}];
}

- (void)checkQRWithKey:(NSString *)key completion:(KMAPIQRCheckCompletion)completion {
	if ([key length] == 0) {
		if (completion) completion(0, @"", [self errorWithCode:-1 message:@"missing key"]);
		return;
	}
	NSSet *qrCodes = [NSSet setWithObjects:@800, @801, @802, @803, nil];
	[self postEAPI:@"/login/qrcode/client/login"
		   payload:@{@"key": key, @"type": @3}
		   timeout:kKMMetadataTimeout
	 absorbCookies:YES
  passthroughCodes:qrCodes
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(0, @"", error);
			return;
		}
		NSInteger code = [[json objectForKey:@"code"] integerValue];
		NSString *nickname = [json objectForKey:@"nickname"];
		if (![nickname isKindOfClass:[NSString class]]) {
			nickname = @"";
		}

		// Some responses also carry a `cookie` string in the JSON body.
		id rawCookieStr = [json objectForKey:@"cookie"];
		if ([rawCookieStr isKindOfClass:[NSString class]] && [(NSString *)rawCookieStr length] > 0) {
			NSDictionary *parsed = [KMDirectCrypto parseCookieString:rawCookieStr];
			[[KMSessionStore shared] ingestCookies:parsed];
		}

		if (code == 803) {
			[self postEAPI:@"/nuser/account/get"
				   payload:@{}
				   timeout:kKMMetadataTimeout
			 absorbCookies:YES
		  passthroughCodes:nil
				completion:^(NSDictionary *accJson, NSError *accErr) {
				id profile = [accJson objectForKey:@"profile"];
				NSString *finalNick = nickname;
				if ([profile isKindOfClass:[NSDictionary class]]) {
					[[KMSessionStore shared] setProfileDictionary:profile];
					NSString *pNick = [profile objectForKey:@"nickname"];
					if ([pNick isKindOfClass:[NSString class]] && [pNick length] > 0) {
						finalNick = pNick;
					}
				}
				[self fetchLikedTrackIDs:nil];
				if (completion) completion(803, finalNick ?: @"", nil);
			}];
			return;
		}
		if (completion) completion(code, nickname, nil);
	}];
}

- (void)logout:(KMAPIEmptyCompletion)completion {
	[self postEAPI:@"/logout"
		   payload:@{}
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		[[KMSessionStore shared] clearAuthentication];
		[self clearAudioURLCache];
		[self clearPlaylistsCache];
		[self clearCloudCache];
		[self replaceLikedSet:[NSSet set]];
		if (completion) completion(error);
	}];
}

#pragma mark - Playlists cache & library

- (NSString *)buildPlaylistsCacheFilePath {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *cachesDir = ([paths count] > 0)
		? [paths objectAtIndex:0]
		: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches"];
	[[NSFileManager defaultManager] createDirectoryAtPath:cachesDir
							  withIntermediateDirectories:YES
											   attributes:nil
													error:NULL];
	return [cachesDir stringByAppendingPathComponent:@"playlists_cache.json"];
}

- (NSString *)playlistsCacheFilePath {
	return self.playlistCachePath;
}

- (NSArray *)loadCachedPlaylists {
	NSMutableArray *result = nil;
	@autoreleasepool {
		NSData *data = [NSData dataWithContentsOfFile:self.playlistCachePath];
		if ([data length] == 0) {
			return nil;
		}
		id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (![parsed isKindOfClass:[NSDictionary class]]) {
			return nil;
		}
		NSString *cachedUid = [parsed objectForKey:@"uid"];
		NSString *currentUid = [[KMSessionStore shared] uid];
		if ([currentUid length] > 0 && [cachedUid isKindOfClass:[NSString class]] &&
			[cachedUid length] > 0 && ![cachedUid isEqualToString:currentUid]) {
			return nil;
		}
		NSArray *rawList = [parsed objectForKey:@"playlists"];
		if (![rawList isKindOfClass:[NSArray class]]) {
			return nil;
		}
		result = [NSMutableArray arrayWithCapacity:[rawList count]];
		for (id item in rawList) {
			@autoreleasepool {
				if (![item isKindOfClass:[NSDictionary class]]) {
					continue;
				}
				KMPlaylist *pl = [KMPlaylist playlistWithDictionary:item];
				if (pl != nil && [pl.playlistId length] > 0) {
					[result addObject:pl];
				}
			}
		}
	}
	return result;
}

- (void)saveCachedPlaylists:(NSArray *)playlists {
	NSArray *copy = [playlists copy] ?: @[];
	NSString *uid = [[KMSessionStore shared] uid] ?: @"";
	NSString *path = self.playlistCachePath;
	dispatch_async(self.playlistCacheQueue, ^{
		@autoreleasepool {
			NSMutableArray *serialized = [NSMutableArray arrayWithCapacity:[copy count]];
			for (KMPlaylist *pl in copy) {
				@autoreleasepool {
					if ([pl isKindOfClass:[KMPlaylist class]]) {
						[serialized addObject:[pl dictionaryRepresentation]];
					}
				}
			}
			NSDictionary *payload = @{
				@"uid": uid,
				@"updatedAt": @([[NSDate date] timeIntervalSince1970]),
				@"playlists": serialized,
			};
			NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
			if (data != nil) {
				[data writeToFile:path atomically:YES];
			}
		}
	});
}

- (void)clearPlaylistsCache {
	NSString *path = self.playlistCachePath;
	dispatch_async(self.playlistCacheQueue, ^{
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
	});
}

- (NSString *)buildCloudCacheFilePath {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *cachesDir = ([paths count] > 0)
		? [paths objectAtIndex:0]
		: [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches"];
	[[NSFileManager defaultManager] createDirectoryAtPath:cachesDir
							  withIntermediateDirectories:YES
											   attributes:nil
													error:NULL];
	return [cachesDir stringByAppendingPathComponent:@"cloud_cache.json"];
}

- (NSString *)cloudCacheFilePath {
	return self.cloudCachePath;
}

- (NSArray *)loadCachedCloudTracks {
	NSMutableArray *result = nil;
	@autoreleasepool {
		NSData *data = [NSData dataWithContentsOfFile:self.cloudCachePath];
		if ([data length] == 0) {
			return nil;
		}
		id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (![parsed isKindOfClass:[NSDictionary class]]) {
			return nil;
		}
		NSString *cachedUid = [parsed objectForKey:@"uid"];
		NSString *currentUid = [[KMSessionStore shared] uid];
		if ([currentUid length] > 0 && [cachedUid isKindOfClass:[NSString class]] &&
			[cachedUid length] > 0 && ![cachedUid isEqualToString:currentUid]) {
			return nil;
		}
		NSArray *rawList = [parsed objectForKey:@"tracks"];
		if (![rawList isKindOfClass:[NSArray class]]) {
			return nil;
		}
		result = [NSMutableArray arrayWithCapacity:[rawList count]];
		for (id item in rawList) {
			@autoreleasepool {
				if (![item isKindOfClass:[NSDictionary class]]) {
					continue;
				}
				KMTrack *t = [KMTrack trackWithDictionary:item];
				if (t != nil && t.trackId > 0) {
					[result addObject:t];
				}
			}
		}
	}
	return result;
}

- (void)saveCachedCloudTracks:(NSArray *)tracks {
	NSArray *copy = [tracks copy] ?: @[];
	NSString *uid = [[KMSessionStore shared] uid] ?: @"";
	NSString *path = self.cloudCachePath;
	dispatch_async(self.playlistCacheQueue, ^{
		@autoreleasepool {
			NSMutableArray *serialized = [NSMutableArray arrayWithCapacity:[copy count]];
			for (KMTrack *t in copy) {
				@autoreleasepool {
					if ([t isKindOfClass:[KMTrack class]]) {
						[serialized addObject:[t dictionaryRepresentation]];
					}
				}
			}
			NSDictionary *payload = @{
				@"uid": uid,
				@"updatedAt": @([[NSDate date] timeIntervalSince1970]),
				@"tracks": serialized,
			};
			NSData *data = [NSJSONSerialization dataWithJSONObject:payload options:0 error:NULL];
			if (data != nil) {
				[data writeToFile:path atomically:YES];
			}
		}
	});
}

- (void)clearCloudCache {
	NSString *path = self.cloudCachePath;
	dispatch_async(self.playlistCacheQueue, ^{
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
	});
}

- (NSArray *)tracksFromUpstreamArray:(id)value {
	if (![value isKindOfClass:[NSArray class]]) {
		return @[];
	}
	NSMutableArray *tracks = [NSMutableArray arrayWithCapacity:[value count]];
	for (id item in (NSArray *)value) {
		@autoreleasepool {
			KMTrack *t = [KMTrack trackWithUpstreamDictionary:item];
			if (t != nil && t.trackId > 0) {
				[tracks addObject:t];
			}
		}
	}
	return tracks;
}

- (void)fetchPlaylists:(KMAPIPlaylistsCompletion)completion {
	[self fetchPlaylistsWithOffset:0
							 limit:50
						completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
		(void)hasMore;
		if (completion) {
			completion(playlists, error);
		}
	}];
}

- (void)fetchPlaylistsWithOffset:(NSInteger)offset
						   limit:(NSInteger)limit
					  completion:(KMAPIPlaylistsPageCompletion)completion {
	KMSessionStore *store = [KMSessionStore shared];
	if (!store.loggedIn) {
		if (completion) completion(@[], NO, [self errorWithCode:301 message:@"请先扫码登录"]);
		return;
	}
	NSInteger safeOffset = (offset < 0) ? 0 : offset;
	NSInteger safeLimit = (limit <= 0) ? 50 : limit;

	void (^fetchWithUid)(NSString *) = ^(NSString *uidStr) {
		long long uidNum = [uidStr longLongValue];
		if (uidNum <= 0) {
			if (completion) completion(@[], NO, [self errorWithCode:301 message:@"缺少账号信息，请重新登录"]);
			return;
		}
		[self postEAPI:@"/user/playlist"
			   payload:@{
				   @"uid": @(uidNum),
				   @"limit": @(safeLimit),
				   @"offset": @(safeOffset),
				   @"includeVideo": @YES,
			   }
			   timeout:kKMMetadataTimeout
		 absorbCookies:NO
	  passthroughCodes:nil
			completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, error);
				return;
			}
			id raw = [json objectForKey:@"playlist"];
			NSMutableArray *list = [NSMutableArray array];
			if ([raw isKindOfClass:[NSArray class]]) {
				for (id item in (NSArray *)raw) {
					@autoreleasepool {
						KMPlaylist *pl = [KMPlaylist playlistWithUpstreamDictionary:item];
						if (pl != nil) {
							[list addObject:pl];
						}
					}
				}
			}
			id rawMore = [json objectForKey:@"more"];
			BOOL hasMore = ([rawMore respondsToSelector:@selector(boolValue)] &&
							[rawMore boolValue] &&
							[list count] > 0);
			if (completion) completion(list, hasMore, nil);
		}];
	};

	if ([store.uid length] > 0) {
		fetchWithUid(store.uid);
	} else {
		[self checkHealth:^(BOOL ok, BOOL loggedIn, NSString *uid, NSError *error) {
			if (error != nil || !loggedIn) {
				if (completion) completion(nil, NO, error ?: [self errorWithCode:301 message:@"需要登录"]);
				return;
			}
			fetchWithUid(uid);
		}];
	}
}

- (void)fetchPlaylistTracks:(NSString *)playlistId completion:(KMAPITracksCompletion)completion {
	if ([playlistId length] == 0) {
		if (completion) completion(@[], [self errorWithCode:-1 message:@"歌单 ID 无效"]);
		return;
	}
	if ([playlistId isEqualToString:@"daily"]) {
		[self postEAPI:@"/v3/discovery/recommend/songs"
			   payload:@{}
			   timeout:kKMPlaylistTimeout
		 absorbCookies:NO
	  passthroughCodes:nil
			completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			id data = [json objectForKey:@"data"];
			id dailySongs = [data isKindOfClass:[NSDictionary class]]
				? [data objectForKey:@"dailySongs"] : nil;
			if (completion) completion([self tracksFromUpstreamArray:dailySongs], nil);
		}];
		return;
	}

	long long pid = [playlistId longLongValue];
	if (pid <= 0) {
		if (completion) completion(@[], [self errorWithCode:-1 message:@"歌单 ID 无效"]);
		return;
	}

	[self postEAPI:@"/v6/playlist/detail"
		   payload:@{@"id": @(pid), @"n": @100000, @"s": @8}
		   timeout:kKMPlaylistTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		NSDictionary *pl = [json objectForKey:@"playlist"];
		if (![pl isKindOfClass:[NSDictionary class]]) {
			if (completion) completion(nil, [self errorWithCode:-5 message:@"歌单数据格式异常"]);
			return;
		}
		NSArray *initialTracks = [self tracksFromUpstreamArray:[pl objectForKey:@"tracks"]];
		NSArray *trackIds = [pl objectForKey:@"trackIds"];
		if (![trackIds isKindOfClass:[NSArray class]] || [trackIds count] <= [initialTracks count]) {
			if (completion) completion(initialTracks, nil);
			return;
		}

		// Map known tracks by id, then batch-fill missing trackIds (200 per batch).
		NSMutableDictionary *byId = [NSMutableDictionary dictionaryWithCapacity:[trackIds count]];
		for (KMTrack *t in initialTracks) {
			[byId setObject:t forKey:@(t.trackId)];
		}
		NSMutableArray *orderedIds = [NSMutableArray arrayWithCapacity:[trackIds count]];
		NSMutableArray *missingIds = [NSMutableArray array];
		for (id entry in trackIds) {
			if (![entry isKindOfClass:[NSDictionary class]]) continue;
			id rawId = [entry objectForKey:@"id"];
			if (![rawId respondsToSelector:@selector(longLongValue)]) continue;
			long long tid = [rawId longLongValue];
			if (tid <= 0) continue;
			NSNumber *num = @(tid);
			[orderedIds addObject:num];
			if ([byId objectForKey:num] == nil) {
				[missingIds addObject:num];
			}
		}

		if ([missingIds count] == 0) {
			if (completion) completion(initialTracks, nil);
			return;
		}

		[self fetchSongDetailsForIds:missingIds offset:0 intoMap:byId completion:^{
			NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:[orderedIds count]];
			for (NSNumber *num in orderedIds) {
				KMTrack *t = [byId objectForKey:num];
				if (t != nil) {
					[ordered addObject:t];
				}
			}
			if (completion) completion(ordered, nil);
		}];
	}];
}

- (void)fetchSongDetailsForIds:(NSArray *)ids
						offset:(NSUInteger)offset
					   intoMap:(NSMutableDictionary *)byId
					completion:(void (^)(void))completion {
	if (offset >= [ids count]) {
		if (completion) completion();
		return;
	}
	NSUInteger len = MIN((NSUInteger)200, [ids count] - offset);
	NSMutableArray *parts = [NSMutableArray arrayWithCapacity:len];
	for (NSUInteger i = 0; i < len; i++) {
		NSNumber *num = [ids objectAtIndex:offset + i];
		[parts addObject:[NSString stringWithFormat:@"{\"id\":%lld}", [num longLongValue]]];
	}
	NSString *cParam = [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@","]];
	[self postEAPI:@"/v3/song/detail"
		   payload:@{@"c": cParam}
		   timeout:kKMPlaylistTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error == nil) {
			NSArray *extra = [self tracksFromUpstreamArray:[json objectForKey:@"songs"]];
			for (KMTrack *t in extra) {
				[byId setObject:t forKey:@(t.trackId)];
			}
		}
		[self fetchSongDetailsForIds:ids offset:(offset + len) intoMap:byId completion:completion];
	}];
}

- (void)fetchRadarPlaylists:(KMAPIPlaylistsCompletion)completion {
	NSArray *radarIds = @[@3136952023LL, @2829883282LL, @2829816518LL, @2829896389LL];
	NSMutableDictionary *results = [NSMutableDictionary dictionaryWithCapacity:[radarIds count]];
	__block NSInteger pending = (NSInteger)[radarIds count];
	__block NSError *lastError = nil;

	for (NSNumber *rid in radarIds) {
		[self postEAPI:@"/v6/playlist/detail"
			   payload:@{@"id": rid, @"n": @1, @"s": @0}
			   timeout:kKMMetadataTimeout
		 absorbCookies:NO
	  passthroughCodes:nil
			completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				lastError = error;
			} else {
				id plDict = [json objectForKey:@"playlist"];
				KMPlaylist *pl = [KMPlaylist playlistWithUpstreamDictionary:plDict];
				if (pl != nil) {
					// Names arrive as "今天从《...》听起|私人雷达"
					NSArray *parts = [pl.name componentsSeparatedByString:@"|"];
					if ([parts count] > 1) {
						pl.name = [parts lastObject];
					}
					[results setObject:pl forKey:rid];
				}
			}
			pending -= 1;
			if (pending <= 0) {
				NSMutableArray *ordered = [NSMutableArray arrayWithCapacity:[radarIds count]];
				for (NSNumber *idKey in radarIds) {
					KMPlaylist *item = [results objectForKey:idKey];
					if (item != nil) {
						[ordered addObject:item];
					}
				}
				if ([ordered count] == 0 && lastError != nil) {
					if (completion) completion(nil, lastError);
				} else {
					if (completion) completion(ordered, nil);
				}
			}
		}];
	}
}

- (void)fetchCloudTracksWithOffset:(NSInteger)offset
							 limit:(NSInteger)limit
						completion:(KMAPICloudPageCompletion)completion {
	NSInteger effectiveLimit = (limit > 0) ? limit : 100;
	NSInteger effectiveOffset = MAX(0, offset);
	[self postEAPI:@"/v1/cloud/get"
		   payload:@{@"limit": @(effectiveLimit), @"offset": @(effectiveOffset)}
		   timeout:kKMPlaylistTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, NO, 0, error);
			return;
		}
		NSArray *data = [json objectForKey:@"data"];
		NSMutableArray *tracks = [NSMutableArray array];
		NSMutableSet *seen = [NSMutableSet set];
		if ([data isKindOfClass:[NSArray class]]) {
			for (id item in data) {
				@autoreleasepool {
					KMTrack *track = [KMTrack trackWithUpstreamDictionary:item];
					if (track != nil && track.trackId > 0 && ![seen containsObject:@(track.trackId)]) {
						[seen addObject:@(track.trackId)];
						[tracks addObject:track];
					}
				}
			}
		}
		BOOL hasMore = ([[json objectForKey:@"hasMore"] boolValue] && [data isKindOfClass:[NSArray class]] && [data count] > 0);
		id rawCount = [json objectForKey:@"count"];
		NSInteger totalCount = [rawCount respondsToSelector:@selector(integerValue)]
			? [rawCount integerValue] : (effectiveOffset + (NSInteger)[tracks count]);
		if (completion) completion(tracks, hasMore, totalCount, nil);
	}];
}

- (void)fetchArtistHotTracks:(long long)artistId completion:(KMAPITracksCompletion)completion {
	if (artistId <= 0) {
		if (completion) completion(@[], [self errorWithCode:-1 message:@"歌手 ID 无效"]);
		return;
	}
	NSString *path = [NSString stringWithFormat:@"/v1/artist/%lld", artistId];
	[self postEAPI:path
		   payload:@{}
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		if (completion) completion([self tracksFromUpstreamArray:[json objectForKey:@"hotSongs"]], nil);
	}];
}

- (void)fetchAlbumTracks:(long long)albumId completion:(KMAPITracksCompletion)completion {
	if (albumId <= 0) {
		if (completion) completion(@[], [self errorWithCode:-1 message:@"专辑 ID 无效"]);
		return;
	}
	NSString *path = [NSString stringWithFormat:@"/v1/album/%lld", albumId];
	[self postEAPI:path
		   payload:@{}
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		if (completion) completion([self tracksFromUpstreamArray:[json objectForKey:@"songs"]], nil);
	}];
}

#pragma mark - Liked / FM / Heartbeat

- (void)fetchLikedTrackIDs:(void (^)(NSSet *likedIds, NSError *error))completion {
	KMSessionStore *store = [KMSessionStore shared];
	long long uidNum = [store.uid longLongValue];
	if (!store.loggedIn || uidNum <= 0) {
		if (completion) completion([self likedTrackIDs], nil);
		return;
	}
	[self postEAPI:@"/song/like/get"
		   payload:@{@"uid": @(uidNum)}
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		id rawIds = [json objectForKey:@"ids"];
		NSMutableSet *set = [NSMutableSet set];
		if ([rawIds isKindOfClass:[NSArray class]]) {
			for (id item in (NSArray *)rawIds) {
				if ([item respondsToSelector:@selector(longLongValue)]) {
					long long val = [item longLongValue];
					if (val > 0) {
						[set addObject:@(val)];
					}
				}
			}
		}
		[self replaceLikedSet:set];
		if (completion) completion(set, nil);
	}];
}

- (void)setTrackId:(long long)trackId liked:(BOOL)liked completion:(KMAPIEmptyCompletion)completion {
	if (trackId <= 0) {
		if (completion) completion([self errorWithCode:-1 message:@"歌曲 ID 无效"]);
		return;
	}
	if (![[KMSessionStore shared] loggedIn]) {
		if (completion) completion([self errorWithCode:301 message:@"请先登录"]);
		return;
	}

	// Optimistic update
	__block BOOL wasLiked = NO;
	NSMutableSet *updated = nil;
	dispatch_sync(self.stateQueue, ^{
		wasLiked = [self.likedIDsSet containsObject:@(trackId)];
	});
	updated = [[self likedTrackIDs] mutableCopy];
	if (liked) {
		[updated addObject:@(trackId)];
	} else {
		[updated removeObject:@(trackId)];
	}
	[self replaceLikedSet:updated];

	[self postEAPI:@"/radio/like"
		   payload:@{
			   @"alg": @"itembased",
			   @"trackId": [NSString stringWithFormat:@"%lld", trackId],
			   @"like": liked ? @"true" : @"false",
			   @"time": @"3",
		   }
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			// Roll back optimistic state on failure
			NSMutableSet *rollback = [[self likedTrackIDs] mutableCopy];
			if (wasLiked) {
				[rollback addObject:@(trackId)];
			} else {
				[rollback removeObject:@(trackId)];
			}
			[self replaceLikedSet:rollback];
		}
		if (completion) completion(error);
	}];
}

- (void)fetchPersonalFM:(KMAPITracksCompletion)completion {
	[self postEAPI:@"/v1/radio/get"
		   payload:@{}
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		if (completion) completion([self tracksFromUpstreamArray:[json objectForKey:@"data"]], nil);
	}];
}

- (void)fmTrashTrackId:(long long)trackId completion:(KMAPIEmptyCompletion)completion {
	if (trackId <= 0) {
		if (completion) completion(nil);
		return;
	}
	[self postEAPI:@"/radio/trash/add"
		   payload:@{
			   @"alg": @"RT",
			   @"songId": [NSString stringWithFormat:@"%lld", trackId],
			   @"time": @"25",
		   }
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (completion) completion(error);
	}];
}

- (void)fetchIntelligenceTracksWithSeedId:(long long)seedId
								 playlistId:(long long)playlistId
								 completion:(KMAPITracksCompletion)completion {
	if (seedId <= 0 || playlistId <= 0) {
		if (completion) completion(@[], [self errorWithCode:-1 message:@"缺少红心曲目或歌单 ID"]);
		return;
	}
	[self postEAPI:@"/playmode/intelligence/list"
		   payload:@{
			   @"songId": @(seedId),
			   @"type": @"fromPlayOne",
			   @"playlistId": @(playlistId),
			   @"startMusicId": @(seedId),
			   @"count": @1,
		   }
		   timeout:kKMMetadataTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, error);
			return;
		}
		id data = [json objectForKey:@"data"];
		NSMutableArray *tracks = [NSMutableArray array];
		if ([data isKindOfClass:[NSArray class]]) {
			for (id entry in (NSArray *)data) {
				@autoreleasepool {
					if (![entry isKindOfClass:[NSDictionary class]]) continue;
					id info = [entry objectForKey:@"songInfo"];
					KMTrack *t = [KMTrack trackWithUpstreamDictionary:info];
					if (t != nil && t.trackId > 0) {
						[tracks addObject:t];
					}
				}
			}
		}
		if (completion) completion(tracks, nil);
	}];
}

#pragma mark - Search & lyrics

- (void)searchWithKeywords:(NSString *)keywords
					  type:(KMSearchType)type
					 limit:(NSInteger)limit
					offset:(NSInteger)offset
				completion:(KMAPISearchCompletion)completion {
	if ([keywords length] == 0) {
		if (completion) completion(@[], NO, [self errorWithCode:-1 message:@"请输入搜索关键词"]);
		return;
	}
	[self postEAPI:@"/cloudsearch/pc"
		   payload:@{
			   @"s": keywords,
			   @"type": @(type),
			   @"limit": @(limit),
			   @"offset": @(offset),
			   @"total": @YES,
		   }
		   timeout:kKMSearchTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			if (completion) completion(nil, NO, error);
			return;
		}
		NSDictionary *result = [json objectForKey:@"result"];
		if (![result isKindOfClass:[NSDictionary class]]) {
			if (completion) completion(@[], NO, nil);
			return;
		}
		NSMutableArray *items = [NSMutableArray array];
		NSInteger total = 0;
		if (type == KMSearchTypeSong) {
			[items addObjectsFromArray:[self tracksFromUpstreamArray:[result objectForKey:@"songs"]]];
			id c = [result objectForKey:@"songCount"];
			total = [c respondsToSelector:@selector(integerValue)] ? [c integerValue] : (NSInteger)[items count];
		} else if (type == KMSearchTypeArtist) {
			id raw = [result objectForKey:@"artists"];
			if ([raw isKindOfClass:[NSArray class]]) {
				for (id d in (NSArray *)raw) {
					@autoreleasepool {
						KMArtist *a = [KMArtist artistWithUpstreamDictionary:d];
						if (a != nil) [items addObject:a];
					}
				}
			}
			id c = [result objectForKey:@"artistCount"];
			total = [c respondsToSelector:@selector(integerValue)] ? [c integerValue] : (NSInteger)[items count];
		} else if (type == KMSearchTypeAlbum) {
			id raw = [result objectForKey:@"albums"];
			if ([raw isKindOfClass:[NSArray class]]) {
				for (id d in (NSArray *)raw) {
					@autoreleasepool {
						KMAlbum *al = [KMAlbum albumWithUpstreamDictionary:d];
						if (al != nil) [items addObject:al];
					}
				}
			}
			id c = [result objectForKey:@"albumCount"];
			total = [c respondsToSelector:@selector(integerValue)] ? [c integerValue] : (NSInteger)[items count];
		} else if (type == KMSearchTypePlaylist) {
			id raw = [result objectForKey:@"playlists"];
			if ([raw isKindOfClass:[NSArray class]]) {
				for (id d in (NSArray *)raw) {
					@autoreleasepool {
						KMPlaylist *pl = [KMPlaylist playlistWithUpstreamDictionary:d];
						if (pl != nil) [items addObject:pl];
					}
				}
			}
			id c = [result objectForKey:@"playlistCount"];
			total = [c respondsToSelector:@selector(integerValue)] ? [c integerValue] : (NSInteger)[items count];
		}
		BOOL hasMore = ([items count] > 0) && ((offset + (NSInteger)[items count]) < total);
		if (completion) completion(items, hasMore, nil);
	}];
}

- (void)fetchLyricForTrackId:(long long)trackId completion:(KMAPILyricCompletion)completion {
	[self postEAPI:@"/song/lyric/v1"
		   payload:@{
			   @"id": @(trackId),
			   @"cp": @NO,
			   @"lv": @0, @"kv": @0, @"tv": @0, @"rv": @0,
			   @"yv": @0, @"ytv": @0, @"yrv": @0,
		   }
		   timeout:kKMLyricTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error == nil) {
			NSArray *lines = [KMLyricParser linesFromLyricResponse:json];
			if ([lines count] > 0) {
				if (completion) completion(lines, nil);
				return;
			}
		}
		// Fallback to classic /song/lyric
		[self postEAPI:@"/song/lyric"
			   payload:@{@"id": @(trackId), @"lv": @(-1), @"kv": @(-1), @"tv": @(-1), @"rv": @(-1)}
			   timeout:kKMLyricTimeout
		 absorbCookies:NO
	  passthroughCodes:nil
			completion:^(NSDictionary *fbJson, NSError *fbError) {
			if (fbError != nil) {
				if (completion) completion(nil, fbError);
				return;
			}
			NSArray *fbLines = [KMLyricParser linesFromLyricResponse:fbJson];
			if (completion) completion(fbLines, nil);
		}];
	}];
}

#pragma mark - Audio URL resolution & cache

- (KMAudioEntry *)cachedAudioEntryForTrackId:(long long)trackId {
	if (trackId <= 0) {
		return nil;
	}
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	__block KMAudioEntry *entry = nil;
	dispatch_sync(self.stateQueue, ^{
		KMAudioEntry *found = [self.audioCache objectForKey:@(trackId)];
		if (found != nil) {
			if (found.expiresAt > now) {
				entry = found;
			} else {
				[self.audioCache removeObjectForKey:@(trackId)];
			}
		}
	});
	return entry;
}

- (void)storeAudioEntry:(KMAudioEntry *)entry forTrackId:(long long)trackId {
	if (entry == nil || trackId <= 0) {
		return;
	}
	dispatch_sync(self.stateQueue, ^{
		[self.audioCache setObject:entry forKey:@(trackId)];
	});
}

- (void)invalidateAudioCacheForTrackId:(long long)trackId {
	if (trackId <= 0) {
		return;
	}
	dispatch_sync(self.stateQueue, ^{
		[self.audioCache removeObjectForKey:@(trackId)];
	});
}

- (void)clearAudioURLCache {
	dispatch_sync(self.stateQueue, ^{
		[self.audioCache removeAllObjects];
	});
}

- (void)resolveAudioForTrack:(KMTrack *)track completion:(KMAPIAudioCompletion)completion {
	if (track == nil || track.trackId <= 0) {
		NSError *err = [self errorWithCode:-1 message:@"无效曲目"];
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) completion(nil, err);
		});
		return;
	}

	KMAudioEntry *cached = [self cachedAudioEntryForTrackId:track.trackId];
	if (cached != nil) {
		dispatch_async(dispatch_get_main_queue(), ^{
			if (completion) completion(cached, nil);
		});
		return;
	}

	NSNumber *key = @(track.trackId);
	__block BOOL shouldStart = NO;
	dispatch_sync(self.stateQueue, ^{
		NSMutableArray *waiters = [self.inFlightAudio objectForKey:key];
		if (waiters == nil) {
			waiters = [NSMutableArray array];
			[self.inFlightAudio setObject:waiters forKey:key];
			shouldStart = YES;
		}
		if (completion) {
			[waiters addObject:[completion copy]];
		}
	});

	if (!shouldStart) {
		return;
	}

	void (^finishAll)(KMAudioEntry *, NSError *) = ^(KMAudioEntry *entry, NSError *err) {
		if (entry != nil) {
			[self storeAudioEntry:entry forTrackId:track.trackId];
		}
		__block NSArray *callbacks = nil;
		dispatch_sync(self.stateQueue, ^{
			callbacks = [[self.inFlightAudio objectForKey:key] copy];
			[self.inFlightAudio removeObjectForKey:key];
		});
		dispatch_async(dispatch_get_main_queue(), ^{
			for (KMAPIAudioCompletion cb in callbacks) {
				cb(entry, err);
			}
		});
	};

	KMAudioQuality quality = [self audioQuality];
	NSArray *bitrates = (quality == KMAudioQualityLowest)
		? @[@64000, @96000, @128000]
		: @[@128000];

	[self tryOfficialLegacyForTrack:track
						   bitrates:bitrates
							  index:0
						 allowTrial:NO
						 completion:^(KMAudioEntry *officialEntry) {
		if (officialEntry != nil) {
			finishAll(officialEntry, nil);
			return;
		}
		[KMUnblockService resolveTrack:track completion:^(KMUnblockedResult *unblocked) {
			if (unblocked != nil && [unblocked.urlString length] > 0) {
				KMAudioEntry *entry = [[KMAudioEntry alloc] init];
				entry.urlString = unblocked.urlString;
				entry.mime = unblocked.mime;
				entry.source = [NSString stringWithFormat:@"unblock:%@", unblocked.source];
				entry.bitrate = unblocked.bitrate;
				entry.isTrial = NO;
				entry.expiresAt = [[NSDate date] timeIntervalSince1970] + kKMAudioURLCacheTTL;
				finishAll(entry, nil);
				return;
			}
			// Fallback to official trial fragment if available.
			[self tryOfficialLegacyForTrack:track
								   bitrates:@[@128000]
									  index:0
								 allowTrial:YES
								 completion:^(KMAudioEntry *trialEntry) {
				if (trialEntry != nil) {
					trialEntry.source = [@"trial:" stringByAppendingString:trialEntry.source];
					finishAll(trialEntry, nil);
				} else {
					finishAll(nil, [self errorWithCode:404 message:@"暂无可用 MP3/AAC 音源"]);
				}
			}];
		}];
	}];
}

- (void)tryOfficialLegacyForTrack:(KMTrack *)track
						 bitrates:(NSArray *)bitrates
							index:(NSUInteger)index
					   allowTrial:(BOOL)allowTrial
					   completion:(void (^)(KMAudioEntry *entry))completion {
	if (index >= [bitrates count]) {
		if (completion) completion(nil);
		return;
	}
	NSNumber *brNum = [bitrates objectAtIndex:index];
	NSString *idsStr = [NSString stringWithFormat:@"[%lld]", track.trackId];
	[self postEAPI:@"/song/enhance/player/url"
		   payload:@{@"ids": idsStr, @"br": brNum}
		   timeout:kKMAudioResolveTimeout
	 absorbCookies:NO
  passthroughCodes:nil
		completion:^(NSDictionary *json, NSError *error) {
		if (error == nil) {
			NSArray *data = [json objectForKey:@"data"];
			if ([data isKindOfClass:[NSArray class]]) {
				for (id item in data) {
					if (![item isKindOfClass:[NSDictionary class]]) continue;
					KMAudioEntry *entry = [self entryFromOfficialItem:item
															   bitrate:[brNum integerValue]
															allowTrial:allowTrial];
					if (entry != nil) {
						if (completion) completion(entry);
						return;
					}
				}
			}
		}
		[self tryOfficialLegacyForTrack:track
							   bitrates:bitrates
								  index:index + 1
							 allowTrial:allowTrial
							 completion:completion];
	}];
}

- (KMAudioEntry *)entryFromOfficialItem:(NSDictionary *)item
								bitrate:(NSInteger)requestedBr
							 allowTrial:(BOOL)allowTrial {
	id rawCode = [item objectForKey:@"code"];
	if (![rawCode isKindOfClass:[NSNumber class]] || [rawCode integerValue] != 200) {
		return nil;
	}
	NSString *urlString = [item objectForKey:@"url"];
	if (![urlString isKindOfClass:[NSString class]] || [urlString length] == 0) {
		return nil;
	}
	// Strictly forbid FLAC / OGG / APE.
	NSString *fmt = [item objectForKey:@"type"];
	NSString *lowerFmt = [fmt isKindOfClass:[NSString class]] ? [fmt lowercaseString] : @"";
	if ([lowerFmt length] > 0 &&
		![lowerFmt isEqualToString:@"mp3"] &&
		![lowerFmt isEqualToString:@"m4a"] &&
		![lowerFmt isEqualToString:@"aac"] &&
		![lowerFmt isEqualToString:@"mp4"]) {
		return nil;
	}
	NSString *pathLower = [[[urlString componentsSeparatedByString:@"?"] objectAtIndex:0] lowercaseString];
	if ([pathLower hasSuffix:@".flac"] || [pathLower hasSuffix:@".ogg"] || [pathLower hasSuffix:@".opus"]) {
		return nil;
	}

	// Strictly check freeTrialInfo: JSON `null` parses as NSNull, NOT a dictionary.
	id freeTrial = [item objectForKey:@"freeTrialInfo"];
	BOOL isTrial = ([freeTrial isKindOfClass:[NSDictionary class]] && [freeTrial count] > 0);
	if (isTrial && !allowTrial) {
		return nil;
	}

	NSString *mime = ([lowerFmt isEqualToString:@"m4a"] ||
					  [lowerFmt isEqualToString:@"aac"] ||
					  [lowerFmt isEqualToString:@"mp4"] ||
					  [pathLower hasSuffix:@".m4a"] ||
					  [pathLower hasSuffix:@".aac"] ||
					  [pathLower hasSuffix:@".mp4"])
		? @"audio/mp4" : @"audio/mpeg";

	id rawBr = [item objectForKey:@"br"];
	NSInteger actualBr = [rawBr respondsToSelector:@selector(integerValue)]
		? [rawBr integerValue] : requestedBr;

	KMAudioEntry *entry = [[KMAudioEntry alloc] init];
	entry.urlString = urlString;
	entry.mime = mime;
	entry.source = [NSString stringWithFormat:@"official-legacy:%ld", (long)actualBr];
	entry.bitrate = actualBr;
	entry.isTrial = isTrial;
	entry.expiresAt = [[NSDate date] timeIntervalSince1970] + kKMAudioURLCacheTTL;
	return entry;
}

@end
