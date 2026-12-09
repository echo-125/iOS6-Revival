#import "KMUnblockService.h"
#import "KMDirectCrypto.h"
#import "KMTrack.h"
#import "KMDiagnostics.h"

static const NSTimeInterval kKMUnblockTotalTimeout = 8.0;
static const NSTimeInterval kKMUnblockHTTPTimeout = 7.5;
static NSString *const kKMKuwoPlaceholderPath = @"/nf/resource/";
static const long long kKMKuwoPlaceholderBytes = 181521;

@implementation KMUnblockedResult
@end

#pragma mark - Lightweight HTTP request for unblock

@interface KMUnblockHTTP : NSObject <NSURLConnectionDataDelegate>
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, strong) NSMutableData *data;
@property (nonatomic, assign) NSInteger statusCode;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, copy) void (^handler)(NSInteger statusCode, NSData *data, NSError *error);
@end

@implementation KMUnblockHTTP

- (void)cancel {
	if (self.finished) {
		return;
	}
	self.finished = YES;
	[self.connection cancel];
	self.connection = nil;
	self.handler = nil;
	self.data = nil;
}

- (NSCachedURLResponse *)connection:(NSURLConnection *)connection
				  willCacheResponse:(NSCachedURLResponse *)cachedResponse {
	return nil;
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
	if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
		self.statusCode = [(NSHTTPURLResponse *)response statusCode];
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
	void (^handler)(NSInteger, NSData *, NSError *) = self.handler;
	self.handler = nil;
	self.connection = nil;
	if (handler) {
		@autoreleasepool {
			handler(self.statusCode, data, error);
		}
	}
}

@end

#pragma mark - Service

@implementation KMUnblockService

+ (NSOperationQueue *)sharedQueue {
	static NSOperationQueue *queue = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		queue = [[NSOperationQueue alloc] init];
		[queue setMaxConcurrentOperationCount:3];
	});
	return queue;
}

+ (NSString *)normalizeString:(NSString *)value {
	if (![value isKindOfClass:[NSString class]] || [value length] == 0) {
		return @"";
	}
	NSMutableString *work = [value mutableCopy];
	CFStringNormalize((__bridge CFMutableStringRef)work, kCFStringNormalizationFormKD);
	NSString *lower = [work lowercaseString];

	// Strip combining marks, then NFKC fold, then keep alphanumerics only.
	NSCharacterSet *combining = [NSCharacterSet nonBaseCharacterSet];
	NSMutableString *stripped = [NSMutableString stringWithCapacity:[lower length]];
	for (NSUInteger i = 0; i < [lower length]; i++) {
		unichar ch = [lower characterAtIndex:i];
		if (![combining characterIsMember:ch]) {
			[stripped appendFormat:@"%C", ch];
		}
	}
	CFStringNormalize((__bridge CFMutableStringRef)stripped, kCFStringNormalizationFormKC);

	NSCharacterSet *alnum = [NSCharacterSet alphanumericCharacterSet];
	NSMutableString *out = [NSMutableString stringWithCapacity:[stripped length]];
	for (NSUInteger i = 0; i < [stripped length]; i++) {
		unichar ch = [stripped characterAtIndex:i];
		if ([alnum characterIsMember:ch]) {
			[out appendFormat:@"%C", ch];
		}
	}
	return out;
}

+ (NSArray *)artistNamesFromString:(NSString *)value {
	if (![value isKindOfClass:[NSString class]] || [value length] == 0) {
		return @[];
	}
	NSCharacterSet *seps = [NSCharacterSet characterSetWithCharactersInString:@"/&、,，;；"];
	NSArray *parts = [value componentsSeparatedByCharactersInSet:seps];
	NSMutableArray *names = [NSMutableArray arrayWithCapacity:[parts count]];
	for (NSString *part in parts) {
		NSString *norm = [self normalizeString:part];
		if ([norm length] > 0) {
			[names addObject:norm];
		}
	}
	return names;
}

+ (NSSet *)versionMarkersInString:(NSString *)value {
	NSArray *markers = @[@"live", @"remix", @"伴奏", @"dj", @"cover", @"翻唱", @"instrumental", @"karaoke"];
	NSString *norm = [self normalizeString:value];
	NSMutableSet *found = [NSMutableSet set];
	for (NSString *m in markers) {
		if ([norm rangeOfString:m].location != NSNotFound) {
			[found addObject:m];
		}
	}
	return found;
}

+ (BOOL)matchesTrackName:(NSString *)name
				  artist:(NSString *)artist
			  durationMs:(NSInteger)durationMs
		  candidateTitle:(NSString *)candidateTitle
		 candidateArtist:(NSString *)candidateArtist
	 candidateDurationMs:(NSInteger)candidateDurationMs {
	if (durationMs <= 0 || candidateDurationMs <= 0) {
		return NO;
	}
	if (labs((long)(candidateDurationMs - durationMs)) > 5000) {
		return NO;
	}
	if (![[self normalizeString:candidateTitle] isEqualToString:[self normalizeString:name]]) {
		return NO;
	}
	if (![[self versionMarkersInString:name] isEqualToSet:[self versionMarkersInString:candidateTitle]]) {
		return NO;
	}
	NSString *firstArtist = @"";
	if ([artist length] > 0) {
		NSArray *parts = [artist componentsSeparatedByString:@"/"];
		firstArtist = [[parts objectAtIndex:0] stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	}
	NSString *expectedArtist = [self normalizeString:firstArtist];
	if ([expectedArtist length] == 0) {
		return NO;
	}
	return [[self artistNamesFromString:candidateArtist] containsObject:expectedArtist];
}

+ (NSString *)keywordForTrack:(KMTrack *)track {
	NSString *name = track.name ?: @"";
	NSString *firstArtist = @"";
	if ([track.artist length] > 0) {
		NSArray *parts = [track.artist componentsSeparatedByString:@"/"];
		firstArtist = [[parts objectAtIndex:0] stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	}
	NSString *combined = [NSString stringWithFormat:@"%@ %@", name, firstArtist];
	return [combined stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

+ (BOOL)isAllowedAudioURL:(NSString *)urlString format:(NSString *)format {
	if (![urlString isKindOfClass:[NSString class]] || [urlString length] == 0) {
		return NO;
	}
	NSString *fmt = [format lowercaseString];
	if ([fmt isEqualToString:@"flac"] || [fmt isEqualToString:@"ogg"] || [fmt isEqualToString:@"ape"]) {
		return NO;
	}
	NSString *path = [[urlString componentsSeparatedByString:@"?"] objectAtIndex:0];
	NSString *lowerPath = [path lowercaseString];
	if ([lowerPath hasSuffix:@".flac"] || [lowerPath hasSuffix:@".ogg"] || [lowerPath hasSuffix:@".opus"]) {
		return NO;
	}
	return YES;
}

+ (NSString *)guessMimeForURL:(NSString *)urlString format:(NSString *)format {
	NSString *lowerFmt = [format lowercaseString];
	if ([lowerFmt rangeOfString:@"m4a"].location != NSNotFound ||
		[lowerFmt rangeOfString:@"aac"].location != NSNotFound ||
		[lowerFmt rangeOfString:@"mp4"].location != NSNotFound) {
		return @"audio/mp4";
	}
	NSString *path = [[[urlString componentsSeparatedByString:@"?"] objectAtIndex:0] lowercaseString];
	if ([path hasSuffix:@".m4a"] || [path hasSuffix:@".aac"] || [path hasSuffix:@".mp4"]) {
		return @"audio/mp4";
	}
	return @"audio/mpeg";
}

+ (KMUnblockHTTP *)getURL:(NSString *)urlString
				  headers:(NSDictionary *)headers
			   completion:(void (^)(NSInteger status, NSData *data, NSError *error))completion {
	NSURL *url = [NSURL URLWithString:urlString];
	if (url == nil) {
		if (completion) {
			completion(0, nil, [NSError errorWithDomain:@"com.kumone.unblock" code:-1 userInfo:nil]);
		}
		return nil;
	}
	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
													   cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
												   timeoutInterval:kKMUnblockHTTPTimeout];
	[req setHTTPMethod:@"GET"];
	[req setValue:@"okhttp/3.10.0" forHTTPHeaderField:@"User-Agent"];
	for (NSString *k in headers) {
		[req setValue:[headers objectForKey:k] forHTTPHeaderField:k];
	}
	KMUnblockHTTP *http = [[KMUnblockHTTP alloc] init];
	http.data = [NSMutableData data];
	http.handler = completion;
	NSURLConnection *conn = [[NSURLConnection alloc] initWithRequest:req delegate:http startImmediately:NO];
	[conn setDelegateQueue:[self sharedQueue]];
	http.connection = conn;
	[conn start];
	return http;
}

+ (dispatch_queue_t)syncQueue {
	static dispatch_queue_t q = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		q = dispatch_queue_create("com.kumone.ios6.unblock.sync", NULL);
	});
	return q;
}

+ (void)resolveTrack:(KMTrack *)track
		  completion:(void (^)(KMUnblockedResult *result))completion {
	if (track == nil || track.trackId <= 0) {
		if (completion) {
			dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
		}
		return;
	}

	NSMutableArray *inFlight = [NSMutableArray array];
	__block BOOL settled = NO;
	__block NSInteger remaining = 3;
	dispatch_queue_t syncQueue = [self syncQueue];
	dispatch_source_t deadlineTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, syncQueue);
	dispatch_source_set_timer(deadlineTimer,
							  dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kKMUnblockTotalTimeout * NSEC_PER_SEC)),
							  DISPATCH_TIME_FOREVER,
							  (uint64_t)(0.1 * NSEC_PER_SEC));

	void (^finish)(KMUnblockedResult *) = ^(KMUnblockedResult *res) {
		dispatch_async(syncQueue, ^{
			if (settled) {
				return;
			}
			if (res != nil) {
				settled = YES;
				dispatch_source_cancel(deadlineTimer);
				NSArray *toCancel = [inFlight copy];
				[inFlight removeAllObjects];
				for (KMUnblockHTTP *req in toCancel) {
					[req cancel];
				}
				dispatch_async(dispatch_get_main_queue(), ^{
					@autoreleasepool {
						if (completion) completion(res);
					}
				});
				return;
			}
			remaining -= 1;
			if (remaining <= 0) {
				settled = YES;
				dispatch_source_cancel(deadlineTimer);
				[inFlight removeAllObjects];
				dispatch_async(dispatch_get_main_queue(), ^{
					@autoreleasepool {
						if (completion) completion(nil);
					}
				});
			}
		});
	};

	void (^trackReq)(KMUnblockHTTP *) = ^(KMUnblockHTTP *req) {
		if (req == nil) return;
		dispatch_async(syncQueue, ^{
			if (settled) {
				[req cancel];
			} else {
				[inFlight addObject:req];
			}
		});
	};

	// Overall 8 s deadline so a dead provider cannot stall playback; cancelled immediately once settled.
	dispatch_source_set_event_handler(deadlineTimer, ^{
		if (settled) {
			return;
		}
		settled = YES;
		dispatch_source_cancel(deadlineTimer);
		NSArray *toCancel = [inFlight copy];
		[inFlight removeAllObjects];
		for (KMUnblockHTTP *req in toCancel) {
			[req cancel];
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			@autoreleasepool {
				if (completion) completion(nil);
			}
		});
	});
	dispatch_resume(deadlineTimer);

	// 1. pyncmd (requests 128k MP3; avoids 320k/FLAC per v1.0 rule)
	NSString *pyncmdURL = [NSString stringWithFormat:
		@"https://music-api.gdstudio.xyz/api.php?types=url&source=netease&id=%lld&br=128",
		track.trackId];
	trackReq([self getURL:pyncmdURL headers:nil completion:^(NSInteger status, NSData *data, NSError *err) {
		if (err != nil || status < 200 || status >= 300 || data == nil) {
			finish(nil);
			return;
		}
		id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if (![obj isKindOfClass:[NSDictionary class]]) {
			finish(nil);
			return;
		}
		id brObj = [obj objectForKey:@"br"];
		NSInteger br = [brObj isKindOfClass:[NSNumber class]] ? [brObj integerValue] : 0;
		NSString *stream = [obj objectForKey:@"url"];
		if (br <= 0 || ![self isAllowedAudioURL:stream format:nil]) {
			finish(nil);
			return;
		}
		if ([stream hasPrefix:@"http://"]) {
			stream = [@"https://" stringByAppendingString:[stream substringFromIndex:7]];
		}
		KMUnblockedResult *res = [[KMUnblockedResult alloc] init];
		res.urlString = stream;
		res.source = @"pyncmd";
		res.mime = [self guessMimeForURL:stream format:nil];
		res.bitrate = br;
		finish(res);
	}]);

	// 2. Kuwo
	NSString *kwQuery = [KMDirectCrypto percentEscape:[self keywordForTrack:track]];
	NSString *kwSearch = [NSString stringWithFormat:
		@"https://search.kuwo.cn/r.s?&correct=1&vipver=1&stype=comprehensive"
		@"&encoding=utf8&rformat=json&mobi=1&show_copyright_off=1&searchapi=6&all=%@", kwQuery];
	trackReq([self getURL:kwSearch headers:nil completion:^(NSInteger status, NSData *data, NSError *err) {
		if (err != nil || status < 200 || status >= 300 || data == nil) {
			finish(nil);
			return;
		}
		id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		NSArray *content = [obj isKindOfClass:[NSDictionary class]] ? [obj objectForKey:@"content"] : nil;
		if (![content isKindOfClass:[NSArray class]] || [content count] < 2) {
			finish(nil);
			return;
		}
		id second = [content objectAtIndex:1];
		id musicPage = [second isKindOfClass:[NSDictionary class]] ? [second objectForKey:@"musicpage"] : nil;
		NSArray *songs = [musicPage isKindOfClass:[NSDictionary class]] ? [musicPage objectForKey:@"abslist"] : nil;
		if (![songs isKindOfClass:[NSArray class]]) {
			finish(nil);
			return;
		}
		NSString *rid = nil;
		NSUInteger limit = MIN([songs count], (NSUInteger)5);
		for (NSUInteger i = 0; i < limit; i++) {
			NSDictionary *item = [songs objectAtIndex:i];
			if (![item isKindOfClass:[NSDictionary class]]) continue;
			NSString *musicRid = [item objectForKey:@"MUSICRID"];
			NSString *title = [item objectForKey:@"SONGNAME"];
			NSString *candArtist = [item objectForKey:@"ARTIST"];
			id rawDur = [item objectForKey:@"DURATION"];
			if (![musicRid isKindOfClass:[NSString class]] ||
				![title isKindOfClass:[NSString class]] ||
				![candArtist isKindOfClass:[NSString class]]) {
				continue;
			}
			NSInteger candSec = [rawDur respondsToSelector:@selector(integerValue)] ? [rawDur integerValue] : 0;
			if (![self matchesTrackName:track.name
								 artist:track.artist
							 durationMs:track.durationMs
						 candidateTitle:title
						candidateArtist:candArtist
					candidateDurationMs:(candSec * 1000)]) {
				continue;
			}
			rid = [[musicRid componentsSeparatedByString:@"_"] lastObject];
			break;
		}
		if ([rid length] == 0) {
			finish(nil);
			return;
		}
		NSString *convert = [NSString stringWithFormat:
			@"https://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&response=url&rid=MUSIC_%@", rid];
		trackReq([self getURL:convert headers:nil completion:^(NSInteger cStatus, NSData *cData, NSError *cErr) {
			if (cErr != nil || cStatus < 200 || cStatus >= 300 || cData == nil) {
				finish(nil);
				return;
			}
			NSString *text = [[NSString alloc] initWithData:cData encoding:NSUTF8StringEncoding];
			NSRange r = [text rangeOfString:@"http"];
			if (r.location == NSNotFound) {
				finish(nil);
				return;
			}
			NSString *stream = [text substringFromIndex:r.location];
			NSCharacterSet *stop = [NSCharacterSet characterSetWithCharactersInString:@" \t\r\n$\""];
			NSRange cut = [stream rangeOfCharacterFromSet:stop];
			if (cut.location != NSNotFound) {
				stream = [stream substringToIndex:cut.location];
			}
			if ([stream rangeOfString:kKMKuwoPlaceholderPath].location != NSNotFound ||
				![self isAllowedAudioURL:stream format:@"mp3"]) {
				[[KMDiagnostics shared] log:@"unblock kuwo: rejected placeholder/invalid %@", stream];
				finish(nil);
				return;
			}
			(void)kKMKuwoPlaceholderBytes;
			KMUnblockedResult *res = [[KMUnblockedResult alloc] init];
			res.urlString = stream;
			res.source = @"kuwo";
			res.mime = @"audio/mpeg";
			res.bitrate = 128;
			finish(res);
		}]);
	}]);

	// 3. Kugou
	NSString *kgSearch = [NSString stringWithFormat:
		@"http://mobilecdn.kugou.com/api/v3/search/song?format=json&keyword=%@&page=1&pagesize=10", kwQuery];
	trackReq([self getURL:kgSearch headers:nil completion:^(NSInteger status, NSData *data, NSError *err) {
		if (err != nil || status < 200 || status >= 300 || data == nil) {
			finish(nil);
			return;
		}
		id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		id body = [obj isKindOfClass:[NSDictionary class]] ? [obj objectForKey:@"data"] : nil;
		NSArray *info = [body isKindOfClass:[NSDictionary class]] ? [body objectForKey:@"info"] : nil;
		if (![info isKindOfClass:[NSArray class]]) {
			finish(nil);
			return;
		}
		NSString *songHash = nil;
		NSString *albumId = @"0";
		NSUInteger limit = MIN([info count], (NSUInteger)5);
		for (NSUInteger i = 0; i < limit; i++) {
			NSDictionary *item = [info objectAtIndex:i];
			if (![item isKindOfClass:[NSDictionary class]]) continue;
			NSString *candHash = [item objectForKey:@"hash"];
			NSString *title = [item objectForKey:@"songname"];
			NSString *candArtist = [item objectForKey:@"singername"];
			id rawDur = [item objectForKey:@"duration"];
			if (![candHash isKindOfClass:[NSString class]] ||
				![title isKindOfClass:[NSString class]] ||
				![candArtist isKindOfClass:[NSString class]] ||
				![rawDur isKindOfClass:[NSNumber class]]) {
				continue;
			}
			NSInteger candSec = [rawDur integerValue];
			if (![self matchesTrackName:track.name
								 artist:track.artist
							 durationMs:track.durationMs
						 candidateTitle:title
						candidateArtist:candArtist
					candidateDurationMs:(candSec * 1000)]) {
				continue;
			}
			songHash = candHash;
			id rawAlbum = [item objectForKey:@"album_id"];
			albumId = [rawAlbum isKindOfClass:[NSString class]]
				? rawAlbum
				: [NSString stringWithFormat:@"%@", rawAlbum ?: @0];
			break;
		}
		if ([songHash length] == 0) {
			finish(nil);
			return;
		}
		NSString *key = [KMDirectCrypto md5HexOfString:
			[NSString stringWithFormat:@"%@kgcloudv2", songHash]];
		NSString *streamAPI = [NSString stringWithFormat:
			@"https://trackercdn.kugou.com/i/v2/?key=%@&hash=%@&appid=1005&pid=2&cmd=25&behavior=play&album_id=%@",
			key, songHash, albumId];
		trackReq([self getURL:streamAPI headers:nil completion:^(NSInteger sStatus, NSData *sData, NSError *sErr) {
			if (sErr != nil || sStatus < 200 || sStatus >= 300 || sData == nil) {
				finish(nil);
				return;
			}
			id sObj = [NSJSONSerialization JSONObjectWithData:sData options:0 error:NULL];
			NSArray *urls = [sObj isKindOfClass:[NSDictionary class]] ? [sObj objectForKey:@"url"] : nil;
			NSString *stream = ([urls isKindOfClass:[NSArray class]] && [urls count] > 0)
				? [urls objectAtIndex:0] : nil;
			if (![self isAllowedAudioURL:stream format:nil]) {
				finish(nil);
				return;
			}
			KMUnblockedResult *res = [[KMUnblockedResult alloc] init];
			res.urlString = stream;
			res.source = @"kugou";
			res.mime = [self guessMimeForURL:stream format:nil];
			res.bitrate = 128;
			finish(res);
		}]);
	}]);
}

@end
