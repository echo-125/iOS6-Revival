#import "RRRadioBrowserAPI.h"
#import "RRHTTPClient.h"
#import "RRPreferences.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRLogger.h"

@interface RRRadioBrowserAPI ()
@property (nonatomic, strong) NSArray *nodes;
@end

@implementation RRRadioBrowserAPI

+ (instancetype)sharedAPI {
	static RRRadioBrowserAPI *sAPI = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sAPI = [[RRRadioBrowserAPI alloc] init];
	});
	return sAPI;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_nodes = @[
			@"https://de1.api.radio-browser.info",
			@"https://nl1.api.radio-browser.info",
			@"https://at1.api.radio-browser.info",
			@"https://all.api.radio-browser.info"
		];
	}
	return self;
}

- (NSString *)activeNode {
	NSString *n = [RRPreferences sharedPreferences].activeAPINode;
	return ([n length] > 0) ? n : _nodes[0];
}

- (NSString *)urlEncode:(NSString *)str {
	if (!str) return @"";
	CFStringRef enc = CFURLCreateStringByAddingPercentEscapes(kCFAllocatorDefault,
															  (__bridge CFStringRef)str,
															  NULL,
															  CFSTR("!*'();:@&=+$,/?%#[]"),
															  kCFStringEncodingUTF8);
	return CFBridgingRelease(enc) ?: @"";
}

- (NSArray *)orderedNodes {
	NSMutableArray *list = [NSMutableArray array];
	NSString *active = [self activeNode];
	[list addObject:active];
	for (NSString *n in _nodes) {
		if (![list containsObject:n]) [list addObject:n];
	}
	return list;
}

- (void)requestPath:(NSString *)path
		  nodeIndex:(NSUInteger)nodeIdx
			  nodes:(NSArray *)nodes
		 completion:(void (^)(NSArray *stations, NSError *error))completion {
	if (nodeIdx >= [nodes count]) {
		NSError *err = [NSError errorWithDomain:@"RRRadioBrowser" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"所有节点均不可达"}];
		if (completion) completion(nil, err);
		return;
	}
	NSString *base = nodes[nodeIdx];
	NSString *url = [base stringByAppendingString:path];
	[[RRHTTPClient sharedClient] GETJSON:url timeout:10.0 completion:^(id json, NSInteger statusCode, NSError *error) {
		if (error || ![json isKindOfClass:[NSArray class]]) {
			[[RRLogger sharedLogger] logFormat:@"RadioBrowser node failed %@ (status=%ld err=%@), trying next",
				base, (long)statusCode, error.localizedDescription ?: @"bad-json"];
			[self requestPath:path nodeIndex:nodeIdx + 1 nodes:nodes completion:completion];
			return;
		}
		if (![base isEqualToString:[RRPreferences sharedPreferences].activeAPINode]) {
			[RRPreferences sharedPreferences].activeAPINode = base;
			[[RRPreferences sharedPreferences] saveToDisk];
		}
		NSMutableArray *parsed = [NSMutableArray array];
		for (id item in (NSArray *)json) {
			if (![item isKindOfClass:[NSDictionary class]]) continue;
			RRStation *s = [RRStation stationWithRadioBrowserJSON:item];
			if (!s || [s.streamURL length] == 0) continue;
			// Filter to codecs supported cleanly by iOS 6 AVPlayer (MP3, AAC, HLS)
			NSString *c = s.codec;
			BOOL okCodec = ([c length] == 0 ||
							[c rangeOfString:@"MP3"].location != NSNotFound ||
							[c rangeOfString:@"AAC"].location != NSNotFound ||
							[c isEqualToString:@"UNKNOWN"] ||
							s.hls);
			if (!okCodec) continue;
			[parsed addObject:s];
		}
		NSArray *deduped = [RRStationStore deduplicateStations:parsed];
		if (completion) completion(deduped, nil);
	}];
}

- (void)fetchFeaturedWithCompletion:(void (^)(NSArray *stations, NSError *error))completion {
	NSArray *seeds = [RRStationStore sharedStore].seedStations;
	if (completion) completion(seeds, nil);
}

- (void)fetchChineseStationsWithLimit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion {
	BOOL verified = [RRPreferences sharedPreferences].verifiedOnly;
	NSString *path = [NSString stringWithFormat:@"/json/stations/search?countrycode=CN&hidebroken=%@&order=clickcount&reverse=true&limit=%ld&offset=%ld",
		verified ? @"true" : @"false", (long)limit, (long)offset];
	[self requestPath:path nodeIndex:0 nodes:[self orderedNodes] completion:completion];
}

- (void)fetchTopStationsWithLimit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion {
	BOOL verified = [RRPreferences sharedPreferences].verifiedOnly;
	NSString *path = [NSString stringWithFormat:@"/json/stations/search?hidebroken=%@&order=clickcount&reverse=true&limit=%ld&offset=%ld",
		verified ? @"true" : @"false", (long)limit, (long)offset];
	[self requestPath:path nodeIndex:0 nodes:[self orderedNodes] completion:completion];
}

- (void)fetchStationsByTag:(NSString *)tag limit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion {
	BOOL verified = [RRPreferences sharedPreferences].verifiedOnly;
	NSString *path = [NSString stringWithFormat:@"/json/stations/search?tag=%@&hidebroken=%@&order=clickcount&reverse=true&limit=%ld&offset=%ld",
		[self urlEncode:tag], verified ? @"true" : @"false", (long)limit, (long)offset];
	[self requestPath:path nodeIndex:0 nodes:[self orderedNodes] completion:completion];
}

- (void)searchStationsWithQuery:(NSString *)query
						country:(NSString *)countryCode
							tag:(NSString *)tag
						 offset:(NSInteger)offset
						  limit:(NSInteger)limit
					 completion:(void (^)(NSArray *stations, NSError *error))completion {
	BOOL verified = [RRPreferences sharedPreferences].verifiedOnly;
	NSMutableArray *params = [NSMutableArray array];
	[params addObject:[NSString stringWithFormat:@"hidebroken=%@", verified ? @"true" : @"false"]];
	[params addObject:@"order=clickcount"];
	[params addObject:@"reverse=true"];
	[params addObject:[NSString stringWithFormat:@"limit=%ld", (long)limit]];
	[params addObject:[NSString stringWithFormat:@"offset=%ld", (long)offset]];

	NSString *q = [query stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([q length] > 0) {
		[params addObject:[NSString stringWithFormat:@"name=%@", [self urlEncode:q]]];
	}
	if ([countryCode length] > 0) {
		[params addObject:[NSString stringWithFormat:@"countrycode=%@", [self urlEncode:[countryCode uppercaseString]]]];
	}
	if ([tag length] > 0) {
		[params addObject:[NSString stringWithFormat:@"tag=%@", [self urlEncode:[tag lowercaseString]]]];
	}
	NSString *path = [@"/json/stations/search?" stringByAppendingString:[params componentsJoinedByString:@"&"]];
	[self requestPath:path nodeIndex:0 nodes:[self orderedNodes] completion:completion];
}

- (void)reportClickForStationUUID:(NSString *)uuid {
	if (!uuid || [uuid length] == 0 || [uuid hasPrefix:@"seed-"] || [uuid hasPrefix:@"http"]) return;
	NSString *url = [NSString stringWithFormat:@"%@/json/url/%@", [self activeNode], [self urlEncode:uuid]];
	[[RRHTTPClient sharedClient] GETData:url timeout:5.0 completion:nil];
}

- (void)probeNode:(NSString *)nodeBaseURL completion:(void (^)(BOOL ok, NSTimeInterval latencyMs))completion {
	NSString *url = [nodeBaseURL stringByAppendingString:@"/json/stats"];
	CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
	[[RRHTTPClient sharedClient] GETJSON:url timeout:6.0 completion:^(id json, NSInteger statusCode, NSError *error) {
		double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		BOOL ok = (!error && statusCode >= 200 && statusCode < 300 && [json isKindOfClass:[NSDictionary class]]);
		if (completion) completion(ok, ms);
	}];
}

@end
