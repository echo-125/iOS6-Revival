#import "LMSourceMigu.h"
#import "LMNetworkClient.h"
#import "LMUnblockAggregator.h"
#import "LMCrypto.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"

static NSInteger LMMiguEstimatedDurationMs(NSDictionary *item) {
	NSArray *keys = @[@"rateFormats", @"newRateFormats"];
	for (NSString *k in keys) {
		NSArray *formats = [item objectForKey:k];
		if (![formats isKindOfClass:[NSArray class]]) continue;
		for (id f in formats) {
			if (![f isKindOfClass:[NSDictionary class]]) continue;
			NSString *type = [f objectForKey:@"formatType"];
			if (![type isKindOfClass:[NSString class]] || ![type isEqualToString:@"PQ"]) continue;
			id rawSize = [f objectForKey:@"size"];
			long long bytes = [rawSize respondsToSelector:@selector(longLongValue)]
				? [rawSize longLongValue] : 0;
			if (bytes > 0) {
				// PQ is 128 kbps MP3 (~16,000 bytes/sec).
				return (NSInteger)((bytes * 1000LL) / 16000LL);
			}
		}
	}
	return 0;
}

@implementation LMSourceMigu

- (NSString *)sourceID { return @"migu"; }
- (NSString *)displayName { return @"咪咕"; }
- (BOOL)isEnabled {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.migu.enabled"];
	return (v != nil) ? [d boolForKey:@"lumone.source.migu.enabled"] : YES;
}
- (void)setIsEnabled:(BOOL)e {
	[[NSUserDefaults standardUserDefaults] setBool:e forKey:@"lumone.source.migu.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)priority {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.migu.priority"];
	return (v != nil) ? [d integerForKey:@"lumone.source.migu.priority"] : 15;
}
- (void)setPriority:(NSInteger)p {
	[[NSUserDefaults standardUserDefaults] setInteger:p forKey:@"lumone.source.migu.priority"];
	[[NSUserDefaults standardUserDefaults] synchronize];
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
	NSString *sw = [LMCrypto percentEscape:
		@"{\"song\":1,\"album\":0,\"singer\":0,\"tagSong\":1,\"mvSong\":0,\"bestShow\":1}"];
	NSString *search = [NSString stringWithFormat:
		@"http://c.musicapp.migu.cn/v1.0/content/search_all.do?text=%@&pageNo=1&pageSize=10"
		@"&isCopyright=1&sort=1&searchSwitch=%@", kw, sw];
	NSDictionary *searchHeaders = @{
		@"Origin": @"https://h5.nf.migu.cn",
		@"Referer": @"https://h5.nf.migu.cn/",
		@"ua": @"Android_migu",
		@"version": @"6.8.8",
		@"channel": @"014021I",
		@"subchannel": @"014021I"
	};
	return [[LMNetworkClient controlClient] GETJSON:search headers:searchHeaders
		completion:^(id json, NSInteger status, NSError *error) {
			(void)status;
			id songData = [json isKindOfClass:[NSDictionary class]] ? [json objectForKey:@"songResultData"] : nil;
			NSArray *results = [songData isKindOfClass:[NSDictionary class]] ? [songData objectForKey:@"result"] : nil;
			if (error != nil || ![results isKindOfClass:[NSArray class]]) {
				if (completion) completion(nil, error);
				return;
			}
			NSString *songId = nil;
			NSUInteger limit = MIN([results count], (NSUInteger)10);
			for (NSUInteger i = 0; i < limit; i++) {
				id rawItem = [results objectAtIndex:i];
				if (![rawItem isKindOfClass:[NSDictionary class]]) continue;
				NSDictionary *item = (NSDictionary *)rawItem;
				NSString *title = [item objectForKey:@"name"];
				if (![title isKindOfClass:[NSString class]]) title = @"";
				NSArray *singers = [item objectForKey:@"singers"];
				NSMutableArray *names = [NSMutableArray array];
				if ([singers isKindOfClass:[NSArray class]]) {
					for (id s in singers) {
						if ([s isKindOfClass:[NSDictionary class]]) {
							NSString *n = [s objectForKey:@"name"];
							if ([n isKindOfClass:[NSString class]] && [n length] > 0) {
								[names addObject:n];
							}
						}
					}
				}
				NSString *artist = [names componentsJoinedByString:@"/"];
				NSInteger estDur = LMMiguEstimatedDurationMs(item);
				// Require estimated duration within +/-12 s of expected when known
				// so alternate edits/remixes are rejected.
				if (track.durationMs > 0) {
					if (estDur <= 0) continue;
					NSInteger diff = estDur - track.durationMs;
					if (diff < 0) diff = -diff;
					if (diff > 12000) continue;
				}
				// Reuse aggregator title/artist matching with matched duration.
				NSInteger matchDur = (estDur > 0 && track.durationMs > 0) ? track.durationMs : estDur;
				if ([LMUnblockAggregator isAcceptableCandidate:title artist:artist
					duration:matchDur expected:track]) {
					id rawId = [item objectForKey:@"id"];
					NSString *cid = [rawId isKindOfClass:[NSString class]]
						? rawId
						: ([rawId respondsToSelector:@selector(stringValue)] ? [rawId stringValue] : nil);
					if ([cid length] > 0) {
						songId = cid;
						break;
					}
				}
			}
			if ([songId length] == 0) {
				if (completion) completion(nil, error);
				return;
			}
			NSString *listenURL = [NSString stringWithFormat:
				@"http://app.c.nf.migu.cn/MIGUM2.0/strategy/listen-url/v2.4?netType=01&resourceType=E&songId=%@&toneFlag=PQ",
				[LMCrypto percentEscape:songId]];
			NSDictionary *listenHeaders = @{
				@"channel": @"014000D",
				@"token": @"",
				@"aversionid": @""
			};
			[[LMNetworkClient controlClient] GETJSON:listenURL headers:listenHeaders
				completion:^(id j2, NSInteger s2, NSError *e2) {
					(void)s2;
					id d2 = [j2 isKindOfClass:[NSDictionary class]] ? [j2 objectForKey:@"data"] : nil;
					NSString *stream = [d2 isKindOfClass:[NSDictionary class]] ? [d2 objectForKey:@"url"] : nil;
					if (![stream isKindOfClass:[NSString class]] ||
						[stream length] == 0 ||
						[stream rangeOfString:@"/nf/resource/"].location != NSNotFound) {
						if (completion) completion(nil, e2);
						return;
					}
					if ([stream hasPrefix:@"https://"]) {
						stream = [@"http://" stringByAppendingString:[stream substringFromIndex:8]];
					}
					LMPlaybackResource *res = [[LMPlaybackResource alloc] init];
					res.urlString = stream;
					res.mime = @"audio/mpeg";
					res.bitrate = 128;
					res.source = @"migu";
					res.requiredHeaders = @{@"User-Agent": @"okhttp/3.10.0"};
					res.kind = LMResourceKindProxied;
					if (completion) completion(res, nil);
				}];
		}];
}

@end
