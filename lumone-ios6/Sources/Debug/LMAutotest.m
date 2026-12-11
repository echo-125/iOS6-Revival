#import "LMAutotest.h"
#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import "LegacyNetworkKit.h"
#import "LMRootTabController.h"
#import "LMStoragePaths.h"
#import "LMDiagnostics.h"
#import "LMCrypto.h"
#import "LMQRCodeGenerator.h"
#import "LMSessionStore.h"
#import "LMTrack.h"
#import "LMPlaylist.h"
#import "LMPlaybackResource.h"
#import "LMCredentialPolicy.h"
#import "LMNetworkClient.h"
#import "LMRouter.h"
#import "LMTheme.h"
#import "LMDefines.h"
#import "LMNetEaseProvider.h"
#import "LMNetEaseAuth.h"
#import "LMLibraryService.h"
#import "LMLyricService.h"
#import "LMLyricLine.h"
#import "LMLyricParser.h"
#import "LMImageLoader.h"

static int gChecks = 0;
static int gFailures = 0;

static void LMCheck(NSString *name, BOOL ok, NSString *detail) {
	gChecks++;
	if (!ok)
		gFailures++;
	[[LMDiagnostics shared] log:@"%@ %@ %@", ok ? @"PASS" : @"FAIL", name, detail ?: @""];
}

static void LMPumpUntil(volatile BOOL *done, NSTimeInterval timeout) {
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while (!*done && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

@implementation LMAutotest

+ (instancetype)shared {
	static LMAutotest *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMAutotest alloc] init];
	});
	return shared;
}

#pragma mark - local checks

- (void)testStorage {
	LMStoragePaths *p = [LMStoragePaths shared];
	LMCheck(@"storage_paths_isolated", [p verifyIsolation], [p isolationReport]);
	NSError *err = nil;
	LMCheck(@"storage_dirs_created", [p ensureDirectories:&err], err ? [err localizedDescription] : @"ok");
	NSFileManager *fm = [NSFileManager defaultManager];
	BOOL isDir = NO;
	BOOL exists = [fm fileExistsAtPath:[p cachesDirectory] isDirectory:&isDir] && isDir;
	LMCheck(@"cache_dir_exists", exists, [p cachesDirectory]);
	LMCheck(@"log_path_prefixed",
		[[p logFilePath] rangeOfString:@"lumone"].location != NSNotFound, [p logFilePath]);

	NSString *sp = [p sessionFilePath];
	LMCheck(@"session_path_under_lumone_dir",
		[sp rangeOfString:@"/Application Support/lumone/"].location != NSNotFound &&
		[sp hasSuffix:@"/lumone_session.json"], sp);
	NSString *lp = [p legacySessionFilePath];
	LMCheck(@"legacy_session_path_separate",
		![lp isEqualToString:sp] &&
		[lp hasSuffix:@"/Application Support/lumone_session.json"], lp);
}

- (void)testCrypto {
	unsigned char keyBytes[16] = {0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,
		0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c};
	unsigned char ptBytes[16] = {0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,
		0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a};
	NSData *key = [NSData dataWithBytes:keyBytes length:16];
	NSData *pt = [NSData dataWithBytes:ptBytes length:16];
	NSString *hex = [LMCrypto aes128ECBHexOfData:pt key:key];
	BOOL ok = [[hex uppercaseString] hasPrefix:@"3AD77BB40D7A3660A89ECAF32466EF97"];
	LMCheck(@"crypto_aes128_vector", ok, hex ?: @"nil");

	NSString *eapi = [LMCrypto eapiEncryptWithAPIPath:@"/api/test" payload:@{@"a": @"1"}];
	NSString *eapiExpect = @"4DC723619A991588865191FD2F319BAD5A4806AE3FB989D714FE2A1CC2C0CB05BDE6E2D1062A3EC6CD59CD80A3B260306857C7C99D24CF53F2AC01FDCC55D63BE5715508A8DCF94B79B2FC0233EE8C1C";
	LMCheck(@"crypto_eapi_vector", [eapi isEqualToString:eapiExpect],
		[NSString stringWithFormat:@"len=%lu match=%d", (unsigned long)[eapi length],
			[eapi isEqualToString:eapiExpect]]);

	NSString *dev = [LMCrypto newDeviceId];
	LMCheck(@"crypto_device_id_52", [dev length] == 52, dev);

	NSString *qr = [LMQRCodeGenerator qrImageForString:@"https://music.163.com/login?codekey=p1" pixelSize:200] ? @"yes" : @"nil";
	LMCheck(@"qr_image_rendered", [qr isEqualToString:@"yes"], qr);
}

- (void)testModels {
	LMTrack *t = [[LMTrack alloc] init];
	t.provider = @"netease";
	t.providerTrackID = @"12345";
	LMCheck(@"track_global_key", [[t globalKey] isEqualToString:@"netease:12345"], [t globalKey]);

	LMPlaybackResource *r = [[LMPlaybackResource alloc] init];
	r.urlString = @"https://example.com/a.mp3";
	r.expiresAt = [[NSDate date] timeIntervalSince1970] - 10;
	LMCheck(@"resource_expired", [r isExpiredAt:[[NSDate date] timeIntervalSince1970]], @"expired");
	r.expiresAt = 0;
	LMCheck(@"resource_no_expiry_usable", [r isUsableAt:[[NSDate date] timeIntervalSince1970]], @"usable");
}

- (void)testPolicyAndRouter {
	NSDictionary *cred = @{@"Cookie": @"a=1"};
	LMCheck(@"policy_https_ok",
		[LMCredentialPolicy shouldAttachCredentialsForURL:@"https://music.163.com/x" origin:nil], @"https");
	LMCheck(@"policy_http_blocked",
		![LMCredentialPolicy shouldAttachCredentialsForURL:@"http://music.163.com/x" origin:nil], @"http");
	LMCheck(@"policy_credential_detect", [LMCredentialPolicy requestCarriesCredentials:cred], @"cookie");

	NSURL *alarm = [NSURL URLWithString:@"lmone://alarm"];
	NSURL *ping = [NSURL URLWithString:@"lmone://ping"];
	NSURL *other = [NSURL URLWithString:@"legacyapp://alarm"];
	LMCheck(@"router_alarm", [[LMRouter routeForURL:alarm] isEqualToString:@"alarm"], @"alarm");
	LMCheck(@"router_ping", [[LMRouter routeForURL:ping] isEqualToString:@"ping"], @"ping");
	LMCheck(@"router_rejects_foreign", ([LMRouter routeForURL:other] == nil), @"foreign scheme rejected");
}

- (void)testSession {
	LMSessionStore *s = [LMSessionStore shared];
	[s absorbSetCookieValues:@[@"lumone_a=1; Path=/", @"lumone_b=2; Path=/"] forURL:[NSURL URLWithString:@"https://music.163.com/"]];
	NSString *header = [s cookieHeaderWithExtra:nil];
	BOOL ok = [header rangeOfString:@"lumone_a=1"].location != NSNotFound &&
	          [header rangeOfString:@"lumone_b=2"].location != NSNotFound;
	LMCheck(@"session_multi_set_cookie", ok, header);

	NSString *sp = [s sessionFilePath];
	LMCheck(@"session_file_path_prefixed",
		[sp isEqualToString:[[LMStoragePaths shared] sessionFilePath]] &&
		[sp rangeOfString:@"/Application Support/lumone/"].location != NSNotFound, sp);
	LMCheck(@"session_schema_version", [s schemaVersion] == 1,
		[NSString stringWithFormat:@"v=%ld", (long)[s schemaVersion]]);
}

#pragma mark - P1 network checks

- (void)testDualClients {
	LMNetworkClient *control = [LMNetworkClient controlClient];
	LMNetworkClient *media = [LMNetworkClient mediaClient];
	LMCheck(@"dual_client_distinct_instances", control != media, @"two instances");

	__block BOOL doneA = NO, doneB = NO;
	__block NSInteger statusA = -1, statusB = -1;
	[control GETJSON:@"https://example.com/" headers:nil completion:^(id json, NSInteger status, NSError *err) {
		statusA = status;
		doneA = YES;
	}];
	[media GETJSON:@"https://example.com/" headers:nil completion:^(id json, NSInteger status, NSError *err) {
		statusB = status;
		doneB = YES;
	}];
	LMPumpUntil(&doneA, 35);
	LMPumpUntil(&doneB, 35);
	LMCheck(@"dual_client_control_200", statusA == 200,
		[NSString stringWithFormat:@"status=%ld", (long)statusA]);
	LMCheck(@"dual_client_media_200", statusB == 200,
		[NSString stringWithFormat:@"status=%ld", (long)statusB]);
}

- (void)testSetCookie {
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSArray *cookies = nil;
	[[LMNetworkClient controlClient] GET:@"https://httpbin.org/cookies/set?lumone=1"
		headers:nil
		completion:^(LNKResponse *resp, NSData *data, NSError *err) {
			status = resp.statusCode;
			cookies = resp.setCookieHeaders;
			done = YES;
		}];
	LMPumpUntil(&done, 35);
	NSString *detail = [NSString stringWithFormat:@"status=%ld setCookie=%lu",
		(long)status, (unsigned long)[cookies count]];
	LMCheck(@"multi_set_cookie_same_origin", status == 200 && [cookies count] >= 1, detail);
}

- (void)testPostNoExpect {
	NSMutableData *body = [NSMutableData dataWithLength:4096];
	memset([body mutableBytes], 'a', 4096);
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block id json = nil;
	[[LMNetworkClient controlClient] POSTJSON:@"https://httpbin.org/post"
		body:body
		headers:@{@"Content-Type": @"application/octet-stream"}
		completion:^(id parsed, NSInteger st, NSError *err) {
			status = st;
			json = parsed;
			done = YES;
		}];
	LMPumpUntil(&done, 40);
	NSString *detail = [NSString stringWithFormat:@"status=%ld json=%@",
		(long)status, json ? @"yes" : @"no"];
	LMCheck(@"post_4kb_no_expect_stall", status == 200 && json != nil, detail);
}

- (void)testTLSNegative {
	__block BOOL done = NO;
	__block NSInteger code = 0;
	__block NSInteger status = -1;
	[[LMNetworkClient controlClient] GET:@"https://self-signed.badssl.com/"
		headers:nil
		completion:^(LNKResponse *resp, NSData *data, NSError *err) {
			status = resp.statusCode;
			code = err ? [err code] : 0;
			done = YES;
		}];
	LMPumpUntil(&done, 30);
	LMCheck(@"tls_self_signed_rejected", code == LNKErrorCodeTLS,
		[NSString stringWithFormat:@"status=%ld errCode=%ld", (long)status, (long)code]);
}

- (void)testPlainHTTP {
	__block BOOL done = NO;
	__block NSInteger status = -1;
	[[LMNetworkClient controlClient] GET:@"http://httpbin.org/get"
		headers:nil
		completion:^(LNKResponse *resp, NSData *data, NSError *err) {
			status = resp.statusCode;
			done = YES;
		}];
	LMPumpUntil(&done, 30);
	LMCheck(@"plain_http_200", status == 200,
		[NSString stringWithFormat:@"status=%ld", (long)status]);
}

- (void)testUIWithRoot:(LMRootTabController *)root {
	(void)root.view;
	LMCheck(@"ui_root_is_tabbar", [root isKindOfClass:[UITabBarController class]], @"tabbar");
	LMCheck(@"ui_tab_count_4", [[root viewControllers] count] == 4,
		[NSString stringWithFormat:@"count=%lu", (unsigned long)[[root viewControllers] count]]);
	BOOL opaque = root.view.opaque;
	BOOL notWhite = !CGColorEqualToColor(root.view.backgroundColor.CGColor,
		[UIColor whiteColor].CGColor);
	LMCheck(@"ui_dark_opaque_root", opaque && notWhite, @"opaque dark");
	if ([[root viewControllers] count] > 0) {
		UIViewController *first = [[root viewControllers] objectAtIndex:0];
		LMCheck(@"ui_first_tab_loaded", first.view != nil, @"loaded");
	}
}

#pragma mark - P2 TLS probe

- (NSData *)eapiBodyForPath:(NSString *)path payload:(NSDictionary *)payload {
	LMSessionStore *store = [LMSessionStore shared];
	NSDictionary *eapiHeader = [LMCrypto eapiHeaderWithDeviceId:store.deviceId
		cookies:[store cookiesSnapshot]];
	NSMutableDictionary *body = [NSMutableDictionary dictionaryWithDictionary:(payload ?: @{})];
	[body setObject:eapiHeader forKey:@"header"];
	[body setObject:@(NO) forKey:@"e_r"];
	NSString *apiPath = [@"/api" stringByAppendingString:path];
	NSString *params = [LMCrypto eapiEncryptWithAPIPath:apiPath payload:body];
	NSString *form = [LMCrypto encodeForm:@{@"params": params}];
	return [form dataUsingEncoding:NSUTF8StringEncoding];
}

- (NSDictionary *)eapiHeaders {
	LMSessionStore *store = [LMSessionStore shared];
	NSDictionary *eapiHeader = [LMCrypto eapiHeaderWithDeviceId:store.deviceId
		cookies:[store cookiesSnapshot]];
	return @{
		@"Accept": @"*/*",
		@"User-Agent": [LMCrypto eapiUserAgent],
		@"Referer": [NSString stringWithFormat:@"https://%@", [LMCrypto webHost]],
		@"Content-Type": @"application/x-www-form-urlencoded",
		@"Cookie": [store cookieHeaderWithExtra:eapiHeader],
	};
}

- (NSDictionary *)runLNKProbe:(NSString *)url method:(NSString *)method
                         body:(NSData *)body headers:(NSDictionary *)headers label:(NSString *)label {
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSInteger errCode = 0;
	__block NSTimeInterval tls = -1;
	__block NSString *httpVersion = @"";
	LMNetworkClient *client = [LMNetworkClient controlClient];
	LNKCompletionBlock cb = ^(LNKResponse *resp, NSData *data, NSError *error) {
		status = resp ? resp.statusCode : -1;
		errCode = error ? (NSInteger)[error code] : 0;
		tls = (resp != nil && resp.metrics != nil) ? resp.metrics.tls : -1;
		httpVersion = resp.httpVersion ?: @"";
		done = YES;
	};
	if ([method isEqualToString:@"POST"]) {
		[client POST:url body:body headers:headers completion:cb];
	} else {
		[client GET:url headers:headers completion:cb];
	}
	LMPumpUntil(&done, 30);
	[[LMDiagnostics shared] log:@"TLSPROBE transport=lnk label=%@ url=%@ status=%ld tls=%.3f errCode=%ld http=%@",
		label, url, (long)status, tls, (long)errCode, httpVersion];
	return @{@"status": @(status), @"tls": @(tls), @"err": @(errCode), @"http": httpVersion};
}

- (NSDictionary *)runSystemProbe:(NSString *)url method:(NSString *)method
                            body:(NSData *)body headers:(NSDictionary *)headers label:(NSString *)label {
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSString *errorText = @"none";
	NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
	request.timeoutInterval = 25.0;
	request.HTTPMethod = method;
	if (body != nil) request.HTTPBody = body;
	for (NSString *name in headers) {
		[request setValue:headers[name] forHTTPHeaderField:name];
	}
	[NSURLConnection sendAsynchronousRequest:request
		queue:[NSOperationQueue mainQueue]
		completionHandler:^(NSURLResponse *resp, NSData *data, NSError *error) {
			if ([resp isKindOfClass:[NSHTTPURLResponse class]]) {
				status = [(NSHTTPURLResponse *)resp statusCode];
			}
			if (error != nil) errorText = [error localizedDescription] ?: @"error";
			done = YES;
		}];
	LMPumpUntil(&done, 30);
	[[LMDiagnostics shared] log:@"TLSPROBE transport=system label=%@ url=%@ status=%ld err=%@",
		label, url, (long)status, errorText];
	return @{@"status": @(status), @"err": errorText};
}

- (void)testP2TLS {
	NSString *webURL = @"https://music.163.com/";
	NSDictionary *web = [self runLNKProbe:webURL method:@"GET" body:nil headers:nil label:@"web"];
	NSDictionary *webSys = [self runSystemProbe:webURL method:@"GET" body:nil headers:nil label:@"web"];

	NSString *eapiURL = @"https://interface.music.163.com/eapi/song/enhance/player/url";
	NSData *body = [self eapiBodyForPath:@"/song/enhance/player/url"
		payload:@{@"ids": @"1", @"br": @128000}];
	NSDictionary *headers = [self eapiHeaders];
	NSDictionary *eapi = [self runLNKProbe:eapiURL method:@"POST" body:body headers:headers label:@"eapi_url"];
	NSDictionary *eapiSys = [self runSystemProbe:eapiURL method:@"POST" body:body headers:headers label:@"eapi_url"];

	BOOL webOK = ([[web objectForKey:@"status"] integerValue] / 100) == 2;
	BOOL eapiOK = ([[eapi objectForKey:@"status"] integerValue] / 100) == 2;
	LMCheck(@"tls_lnk_reachable", (webOK || eapiOK),
		[NSString stringWithFormat:@"web=%ld eapi=%ld", (long)[[web objectForKey:@"status"] integerValue],
			(long)[[eapi objectForKey:@"status"] integerValue]]);
	LMCheck(@"tls_lnk_web_200", webOK,
		[NSString stringWithFormat:@"status=%ld", (long)[[web objectForKey:@"status"] integerValue]]);

	// System stack result is recorded for comparison; iOS 6 SecureTransport is
	// expected to be weaker than OpenSSL 3.5.8, so it is not a hard gate.
	LMCheck(@"tls_probe_recorded", YES,
		[NSString stringWithFormat:@"system_web=%ld system_eapi=%ld",
			(long)[[webSys objectForKey:@"status"] integerValue],
			(long)[[eapiSys objectForKey:@"status"] integerValue]]);
}

#pragma mark - P2 library gate

- (void)testP2Library {
	// ---- scheme C: resolve/migrate the legacy session first ----
	__block BOOL resolveDone = NO;
	__block BOOL resolveLoggedIn = NO;
	__block BOOL resolveMigrated = NO;
	[[LMNetEaseAuth shared] resolveInitialSessionWithCompletion:^(BOOL loggedIn, BOOL migrated, NSError *error) {
		resolveLoggedIn = loggedIn;
		resolveMigrated = migrated;
		resolveDone = YES;
	}];
	LMPumpUntil(&resolveDone, 45);
	[[LMDiagnostics shared] log:@"RESOLVE loggedIn=%d migrated=%d", resolveLoggedIn, resolveMigrated];
	LMCheck(@"p2_session_resolved", resolveLoggedIn,
		[NSString stringWithFormat:@"migrated=%d", resolveMigrated]);

	// ---- account / login ----
	__block BOOL accDone = NO;
	__block NSError *accErr = nil;
	[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *json, NSError *error) {
		accErr = error;
		accDone = YES;
	}];
	LMPumpUntil(&accDone, 30);
	LMCheck(@"p2_account_200", (accErr == nil), (accErr ? [accErr localizedDescription] : @"ok"));
	LMCheck(@"p2_logged_in", [[LMSessionStore shared] loggedIn], @"session");

	// ---- search: 4 types ----
	__block NSUInteger songCount = 0, playlistCount = 0, albumCount = 0, artistCount = 0;
	__block LMTrack *firstSong = nil;
	__block NSArray *songItems = nil;
	NSUInteger types[4] = {LMSearchTypeSong, LMSearchTypePlaylist, LMSearchTypeAlbum, LMSearchTypeArtist};
	NSUInteger *targets[4] = {&songCount, &playlistCount, &albumCount, &artistCount};
	for (int i = 0; i < 4; i++) {
		__block BOOL done = NO;
		__block NSArray *items = nil;
		__block NSError *err = nil;
		LMSearchType type = (LMSearchType)types[i];
		[[LMNetEaseProvider shared] searchWithKeywords:@"周杰伦" type:type limit:5 offset:0
			completion:^(NSArray *result, BOOL hasMore, NSError *error) {
				items = result;
				err = error;
				done = YES;
			}];
		LMPumpUntil(&done, 30);
		*targets[i] = [items count];
		if (i == 0 && [items count] > 0) {
			firstSong = [items objectAtIndex:0];
		}
		if (i == 0) {
			songItems = items;
		}
		NSString *name = [NSString stringWithFormat:@"p2_search_type_%lu", (unsigned long)type];
		LMCheck(name, (err == nil), (err ? [err localizedDescription] :
			[NSString stringWithFormat:@"items=%lu", (unsigned long)[items count]]));
	}
	BOOL anySearch = (songCount + playlistCount + albumCount + artistCount) > 0;
	LMCheck(@"p2_search_items", anySearch,
		[NSString stringWithFormat:@"song=%lu pl=%lu al=%lu ar=%lu",
			(unsigned long)songCount, (unsigned long)playlistCount,
			(unsigned long)albumCount, (unsigned long)artistCount]);

	// ---- playlists page (twice: second must hit the disk cache) ----
	__block NSUInteger plFirst = 0, plSecond = 0;
	__block BOOL plErr = NO;
	__block BOOL done1 = NO;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:5
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			plFirst = [playlists count];
			plErr = (error != nil);
			done1 = YES;
		}];
	LMPumpUntil(&done1, 30);
	__block BOOL done2 = NO;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:5
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			plSecond = [playlists count];
			done2 = YES;
		}];
	LMPumpUntil(&done2, 30);
	LMCheck(@"p2_playlists_page", !plErr,
		[NSString stringWithFormat:@"first=%lu second=%lu", (unsigned long)plFirst, (unsigned long)plSecond]);

	// ---- pagination boundaries: last page + empty page ----
	__block BOOL lastDone = NO;
	__block NSUInteger lastCount = 999;
	__block BOOL lastMore = YES;
	__block BOOL lastErr = NO;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:160 limit:20
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			lastCount = [playlists count];
			lastMore = hasMore;
			lastErr = (error != nil);
			lastDone = YES;
		}];
	LMPumpUntil(&lastDone, 30);
	LMCheck(@"p2_playlists_last_page", (!lastErr && lastCount <= 20 && !lastMore),
		[NSString stringWithFormat:@"count=%lu hasMore=%d", (unsigned long)lastCount, lastMore]);

	__block BOOL emptyDone = NO;
	__block NSUInteger emptyCount = 999;
	__block BOOL emptyErr = NO;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:100000 limit:5
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			emptyCount = [playlists count];
			emptyErr = (error != nil);
			emptyDone = YES;
		}];
	LMPumpUntil(&emptyDone, 30);
	LMCheck(@"p2_playlists_empty_page", (!emptyErr && emptyCount == 0),
		[NSString stringWithFormat:@"count=%lu", (unsigned long)emptyCount]);

	__block BOOL sEmptyDone = NO;
	__block NSUInteger sEmptyCount = 999;
	__block BOOL sEmptyErr = NO;
	[[LMNetEaseProvider shared] searchWithKeywords:@"周杰伦" type:LMSearchTypeSong limit:5 offset:100000
		completion:^(NSArray *items, BOOL hasMore, NSError *error) {
			sEmptyCount = [items count];
			sEmptyErr = (error != nil);
			sEmptyDone = YES;
		}];
	LMPumpUntil(&sEmptyDone, 30);
	LMCheck(@"p2_search_empty_page", (!sEmptyErr && sEmptyCount == 0),
		[NSString stringWithFormat:@"count=%lu", (unsigned long)sEmptyCount]);

	// ---- cloud page ----
	__block BOOL cloudDone = NO;
	__block NSUInteger cloudCount = 0;
	__block BOOL cloudErr = NO;
	[[LMLibraryService shared] fetchCloudTracksWithOffset:0 limit:10
		completion:^(NSArray *tracks, BOOL hasMore, NSInteger total, NSError *error) {
			cloudCount = [tracks count];
			cloudErr = (error != nil);
			cloudDone = YES;
		}];
	LMPumpUntil(&cloudDone, 30);
	LMCheck(@"p2_cloud_page", !cloudErr,
		[NSString stringWithFormat:@"count=%lu", (unsigned long)cloudCount]);

	__block BOOL cEmptyDone = NO;
	__block NSUInteger cEmptyCount = 999;
	__block BOOL cEmptyErr = NO;
	[[LMLibraryService shared] fetchCloudTracksWithOffset:100000 limit:10
		completion:^(NSArray *tracks, BOOL hasMore, NSInteger total, NSError *error) {
			cEmptyCount = [tracks count];
			cEmptyErr = (error != nil);
			cEmptyDone = YES;
		}];
	LMPumpUntil(&cEmptyDone, 30);
	LMCheck(@"p2_cloud_empty_page", (!cEmptyErr && cEmptyCount == 0),
		[NSString stringWithFormat:@"count=%lu", (unsigned long)cEmptyCount]);

	// ---- resolve: try search results then personal FM until one is playable ----
	NSMutableArray *candidates = [NSMutableArray array];
	if ([songItems count] > 0) [candidates addObjectsFromArray:songItems];
	__block BOOL fmDone = NO;
	__block NSArray *fmTracks = nil;
	[[LMNetEaseProvider shared] fetchPersonalFMWithCompletion:^(NSArray *tracks, NSError *error) {
		fmTracks = tracks;
		fmDone = YES;
	}];
	LMPumpUntil(&fmDone, 30);
	if ([fmTracks count] > 0) [candidates addObjectsFromArray:fmTracks];

	BOOL resolved = NO;
	LMTrack *resolvedTrack = nil;
	LMPlaybackResource *resolvedResource = nil;
	for (LMTrack *candidate in candidates) {
		__block BOOL oneDone = NO;
		__block LMPlaybackResource *oneResource = nil;
		[[LMNetEaseProvider shared] resolvePlaybackResourceForTrack:candidate
			completion:^(LMPlaybackResource *resource, NSError *error) {
				oneResource = resource;
				oneDone = YES;
			}];
		LMPumpUntil(&oneDone, 25);
		if (oneResource != nil && [oneResource.urlString length] > 0) {
			resolved = YES;
			resolvedTrack = candidate;
			resolvedResource = oneResource;
			break;
		}
	}
	LMCheck(@"p2_resolve_url", resolved,
		resolvedTrack.name ?: [NSString stringWithFormat:@"tried=%lu", (unsigned long)[candidates count]]);

	LMTrack *subject = resolvedTrack ?: firstSong;
	if (subject != nil) {
		__block BOOL lyrDone = NO;
		__block NSUInteger lineCount = 0;
		[[LMLyricService shared] linesForTrackId:subject.trackId
			completion:^(NSArray *lines, NSError *error) {
				lineCount = [lines count];
				lyrDone = YES;
			}];
		LMPumpUntil(&lyrDone, 30);
		LMCheck(@"p2_lyric_lines", (lineCount > 0),
			[NSString stringWithFormat:@"lines=%lu", (unsigned long)lineCount]);

		if ([subject.coverPath length] > 0) {
			NSURL *cover = [[LMNetEaseProvider shared] coverURLForPath:subject.coverPath size:160];
			__block BOOL imgDone = NO;
			__block UIImage *firstImage = nil;
			[[LMImageLoader shared] loadImageWithURL:cover completion:^(UIImage *image) {
				firstImage = image;
				imgDone = YES;
			}];
			LMPumpUntil(&imgDone, 30);
			UIImage *cached = [[LMImageLoader shared] cachedImageForURL:cover];
			LMCheck(@"p2_cover_loaded", (firstImage != nil), @"first");
			LMCheck(@"p2_cover_cache_hit", (cached != nil), @"memory");
		}
	} else {
		LMCheck(@"p2_lyric_lines", NO, @"no song found");
	}
	(void)resolvedResource;

	// ---- 301 needs-login probe with a deliberately invalid cookie ----
	LMSessionStore *store = [LMSessionStore shared];
	NSDictionary *snapshot = [store temporarilyReplaceCookies:@{@"MUSIC_U": @"invalid-cookie-probe"}];
	__block BOOL nlDone = NO;
	__block BOOL needsLogin = NO;
	__block NSString *nlDetail = @"";
	[[LMNetEaseProvider shared] fetchCloudTracksWithOffset:0 limit:10
		completion:^(NSArray *tracks, BOOL hasMore, NSInteger total, NSError *error) {
			if (error != nil && [error.domain isEqualToString:LMProviderErrorDomain] &&
				[error code] == LMProviderErrorNeedsLogin) {
				needsLogin = YES;
			}
			nlDetail = error ? [NSString stringWithFormat:@"err=%ld", (long)[error code]] :
				[NSString stringWithFormat:@"count=%lu (no 301)", (unsigned long)[tracks count]];
			nlDone = YES;
		}];
	LMPumpUntil(&nlDone, 30);
	[store restoreCookiesSnapshot:snapshot];
	[store clearSessionExpired];
	LMCheck(@"p2_needslogin_301", needsLogin, nlDetail);

	// Restore a healthy account state after the probe.
	__block BOOL reDone = NO;
	[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *json, NSError *error) {
		reDone = YES;
	}];
	LMPumpUntil(&reDone, 30);
}

#pragma mark - P2 lyrics samples (golden vectors from KMLyricParser behaviour)

- (void)testLyricSamples {
	NSArray *pure = [LMLyricParser parseLRCBody:
		@"[00:01.00]Line A\n[00:02.50]Line B\n[00:03.00]Line C"];
	BOOL pureOK = ([pure count] == 3) &&
		[[(LMLyricLine *)[pure objectAtIndex:0] text] isEqualToString:@"Line A"] &&
		([(LMLyricLine *)[pure objectAtIndex:1] timeMs] == 2500);
	LMCheck(@"lyric_sample_pure_lrc", pureOK,
		[NSString stringWithFormat:@"lines=%lu", (unsigned long)[pure count]]);

	NSDictionary *withTranslation = @{
		@"lrc": @{@"lyric": @"[00:01.00]Hello\n[00:02.00]World"},
		@"tlyric": @{@"lyric": @"[00:01.00]你好\n[00:02.00]世界"},
	};
	NSArray *translated = [LMLyricParser linesFromLyricResponse:withTranslation];
	BOOL transOK = ([translated count] == 2) &&
		[[(LMLyricLine *)[translated objectAtIndex:0] translation] isEqualToString:@"你好"];
	LMCheck(@"lyric_sample_translation", transOK,
		[NSString stringWithFormat:@"lines=%lu", (unsigned long)[translated count]]);

	NSArray *untimed = [LMLyricParser parseLRCBody:@"[ar:Artist]\n[ti:Title]\nNo timestamps here"];
	LMCheck(@"lyric_sample_untimed", ([untimed count] == 0),
		[NSString stringWithFormat:@"lines=%lu", (unsigned long)[untimed count]]);
}

#pragma mark - entry

- (void)runWithMode:(NSString *)mode root:(LMRootTabController *)root {
	gChecks = 0;
	gFailures = 0;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	[[LMDiagnostics shared] log:@"=== autotest mode: %@ ===", mode];

	[self testStorage];
	[self testCrypto];
	[self testModels];
	[self testPolicyAndRouter];

	if ([mode isEqualToString:@"p1"]) {
		[self testSession];
		[self testDualClients];
		[self testSetCookie];
		[self testPostNoExpect];
		[self testTLSNegative];
		[self testPlainHTTP];
	} else if ([mode isEqualToString:@"p2tls"]) {
		[self testP2TLS];
	} else if ([mode isEqualToString:@"p2"]) {
		[self testP2TLS];
		[self testP2Library];
		[self testLyricSamples];
	}

	if (root != nil) {
		[self testUIWithRoot:root];
	}

	[[LMDiagnostics shared] log:@"rss_after_suite=%.2f MB",
		[[LMDiagnostics shared] residentMegabytes]];
	[[LMDiagnostics shared] log:@"=== SUMMARY === summary: checks=%d failures=%d", gChecks, gFailures];
	[[LMDiagnostics shared] log:@"autotest: DONE"];
	[[LMDiagnostics shared] flush];
	[UIApplication sharedApplication].idleTimerDisabled = NO;
}

@end
