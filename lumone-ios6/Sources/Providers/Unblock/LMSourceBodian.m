#import "LMSourceBodian.h"
#import "LMNetworkClient.h"
#import "LMUnblockAggregator.h"
#import "LMCrypto.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"
#include <stdlib.h>

static NSString *const kLMBodianAdURL =
	@"http://bd-api.kuwo.cn/api/service/advert/watch?uid=-1&token=&timestamp=1724306124436&sign=15a676d66285117ad714e8c8371691da";
static NSString *const kLMBodianAudioPath = @"/api/play/music/v2/audioUrl";
static NSString *const kLMBodianQimei36 = @"1e9970cbcdc20a031dee9f37100017e1840e";

static int lm_bodian_cmp_char(const void *a, const void *b) {
	unsigned char ca = *(const unsigned char *)a;
	unsigned char cb = *(const unsigned char *)b;
	return (int)ca - (int)cb;
}

static NSString *LMBodianDeviceId(void) {
	static NSString *devId = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		unsigned long long hi = (unsigned long long)arc4random();
		unsigned long long lo = (unsigned long long)arc4random();
		unsigned long long val = ((hi << 32) | lo) % 90000000000ULL + 10000000000ULL;
		devId = [[NSString alloc] initWithFormat:@"%llu", val];
	});
	return devId;
}

static NSTimeInterval LMBodianAdExpireSlot(BOOL write, NSTimeInterval value) {
	static NSTimeInterval sExpireAt = 0;
	if (write) {
		sExpireAt = value;
	}
	return sExpireAt;
}

static NSDictionary *LMBodianHeaders(NSString *contentType) {
	NSMutableDictionary *headers = [NSMutableDictionary dictionaryWithObjectsAndKeys:
		@"Dart/2.19 (dart:io)", @"User-Agent",
		@"ar", @"plat",
		@"aliopen", @"channel",
		LMBodianDeviceId(), @"devid",
		@"3.9.0", @"ver",
		@"bd-api.kuwo.cn", @"Host",
		@"1.0.1.114", @"X-Forwarded-For",
		nil];
	if ([contentType length] > 0) {
		[headers setObject:contentType forKey:@"Content-Type"];
		[headers setObject:kLMBodianQimei36 forKey:@"qimei36"];
	}
	return headers;
}

static NSString *LMBodianSignedAudioURL(NSString *rid) {
	long long timestampMs = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
	NSString *query = [NSString stringWithFormat:@"&br=128kmp3&musicId=%@&timestamp=%lld", rid, timestampMs];
	NSUInteger len = [query length];
	unsigned char *buf = (unsigned char *)malloc(len + 1);
	if (buf == NULL) return nil;
	size_t n = 0;
	for (NSUInteger i = 0; i < len; i++) {
		unichar ch = [query characterAtIndex:i];
		if ((ch >= '0' && ch <= '9') ||
			(ch >= 'A' && ch <= 'Z') ||
			(ch >= 'a' && ch <= 'z')) {
			buf[n++] = (unsigned char)ch;
		}
	}
	qsort(buf, n, sizeof(unsigned char), lm_bodian_cmp_char);
	buf[n] = '\0';
	NSString *sorted = [[NSString alloc] initWithBytes:buf length:n encoding:NSASCIIStringEncoding];
	free(buf);
	NSString *signInput = [NSString stringWithFormat:@"kuwotest%@%@", sorted ?: @"", kLMBodianAudioPath];
	NSString *sign = [LMCrypto md5HexOfString:signInput];
	return [NSString stringWithFormat:@"http://bd-api.kuwo.cn%@?%@&sign=%@",
		kLMBodianAudioPath, query, sign];
}

@implementation LMSourceBodian

- (NSString *)sourceID { return @"bodian"; }
- (NSString *)displayName { return @"波点"; }
- (BOOL)isEnabled {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.bodian.enabled"];
	return (v != nil) ? [d boolForKey:@"lumone.source.bodian.enabled"] : YES;
}
- (void)setIsEnabled:(BOOL)e {
	[[NSUserDefaults standardUserDefaults] setBool:e forKey:@"lumone.source.bodian.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)priority {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.bodian.priority"];
	return (v != nil) ? [d integerForKey:@"lumone.source.bodian.priority"] : 5;
}
- (void)setPriority:(NSInteger)p {
	[[NSUserDefaults standardUserDefaults] setInteger:p forKey:@"lumone.source.bodian.priority"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)fetchAudioForRid:(NSString *)rid
			  allowRetry:(BOOL)allowRetry
			  completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSString *audioURL = LMBodianSignedAudioURL(rid);
	if ([audioURL length] == 0) {
		if (completion) completion(nil, nil);
		return;
	}
	[[LMNetworkClient controlClient] GETJSON:audioURL
									 headers:LMBodianHeaders(nil)
								  completion:^(id json, NSInteger status, NSError *error) {
		(void)status;
		if (error != nil || ![json isKindOfClass:[NSDictionary class]]) {
			if (completion) completion(nil, error);
			return;
		}
		id codeObj = [json objectForKey:@"code"];
		NSInteger code = [codeObj respondsToSelector:@selector(integerValue)] ? [codeObj integerValue] : -1;
		if (code == 20018 && allowRetry) {
			@synchronized([LMSourceBodian class]) {
				LMBodianAdExpireSlot(YES, 0);
			}
			[self ensureAdFreeAndFetchRid:rid allowRetry:NO completion:completion];
			return;
		}
		NSDictionary *data = [json objectForKey:@"data"];
		NSString *stream = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"audioUrl"] : nil;
		if (code != 200 ||
			![stream isKindOfClass:[NSString class]] ||
			[stream length] == 0 ||
			[stream rangeOfString:@"/nf/resource/"].location != NSNotFound) {
			if (completion) completion(nil, error);
			return;
		}
		LMPlaybackResource *res = [[LMPlaybackResource alloc] init];
		res.urlString = stream;
		res.mime = @"audio/mpeg";
		id brObj = [data objectForKey:@"bitrate"];
		res.bitrate = [brObj respondsToSelector:@selector(integerValue)] ? [brObj integerValue] : 128;
		if (res.bitrate <= 0) res.bitrate = 128;
		res.source = @"bodian";
		res.requiredHeaders = @{@"User-Agent": @"okhttp/3.10.0"};
		res.kind = LMResourceKindProxied;
		if (completion) completion(res, nil);
	}];
}

- (void)ensureAdFreeAndFetchRid:(NSString *)rid
					 allowRetry:(BOOL)allowRetry
					 completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	NSTimeInterval expireAt = 0;
	@synchronized([LMSourceBodian class]) {
		expireAt = LMBodianAdExpireSlot(NO, 0);
	}
	if (now < expireAt - 60.0) {
		[self fetchAudioForRid:rid allowRetry:allowRetry completion:completion];
		return;
	}
	// Use exact literal JSON key order matching the fixed advert/watch signature.
	NSData *body = [@"{\"type\":5,\"subType\":5,\"musicId\":0,\"adToken\":\"\"}"
		dataUsingEncoding:NSUTF8StringEncoding];
	[[LMNetworkClient controlClient] POSTJSON:kLMBodianAdURL
										 body:body
									  headers:LMBodianHeaders(@"application/json; charset=utf-8")
								   completion:^(id json, NSInteger status, NSError *error) {
		(void)status;
		if (error == nil && [json isKindOfClass:[NSDictionary class]]) {
			id codeObj = [json objectForKey:@"code"];
			NSInteger code = [codeObj respondsToSelector:@selector(integerValue)] ? [codeObj integerValue] : -1;
			if (code == 200) {
				NSDictionary *data = [json objectForKey:@"data"];
				id expObj = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"expireTime"] : nil;
				NSTimeInterval ttl = [expObj respondsToSelector:@selector(doubleValue)]
					? [expObj doubleValue] : 1200.0;
				if (ttl < 300.0) ttl = 300.0;
				if (ttl > 1800.0) ttl = 1800.0;
				@synchronized([LMSourceBodian class]) {
					LMBodianAdExpireSlot(YES, [[NSDate date] timeIntervalSince1970] + ttl);
				}
			}
		}
		[self fetchAudioForRid:rid allowRetry:NO completion:completion];
	}];
}

- (LNKTask *)resolveTrack:(LMTrack *)track completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSString *firstArtist = @"";
	if ([track.artist length] > 0) {
		firstArtist = [[[track.artist componentsSeparatedByString:@"/"] objectAtIndex:0]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	}
	NSString *keyword = [NSString stringWithFormat:@"%@ %@",
		track.name ?: @"", firstArtist];
	NSString *kw = [LMCrypto percentEscape:[keyword stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]]];
	NSString *search = [NSString stringWithFormat:
		@"http://search.kuwo.cn/r.s?&correct=1&vipver=1&stype=comprehensive"
		@"&encoding=utf8&rformat=json&mobi=1&show_copyright_off=1&searchapi=6&all=%@", kw];
	return [[LMNetworkClient controlClient] GETJSON:search headers:@{@"User-Agent": @"okhttp/3.10.0"}
		completion:^(id json, NSInteger status, NSError *error) {
			(void)status;
			NSArray *content = [json isKindOfClass:[NSDictionary class]] ? [json objectForKey:@"content"] : nil;
			NSArray *list = nil;
			if ([content isKindOfClass:[NSArray class]] && [content count] >= 2) {
				id second = [content objectAtIndex:1];
				id musicPage = [second isKindOfClass:[NSDictionary class]] ? [second objectForKey:@"musicpage"] : nil;
				if ([musicPage isKindOfClass:[NSDictionary class]]) {
					list = [musicPage objectForKey:@"abslist"];
				}
			}
			if (error != nil || ![list isKindOfClass:[NSArray class]]) {
				if (completion) completion(nil, error);
				return;
			}
			NSString *rid = nil;
			NSUInteger limit = MIN([list count], (NSUInteger)5);
			for (NSUInteger i = 0; i < limit; i++) {
				id rawItem = [list objectAtIndex:i];
				if (![rawItem isKindOfClass:[NSDictionary class]]) continue;
				NSDictionary *item = (NSDictionary *)rawItem;
				NSString *name = [item objectForKey:@"SONGNAME"];
				if (![name isKindOfClass:[NSString class]]) name = @"";
				NSString *artist = [item objectForKey:@"ARTIST"];
				if (![artist isKindOfClass:[NSString class]]) artist = @"";
				id durRaw = [item objectForKey:@"DURATION"];
				NSInteger dur = [durRaw respondsToSelector:@selector(integerValue)]
					? [durRaw integerValue] * 1000 : 0;
				if ([LMUnblockAggregator isAcceptableCandidate:name artist:artist
					duration:dur expected:track]) {
					id r = [item objectForKey:@"MUSICRID"];
					if ([r isKindOfClass:[NSString class]] && [r length] > 0) {
						rid = [[r componentsSeparatedByString:@"_"] lastObject];
						break;
					}
				}
			}
			if ([rid length] == 0) {
				if (completion) completion(nil, error);
				return;
			}
			[self ensureAdFreeAndFetchRid:rid allowRetry:YES completion:completion];
		}];
}

@end
