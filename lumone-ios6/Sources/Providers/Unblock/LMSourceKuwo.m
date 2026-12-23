#import "LMSourceKuwo.h"
#import "LMNetworkClient.h"
#import "LMUnblockAggregator.h"
#import "LMCrypto.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"

@implementation LMSourceKuwo

- (NSString *)sourceID { return @"kuwo"; }
- (NSString *)displayName { return @"酷我"; }
- (BOOL)isEnabled {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.kuwo.enabled"];
	return (v != nil) ? [d boolForKey:@"lumone.source.kuwo.enabled"] : YES;
}
- (void)setIsEnabled:(BOOL)e {
	[[NSUserDefaults standardUserDefaults] setBool:e forKey:@"lumone.source.kuwo.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)priority {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.kuwo.priority"];
	return (v != nil) ? [d integerForKey:@"lumone.source.kuwo.priority"] : 20;
}
- (void)setPriority:(NSInteger)p {
	[[NSUserDefaults standardUserDefaults] setInteger:p forKey:@"lumone.source.kuwo.priority"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

- (LNKTask *)resolveTrack:(LMTrack *)track completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSString *kw = [LMCrypto percentEscape:track.name ?: @""];
	NSString *search = [NSString stringWithFormat:
		@"http://search.kuwo.cn/r.s?all=%@&ft=music&itemset=web_2013&client=kt&pn=0&rn=10&rformat=json&encoding=utf8",
		kw];
	return [[LMNetworkClient controlClient] GETJSON:search headers:nil
		completion:^(id json, NSInteger status, NSError *error) {
			(void)status;
			NSArray *list = nil;
			if ([json isKindOfClass:[NSDictionary class]]) list = [json objectForKey:@"abslist"];
			if (error != nil || ![list isKindOfClass:[NSArray class]]) {
				if (completion) completion(nil, error);
				return;
			}
			NSString *rid = nil;
			for (id rawItem in list) {
				if (![rawItem isKindOfClass:[NSDictionary class]]) continue;
				NSDictionary *item = (NSDictionary *)rawItem;
				// Kuwo's JSON is untyped and carries NSNull for unknown fields.
				NSString *name = [item objectForKey:@"SONGNAME"];
				if (![name isKindOfClass:[NSString class]]) name = @"";
				NSString *artist = [item objectForKey:@"ARTIST"];
				if (![artist isKindOfClass:[NSString class]]) artist = @"";
				id durRaw = [item objectForKey:@"DURATION"];
				NSInteger dur = [durRaw respondsToSelector:@selector(integerValue)]
					? [durRaw integerValue] * 1000 : 0;
				if (dur == 11000) continue; // 11s placeholder
				if ([LMUnblockAggregator isAcceptableCandidate:name artist:artist
					duration:dur expected:track]) {
					id r = [item objectForKey:@"MUSICRID"];
					if ([r isKindOfClass:[NSString class]] && [r length] > 0) {
						rid = r;
						break;
					}
				}
			}
			if ([rid length] == 0) { if (completion) completion(nil, error); return; }
			NSString *ridNum = [rid stringByReplacingOccurrencesOfString:@"MUSIC_" withString:@""];
			NSString *url = [NSString stringWithFormat:
				@"http://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&response=url&rid=MUSIC_%@",
				ridNum];
			[[LMNetworkClient controlClient] GET:url headers:nil
				completion:^(LNKResponse *resp, NSData *data, NSError *e) {
					(void)resp;
					NSString *stream = ([data length] > 0)
						? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
					stream = [stream stringByTrimmingCharactersInSet:
						[NSCharacterSet whitespaceAndNewlineCharacterSet]];
					if ([stream length] == 0 ||
						[stream rangeOfString:@"http"].location != 0 ||
						[stream rangeOfString:@"/nf/resource/"].location != NSNotFound) {
						if (completion) completion(nil, e);
						return;
					}
					LMPlaybackResource *res = [[LMPlaybackResource alloc] init];
					res.urlString = stream;
					res.mime = @"audio/mpeg";
					res.bitrate = 128;
					res.source = @"kuwo";
					res.requiredHeaders = @{@"User-Agent": @"okhttp/3.10.0"};
					res.kind = LMResourceKindProxied;
					if (completion) completion(res, nil);
				}];
		}];
}

@end
