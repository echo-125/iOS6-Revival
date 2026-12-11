#import "LMSourcePyNcmd.h"
#import "LMNetworkClient.h"
#import "LMUnblockAggregator.h"
#import "LMCrypto.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"

@implementation LMSourcePyNcmd

- (NSString *)sourceID { return @"pyncmd"; }
- (NSString *)displayName { return @"pyncmd"; }
- (BOOL)isEnabled {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.pyncmd.enabled"];
	return (v != nil) ? [d boolForKey:@"lumone.source.pyncmd.enabled"] : YES;
}
- (void)setIsEnabled:(BOOL)enabled {
	[[NSUserDefaults standardUserDefaults] setBool:enabled forKey:@"lumone.source.pyncmd.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)priority {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	id v = [d objectForKey:@"lumone.source.pyncmd.priority"];
	return (v != nil) ? [d integerForKey:@"lumone.source.pyncmd.priority"] : 10;
}
- (void)setPriority:(NSInteger)p {
	[[NSUserDefaults standardUserDefaults] setInteger:p forKey:@"lumone.source.pyncmd.priority"];
	[[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)resolveTrack:(LMTrack *)track completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSString *kw = [LMCrypto percentEscape:track.name ?: @""];
	NSString *search = [NSString stringWithFormat:
		@"https://music-api.gdstudio.xyz/api.php?types=search&source=netease&name=%@&count=5&pages=1",
		kw];
	[[LMNetworkClient controlClient] GETJSON:search headers:nil
		completion:^(id json, NSInteger status, NSError *error) {
			if (error != nil || ![json isKindOfClass:[NSArray class]] || [(NSArray *)json count] == 0) {
				if (completion) completion(nil, error);
				return;
			}
			NSDictionary *best = nil;
			for (NSDictionary *item in (NSArray *)json) {
				NSString *name = [item objectForKey:@"name"];
				NSString *artist = @"";
				id ar = [item objectForKey:@"artist"];
				if ([ar isKindOfClass:[NSArray class]] && [(NSArray *)ar count] > 0) {
					artist = [[(NSArray *)ar objectAtIndex:0] isKindOfClass:[NSString class]]
						? [(NSArray *)ar objectAtIndex:0] : @"";
				}
				NSInteger dur = [[item objectForKey:@"duration"] integerValue];
				if ([LMUnblockAggregator isAcceptableCandidate:name artist:artist
					duration:dur expected:track]) { best = item; break; }
			}
			NSString *songId = [best objectForKey:@"id"];
			if (songId == nil) { if (completion) completion(nil, error); return; }
			NSString *url = [NSString stringWithFormat:
				@"https://music-api.gdstudio.xyz/api.php?types=url&source=netease&id=%@&br=320", songId];
			[[LMNetworkClient controlClient] GETJSON:url headers:nil
				completion:^(id j2, NSInteger s2, NSError *e2) {
					NSString *stream = ([j2 isKindOfClass:[NSDictionary class]]) ? [j2 objectForKey:@"url"] : nil;
					if (![stream isKindOfClass:[NSString class]] || [stream length] == 0) {
						if (completion) completion(nil, e2);
						return;
					}
					LMPlaybackResource *res = [[LMPlaybackResource alloc] init];
					res.urlString = stream;
					res.mime = @"audio/mpeg";
					res.bitrate = 320;
					res.source = @"pyncmd";
					res.requiredHeaders = @{@"User-Agent": @"okhttp/3.10.0"};
					res.kind = LMResourceKindProxied;
					if (completion) completion(res, nil);
				}];
		}];
}

@end
