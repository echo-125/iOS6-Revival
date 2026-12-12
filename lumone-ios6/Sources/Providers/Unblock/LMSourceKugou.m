#import "LMSourceKugou.h"
#import "LMNetworkClient.h"
#import "LMUnblockAggregator.h"
#import "LMCrypto.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"

@implementation LMSourceKugou

- (NSString *)sourceID { return @"kugou"; }
- (NSString *)displayName { return @"酷狗"; }
- (BOOL)isEnabled {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.kugou.enabled"];
	return (v != nil) ? [d boolForKey:@"lumone.source.kugou.enabled"] : YES;
}
- (void)setIsEnabled:(BOOL)e {
	[[NSUserDefaults standardUserDefaults] setBool:e forKey:@"lumone.source.kugou.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)priority {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.kugou.priority"];
	return (v != nil) ? [d integerForKey:@"lumone.source.kugou.priority"] : 30;
}
- (void)setPriority:(NSInteger)p {
	[[NSUserDefaults standardUserDefaults] setInteger:p forKey:@"lumone.source.kugou.priority"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

- (LNKTask *)resolveTrack:(LMTrack *)track completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSString *kw = [LMCrypto percentEscape:track.name ?: @""];
	NSString *search = [NSString stringWithFormat:
		@"http://mobilecdn.kugou.com/api/v3/search/song?keyword=%@&page=1&pagesize=10", kw];
	return [[LMNetworkClient controlClient] GETJSON:search headers:nil
		completion:^(id json, NSInteger status, NSError *error) {
			(void)status;
			NSDictionary *data = [json isKindOfClass:[NSDictionary class]] ? [json objectForKey:@"data"] : nil;
			NSArray *info = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"info"] : nil;
			if (error != nil || ![info isKindOfClass:[NSArray class]]) {
				if (completion) completion(nil, error);
				return;
			}
			NSString *hash = nil;
			for (id rawItem in info) {
				if (![rawItem isKindOfClass:[NSDictionary class]]) continue;
				NSDictionary *item = (NSDictionary *)rawItem;
				// Every field is provider JSON and can be NSNull: passing NSNull
				// into -rangeOfString:/-integerValue crashes the resolver.
				NSString *name = [item objectForKey:@"songname"];
				if (![name isKindOfClass:[NSString class]]) name = @"";
				NSString *artist = [item objectForKey:@"singername"];
				if (![artist isKindOfClass:[NSString class]]) artist = @"";
				// Kugou reports duration in whole seconds; normalise to ms.
				id durRaw = [item objectForKey:@"duration"];
				NSInteger dur = [durRaw respondsToSelector:@selector(integerValue)]
					? [durRaw integerValue] * 1000 : 0;
				if ([LMUnblockAggregator isAcceptableCandidate:name artist:artist
					duration:dur expected:track]) {
					id h = [item objectForKey:@"hash"];
					if ([h isKindOfClass:[NSString class]] && [h length] > 0) {
						hash = h;
						break;
					}
				}
			}
			if ([hash length] == 0) { if (completion) completion(nil, error); return; }
			NSString *key = [LMCrypto md5HexOfString:[hash stringByAppendingString:@"kgcloud"]];
			NSString *url = [NSString stringWithFormat:
				@"http://trackercdn.kugou.com/i/?cmd=4&hash=%@&key=%@&pid=1&behavior=play", hash, key];
			[[LMNetworkClient controlClient] GETJSON:url headers:nil
				completion:^(id j2, NSInteger s2, NSError *e2) {
					(void)s2;
					NSArray *urls = ([j2 isKindOfClass:[NSDictionary class]]) ? [j2 objectForKey:@"url"] : nil;
					NSString *stream = ([urls isKindOfClass:[NSArray class]] && [urls count] > 0)
						? [urls objectAtIndex:0] : nil;
					if (![stream isKindOfClass:[NSString class]] || [stream length] == 0) {
						if (completion) completion(nil, e2);
						return;
					}
					LMPlaybackResource *res = [[LMPlaybackResource alloc] init];
					res.urlString = stream;
					res.mime = @"audio/mpeg";
					res.bitrate = 128;
					res.source = @"kugou";
					res.requiredHeaders = @{@"User-Agent": @"okhttp/3.10.0"};
					res.kind = LMResourceKindProxied;
					if (completion) completion(res, nil);
				}];
		}];
}

@end
