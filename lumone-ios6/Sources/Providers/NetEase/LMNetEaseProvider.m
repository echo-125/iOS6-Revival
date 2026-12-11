#import "LMNetEaseProvider.h"
#import "LMNetworkClient.h"
#import "LegacyNetworkKit.h"
#import "LMCrypto.h"
#import "LMSessionStore.h"
#import "LMDiagnostics.h"
#import "LMPlaylist.h"
#import "LMTrack.h"
#import "LMPlaybackResource.h"
#import "LMDefines.h"

NSString *const LMProviderErrorDomain = @"com.lumone.ios6.provider";

static const NSTimeInterval kLMMetadataTimeout = 25.0;
static const NSTimeInterval kLMPlaylistTimeout = 30.0;
static const NSTimeInterval kLMResolveTimeout = 25.0;

@implementation LMNetEaseProvider

+ (instancetype)shared {
	static LMNetEaseProvider *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMNetEaseProvider alloc] init];
	});
	return shared;
}

- (NSString *)providerIdentifier {
	return @"netease";
}

- (BOOL)isLoggedIn {
	return [[LMSessionStore shared] loggedIn];
}

- (NSError *)errorWithCode:(LMProviderErrorCode)code
                   message:(NSString *)message
                underlying:(NSError *)underlying {
	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	info[NSLocalizedDescriptionKey] = (message ?: @"provider error");
	if (underlying != nil) {
		info[NSUnderlyingErrorKey] = underlying;
	}
	return [NSError errorWithDomain:LMProviderErrorDomain code:code userInfo:info];
}

#pragma mark - core eapi transport

- (LNKTask *)postEAPI:(NSString *)path
              payload:(NSDictionary *)payload
       absorbCookies:(BOOL)absorbCookies
              timeout:(NSTimeInterval)timeout
           completion:(LMProviderJSONCompletion)completion {
	return [self postEAPI:path payload:payload absorbCookies:absorbCookies
		 passthroughCodes:nil timeout:timeout completion:completion];
}

- (LNKTask *)postEAPI:(NSString *)path
              payload:(NSDictionary *)payload
       absorbCookies:(BOOL)absorbCookies
     passthroughCodes:(NSSet *)passthroughCodes
              timeout:(NSTimeInterval)timeout
           completion:(LMProviderJSONCompletion)completion {
	(void)timeout;
	LMSessionStore *store = [LMSessionStore shared];
	NSDictionary *cookies = [store cookiesSnapshot];
	NSDictionary *eapiHeader = [LMCrypto eapiHeaderWithDeviceId:store.deviceId cookies:cookies];

	NSMutableDictionary *body = [NSMutableDictionary dictionaryWithDictionary:(payload ?: @{})];
	[body setObject:eapiHeader forKey:@"header"];
	[body setObject:@(NO) forKey:@"e_r"];

	NSString *apiPath = [@"/api" stringByAppendingString:path];
	NSString *params = [LMCrypto eapiEncryptWithAPIPath:apiPath payload:body];
	if (params == nil) {
		if (completion) {
			completion(nil, [self errorWithCode:LMProviderErrorParse message:@"eapi 加密失败" underlying:nil]);
		}
		return nil;
	}

	NSString *form = [LMCrypto encodeForm:@{@"params": params}];
	NSData *formData = [form dataUsingEncoding:NSUTF8StringEncoding];
	NSString *urlString = [NSString stringWithFormat:@"https://%@/eapi%@",
		[LMCrypto interfaceHost], path];
	NSURL *url = [NSURL URLWithString:urlString];

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"Accept"] = @"*/*";
	headers[@"User-Agent"] = [LMCrypto eapiUserAgent];
	headers[@"Referer"] = [NSString stringWithFormat:@"https://%@", [LMCrypto webHost]];
	headers[@"Content-Type"] = @"application/x-www-form-urlencoded";
	NSString *cookieHeader = [store cookieHeaderWithExtra:eapiHeader];
	if ([cookieHeader length] > 0) {
		headers[@"Cookie"] = cookieHeader;
	}

	__weak LMNetEaseProvider *weakSelf = self;
	return [[LMNetworkClient controlClient] POST:urlString
		body:formData
		headers:headers
		completion:^(LNKResponse *resp, NSData *data, NSError *e) {
			LMNetEaseProvider *self_ = weakSelf;
			if (self_ == nil) {
				return;
			}
			if (absorbCookies && resp != nil && [resp.setCookieHeaders count] > 0) {
				[store absorbSetCookieValues:resp.setCookieHeaders forURL:url];
			}
			if (e != nil) {
				NSString *msg = [e localizedDescription] ?: @"network error";
				if (completion) {
					completion(nil, [self_ errorWithCode:LMProviderErrorNetwork message:msg underlying:e]);
				}
				return;
			}
			NSInteger status = resp ? resp.statusCode : 0;
			if (status == 401 || status == 403) {
				if (completion) {
					completion(nil, [self_ errorWithCode:LMProviderErrorAuth
						message:[NSString stringWithFormat:@"HTTP %ld", (long)status] underlying:nil]);
				}
				return;
			}
			if (status < 200 || status >= 300) {
				if (completion) {
					completion(nil, [self_ errorWithCode:LMProviderErrorBusiness
						message:[NSString stringWithFormat:@"HTTP %ld", (long)status] underlying:nil]);
				}
				return;
			}
			id obj = ([data length] > 0)
				? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
			if (![obj isKindOfClass:[NSDictionary class]]) {
				if (completion) {
					completion(nil, [self_ errorWithCode:LMProviderErrorParse message:@"响应解析失败" underlying:nil]);
				}
				return;
			}
			NSDictionary *dict = (NSDictionary *)obj;
			id rawCode = [dict objectForKey:@"code"];
			if ([rawCode isKindOfClass:[NSNumber class]]) {
				NSInteger bizCode = [rawCode integerValue];
				if (bizCode != 200 && ![passthroughCodes containsObject:@(bizCode)]) {
					if (bizCode == 301) {
						if ([store loggedIn]) {
							[store markSessionExpired];
						}
						if (completion) {
							completion(nil, [self_ errorWithCode:LMProviderErrorNeedsLogin
								message:@"需要登录" underlying:nil]);
						}
						return;
					}
					NSString *msg = [dict objectForKey:@"message"];
					if (![msg isKindOfClass:[NSString class]] || [msg length] == 0) {
						msg = [dict objectForKey:@"msg"];
					}
					if (![msg isKindOfClass:[NSString class]] || [msg length] == 0) {
						msg = [NSString stringWithFormat:@"接口错误 (%ld)", (long)bizCode];
					}
					if (completion) {
						completion(nil, [self_ errorWithCode:LMProviderErrorBusiness message:msg underlying:nil]);
					}
					return;
				}
			}
			if (completion) {
				completion(dict, nil);
			}
		}];
}

#pragma mark - helpers

- (NSArray *)tracksFromArray:(id)array {
	if (![array isKindOfClass:[NSArray class]]) {
		return @[];
	}
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[(NSArray *)array count]];
	for (id item in (NSArray *)array) {
		if (![item isKindOfClass:[NSDictionary class]]) {
			continue;
		}
		LMTrack *track = [LMTrack trackWithUpstreamDictionary:item];
		if (track != nil) {
			[out addObject:track];
		}
	}
	return out;
}

- (NSArray *)playlistsFromArray:(id)array {
	if (![array isKindOfClass:[NSArray class]]) {
		return @[];
	}
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[(NSArray *)array count]];
	for (id item in (NSArray *)array) {
		LMPlaylist *playlist = [LMPlaylist playlistWithUpstreamDictionary:item];
		if (playlist != nil) {
			[out addObject:playlist];
		}
	}
	return out;
}

#pragma mark - account

- (void)fetchAccountWithCompletion:(LMProviderJSONCompletion)completion {
	[self postEAPI:@"/nuser/account/get" payload:@{} absorbCookies:YES timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			[[LMSessionStore shared] clearSessionExpired];
			id profile = [json objectForKey:@"profile"];
			if ([profile isKindOfClass:[NSDictionary class]]) {
				[[LMSessionStore shared] setProfileDictionary:profile];
			}
			if (completion) completion(json, nil);
		}];
}

- (void)logout {
	[self postEAPI:@"/logout" payload:@{} absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			[[LMSessionStore shared] clearAuthentication];
		}];
}

#pragma mark - library

- (void)fetchPlaylistsWithOffset:(NSInteger)offset
                           limit:(NSInteger)limit
                      completion:(LMProviderPlaylistsPageCompletion)completion {
	NSInteger uid = [[[LMSessionStore shared] uid] integerValue];
	NSDictionary *payload = @{
		@"uid": @(uid),
		@"limit": @(limit),
		@"offset": @(offset),
		@"includeVideo": @YES,
	};
	[self postEAPI:@"/user/playlist" payload:payload absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, error);
				return;
			}
			NSArray *playlists = [self playlistsFromArray:[json objectForKey:@"playlist"]];
			BOOL hasMore = ([playlists count] >= (NSUInteger)limit);
			if (completion) completion(playlists, hasMore, nil);
		}];
}

- (void)fetchPlaylistTracks:(NSString *)playlistId completion:(LMProviderTracksCompletion)completion {
	long long pid = [playlistId longLongValue];
	NSDictionary *payload = @{@"id": @(pid), @"n": @100000, @"s": @8};
	[self postEAPI:@"/v6/playlist/detail" payload:payload absorbCookies:NO timeout:kLMPlaylistTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			id playlist = [json objectForKey:@"playlist"];
			id tracks = nil;
			if ([playlist isKindOfClass:[NSDictionary class]]) {
				tracks = [playlist objectForKey:@"tracks"];
			}
			if (completion) completion([self tracksFromArray:tracks], nil);
		}];
}

- (void)fetchDailyRecommendWithCompletion:(LMProviderTracksCompletion)completion {
	[self postEAPI:@"/v3/discovery/recommend/songs" payload:@{} absorbCookies:NO timeout:kLMPlaylistTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			id data = [json objectForKey:@"data"];
			id songs = nil;
			if ([data isKindOfClass:[NSDictionary class]]) {
				songs = [data objectForKey:@"dailySongs"];
			}
			if (completion) completion([self tracksFromArray:songs], nil);
		}];
}

- (void)fetchPersonalFMWithCompletion:(LMProviderTracksCompletion)completion {
	[self postEAPI:@"/v1/radio/get" payload:@{} absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			if (completion) completion([self tracksFromArray:[json objectForKey:@"data"]], nil);
		}];
}

- (void)fetchIntelligenceTracksWithSeedId:(long long)seedId
                                playlistId:(long long)playlistId
                                completion:(LMProviderTracksCompletion)completion {
	NSDictionary *payload = @{
		@"songId": @(seedId),
		@"type": @"fromPlayOne",
		@"playlistId": @(playlistId),
		@"startMusicId": @(seedId),
		@"count": @1,
	};
	[self postEAPI:@"/playmode/intelligence/list" payload:payload absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			if (completion) completion([self tracksFromArray:[json objectForKey:@"data"]], nil);
		}];
}

- (void)fetchCloudTracksWithOffset:(NSInteger)offset
                             limit:(NSInteger)limit
                        completion:(LMProviderCloudCompletion)completion {
	NSDictionary *payload = @{@"limit": @(limit), @"offset": @(offset)};
	[self postEAPI:@"/v1/cloud/get" payload:payload absorbCookies:NO timeout:kLMPlaylistTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, 0, error);
				return;
			}
			NSArray *tracks = [self tracksFromArray:[json objectForKey:@"data"]];
			NSInteger total = [[json objectForKey:@"count"] integerValue];
			BOOL hasMore = ([tracks count] >= (NSUInteger)limit);
			if (completion) completion(tracks, hasMore, total, nil);
		}];
}

- (void)fetchArtistHotTracks:(long long)artistId completion:(LMProviderTracksCompletion)completion {
	NSString *path = [NSString stringWithFormat:@"/v1/artist/%lld", artistId];
	[self postEAPI:path payload:@{} absorbCookies:NO timeout:kLMPlaylistTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			if (completion) completion([self tracksFromArray:[json objectForKey:@"hotSongs"]], nil);
		}];
}

- (void)fetchAlbumTracks:(long long)albumId completion:(LMProviderTracksCompletion)completion {
	NSString *path = [NSString stringWithFormat:@"/v1/album/%lld", albumId];
	[self postEAPI:path payload:@{} absorbCookies:NO timeout:kLMPlaylistTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			if (completion) completion([self tracksFromArray:[json objectForKey:@"songs"]], nil);
		}];
}

- (void)fetchLikedTrackIDsWithCompletion:(void (^)(NSSet *likedIds, NSError *error))completion {
	NSInteger uid = [[[LMSessionStore shared] uid] integerValue];
	[self postEAPI:@"/song/like/get" payload:@{@"uid": @(uid)} absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			id ids = [json objectForKey:@"ids"];
			NSMutableSet *set = [NSMutableSet set];
			if ([ids isKindOfClass:[NSArray class]]) {
				for (id raw in ids) {
					if ([raw respondsToSelector:@selector(longLongValue)]) {
						[set addObject:@([raw longLongValue])];
					}
				}
			}
			if (completion) completion([set copy], nil);
		}];
}

- (void)setTrackId:(long long)trackId liked:(BOOL)liked completion:(void (^)(NSError *error))completion {
	NSDictionary *payload = @{
		@"alg": @"itembased",
		@"trackId": [NSString stringWithFormat:@"%lld", trackId],
		@"like": liked ? @"true" : @"false",
		@"time": @"3",
	};
	[self postEAPI:@"/radio/like" payload:payload absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (completion) completion(error);
		}];
}

#pragma mark - search

- (void)searchWithKeywords:(NSString *)keywords
                      type:(LMSearchType)type
                     limit:(NSInteger)limit
                    offset:(NSInteger)offset
                completion:(LMProviderSearchCompletion)completion {
	NSDictionary *payload = @{
		@"s": (keywords ?: @""),
		@"type": @(type),
		@"limit": @(limit),
		@"offset": @(offset),
		@"total": @YES,
	};
	[self postEAPI:@"/cloudsearch/pc" payload:payload absorbCookies:NO timeout:kLMPlaylistTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, NO, error);
				return;
			}
			id result = [json objectForKey:@"result"];
			NSArray *items = @[];
			NSInteger total = 0;
			if ([result isKindOfClass:[NSDictionary class]]) {
				if (type == LMSearchTypeSong) {
					items = [self tracksFromArray:[result objectForKey:@"songs"]];
					total = [[result objectForKey:@"songCount"] integerValue];
				} else if (type == LMSearchTypePlaylist) {
					items = [self playlistsFromArray:[result objectForKey:@"playlists"]];
					total = [[result objectForKey:@"playlistCount"] integerValue];
				} else if (type == LMSearchTypeAlbum) {
					NSArray *raw = [result objectForKey:@"albums"];
					items = [raw isKindOfClass:[NSArray class]] ? raw : @[];
					total = [[result objectForKey:@"albumCount"] integerValue];
				} else {
					NSArray *raw = [result objectForKey:@"artists"];
					items = [raw isKindOfClass:[NSArray class]] ? raw : @[];
					total = [[result objectForKey:@"artistCount"] integerValue];
				}
			}
			BOOL hasMore = ((NSInteger)[items count] + offset) < total;
			if (completion) completion(items, hasMore, nil);
		}];
}

- (void)fetchLyricJSONForTrackId:(long long)trackId completion:(LMProviderJSONCompletion)completion {
	NSDictionary *payload = @{
		@"id": @(trackId),
		@"cp": @NO,
		@"lv": @0, @"kv": @0, @"tv": @0, @"rv": @0,
		@"yv": @0, @"ytv": @0, @"yrv": @0,
	};
	[self postEAPI:@"/song/lyric/v1" payload:payload absorbCookies:NO timeout:kLMMetadataTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error == nil) {
				if (completion) completion(json, nil);
				return;
			}
			// Downgrade path: legacy /song/lyric.
			[self postEAPI:@"/song/lyric"
				payload:@{@"id": @(trackId), @"lv": @(-1), @"kv": @(-1), @"tv": @(-1), @"rv": @(-1)}
				absorbCookies:NO
				timeout:kLMMetadataTimeout
				completion:completion];
		}];
}

#pragma mark - playback / images

- (void)resolvePlaybackResourceForTrack:(LMTrack *)track completion:(LMProviderResourceCompletion)completion {
	if (track == nil || track.trackId <= 0) {
		if (completion) {
			completion(nil, [self errorWithCode:LMProviderErrorParse message:@"无效曲目" underlying:nil]);
		}
		return;
	}
	NSString *idsStr = [NSString stringWithFormat:@"[%lld]", track.trackId];
	NSDictionary *payload = @{@"ids": idsStr, @"br": @128000};
	[self postEAPI:@"/song/enhance/player/url" payload:payload absorbCookies:NO timeout:kLMResolveTimeout
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, error);
				return;
			}
			NSArray *data = [json objectForKey:@"data"];
			NSDictionary *item = nil;
			if ([data isKindOfClass:[NSArray class]] && [data count] > 0 &&
				[[data objectAtIndex:0] isKindOfClass:[NSDictionary class]]) {
				item = [data objectAtIndex:0];
			}
			NSString *url = [item objectForKey:@"url"];
			if (![url isKindOfClass:[NSString class]] || [url length] == 0) {
				if (completion) {
					completion(nil, [self errorWithCode:LMProviderErrorBusiness
						message:@"该曲目无可播放地址（版权/会员限制）" underlying:nil]);
				}
				return;
			}
			LMPlaybackResource *resource = [[LMPlaybackResource alloc] init];
			resource.urlString = url;
			id type = [item objectForKey:@"type"];
			BOOL isM4A = [type isKindOfClass:[NSString class]] &&
				[(NSString *)type rangeOfString:@"m4a" options:NSCaseInsensitiveSearch].location != NSNotFound;
			resource.mime = isM4A ? @"audio/mp4" : @"audio/mpeg";
			resource.bitrate = [[item objectForKey:@"br"] integerValue];
			resource.source = @"netease";
			resource.isTrial = ([item objectForKey:@"freeTrialInfo"] != nil);
			resource.expiresAt = [[NSDate date] timeIntervalSince1970] + 1200.0;
			// HTTPS audio must go through the loopback proxy: iOS 6's AVPlayer
			// cannot be trusted with the CDN's modern TLS. Plain http / local
			// files go direct.
			resource.kind = ([(NSString *)url rangeOfString:@"https://"].location == 0)
				? LMResourceKindProxied : LMResourceKindDirectURL;
			if (completion) completion(resource, nil);
		}];
}

- (NSURL *)coverURLForPath:(NSString *)path size:(NSInteger)size {
	if ([path length] == 0) {
		return nil;
	}
	NSString *url = path;
	NSString *param = [NSString stringWithFormat:@"?param=%ldy%ld", (long)size, (long)size];
	if ([url rangeOfString:@"?"].location == NSNotFound) {
		url = [url stringByAppendingString:param];
	}
	return [NSURL URLWithString:url];
}

@end
