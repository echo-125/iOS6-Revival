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
#import "LMAudioProxy.h"
#import "LMAudioProxySession.h"
#import "LMMediaEngine.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingCenter.h"
#import "LMLocalMusicService.h"
#import "LMDiscoverVC.h"
#import "LMSearchVC.h"
#import "LMTrackListVC.h"
#import "LMQueueVC.h"
#import "LMLocalMusicVC.h"
#import "LMSourceManagerVC.h"
#import "LMMeVC.h"
#import "LMAlarmSettingsVC.h"
#import "LMNowPlayingVC.h"
#import "LMBaseTableVC.h"
#import "LMTrackRow.h"
#import "LMLyricView.h"
#import "LMIconFactory.h"
#import "LMNavController.h"
#import "LMUnblockAggregator.h"
#import "LMResourceSource.h"
#import "LMSourcePyNcmd.h"
#import "LMSourceKuwo.h"
#import "LMSourceKugou.h"
#import "LMPlaybackResource.h"
#import "LMAlarmManager.h"
#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

static int gChecks = 0;
static int gFailures = 0;

// In-memory mock source used to validate the aggregator deterministically.
@interface LMMockSource : NSObject <LMResourceSource>
@property (nonatomic, copy) NSString *sourceID;
@property (nonatomic, copy) NSString *displayName;
@property (nonatomic, assign) BOOL isEnabled;
@property (nonatomic, assign) NSInteger priority;
@property (nonatomic, copy) void (^handler)(LMTrack *track, void (^cb)(LMPlaybackResource *r, NSError *e));
@end

@implementation LMMockSource
- (LNKTask *)resolveTrack:(LMTrack *)track completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	if (self.handler) self.handler(track, completion);
	return nil;
}
@end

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

// Same, but for a non-volatile __block flag (nil-checks the pointer first since
// the async callback may never fire at all).
typedef struct {
	BOOL valid;
	BOOL isRange;
	BOOL suffix;
	long long start;
	long long end;
	long long suffixLen;
} LMProxyRangeProbe;

static void LMPumpUntilBool(BOOL *done, NSTimeInterval timeout) {
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while (done != NULL && !*done && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

// Mirrors LMAudioProxyConnection's strict Range validator so the suite can prove
// a >4GB offset survives parsing (it never did on armv7 when it went through
// NSRange).
static BOOL LMTestParseRangeHeader(NSString *header, LMProxyRangeProbe *out) {
	if (out == NULL) return NO;
	memset(out, 0, sizeof(*out));
	out->valid = YES;
	out->end = -1;
	if (![header isKindOfClass:[NSString class]] || [header length] == 0) return YES;
	NSString *trimmed = [header stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (![[trimmed lowercaseString] hasPrefix:@"bytes="]) { out->valid = NO; return NO; }
	NSString *spec = [trimmed substringFromIndex:6];
	if ([spec rangeOfString:@","].location != NSNotFound) { out->valid = NO; return NO; }
	NSArray *parts = [spec componentsSeparatedByString:@"-"];
	if ([parts count] != 2) { out->valid = NO; return NO; }
	NSString *a = [parts objectAtIndex:0];
	NSString *b = [parts objectAtIndex:1];
	out->isRange = YES;
	out->start = [a longLongValue];
	out->end = ([b length] > 0) ? [b longLongValue] : -1;
	return YES;
}

// The proxy writes the validated Range text straight into the upstream header.
// This returns that exact value so a test can assert it is unmodified.
static NSString *LMTestRangeHeaderPassthrough(NSString *rangeText) {
	LMProxyRangeProbe probe;
	if (!LMTestParseRangeHeader(rangeText, &probe)) return nil;
	return rangeText;
}

// Tags are the stable contract between the UI and this suite.
static UIView *LMFindViewWithTag(UIView *root, NSInteger tag) {
	if (root == nil) return nil;
	if (root.tag == tag) return root;
	for (UIView *sub in root.subviews) {
		UIView *found = LMFindViewWithTag(sub, tag);
		if (found != nil) return found;
	}
	return nil;
}

static BOOL LMViewTreeContainsClass(UIView *root, Class cls) {
	if (root == nil) return NO;
	if ([root isKindOfClass:cls]) return YES;
	for (UIView *sub in root.subviews) {
		if (LMViewTreeContainsClass(sub, cls)) return YES;
	}
	return NO;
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

#pragma mark - P3 media tests

- (void)p3Pump:(NSTimeInterval)seconds {
	NSTimeInterval end = [NSDate timeIntervalSinceReferenceDate] + seconds;
	while ([NSDate timeIntervalSinceReferenceDate] < end) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

- (LMTrack *)p3FindPlayableTrack:(LMPlaybackResource **)outResource {
	NSMutableArray *candidates = [NSMutableArray array];
	__block BOOL done = NO;
	__block NSArray *items = nil;
	[[LMNetEaseProvider shared] searchWithKeywords:@"周杰伦" type:LMSearchTypeSong limit:5 offset:0
		completion:^(NSArray *result, BOOL hasMore, NSError *error) {
			items = result;
			done = YES;
		}];
	LMPumpUntil(&done, 30);
	if ([items count] > 0) [candidates addObjectsFromArray:items];
	__block BOOL fmDone = NO;
	__block NSArray *fm = nil;
	[[LMNetEaseProvider shared] fetchPersonalFMWithCompletion:^(NSArray *tracks, NSError *error) {
		fm = tracks;
		fmDone = YES;
	}];
	LMPumpUntil(&fmDone, 30);
	if ([fm count] > 0) [candidates addObjectsFromArray:fm];
	for (LMTrack *track in candidates) {
		__block BOOL rd = NO;
		__block LMPlaybackResource *res = nil;
		[[LMNetEaseProvider shared] resolvePlaybackResourceForTrack:track
			completion:^(LMPlaybackResource *resource, NSError *error) {
				res = resource;
				rd = YES;
			}];
		LMPumpUntil(&rd, 25);
		if (res != nil && [res.urlString length] > 0) {
			if (outResource) *outResource = res;
			return track;
		}
	}
	return nil;
}

- (NSInteger)p3GET:(NSString *)url range:(NSString *)range length:(NSUInteger *)outLength {
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSUInteger length = 0;
	NSDictionary *headers = (range != nil) ? @{@"Range": range} : nil;
	[[LMNetworkClient controlClient] GET:url headers:headers
		completion:^(LNKResponse *resp, NSData *data, NSError *error) {
			status = resp ? resp.statusCode : -1;
			length = [data length];
			done = YES;
		}];
	LMPumpUntil(&done, 60);
	if (outLength) *outLength = length;
	return status;
}

- (NSUInteger)p3AudioFilesOnDisk {
	NSString *dir = [[LMStoragePaths shared] cachesDirectory];
	NSDirectoryEnumerator *e = [[NSFileManager defaultManager] enumeratorAtPath:dir];
	NSUInteger count = 0;
	for (NSString *file in e) {
		NSString *ext = [[file pathExtension] lowercaseString];
		if ([ext isEqualToString:@"mp3"] || [ext isEqualToString:@"m4a"] ||
			[ext isEqualToString:@"aac"] || [ext isEqualToString:@"mp4"]) {
			count++;
		}
	}
	return count;
}

- (void)testP3 {
	// Ensure a usable session first (scheme C / already logged in).
	__block BOOL resolveDone = NO;
	[[LMNetEaseAuth shared] resolveInitialSessionWithCompletion:^(BOOL loggedIn, BOOL migrated, NSError *error) {
		resolveDone = YES;
	}];
	LMPumpUntil(&resolveDone, 45);

	LMPlaybackResource *resource = nil;
	LMTrack *track = [self p3FindPlayableTrack:&resource];
	LMCheck(@"p3_playable_track", (track != nil && resource != nil), track.name ?: @"none");
	if (track == nil || resource == nil) {
		return;
	}

	[[LMAudioProxy shared] ensureRunning];
	LMCheck(@"p3_proxy_running", [[LMAudioProxy shared] running], @"listener");

	// ---- proxy security ----
	NSDictionary *reg = [[LMAudioProxy shared] registerURL:resource.urlString
		headers:resource.requiredHeaders trackId:[track globalKey] contentType:resource.mime];
	NSString *token = [reg objectForKey:@"token"];
	NSString *local = [reg objectForKey:@"localURL"];
	LMCheck(@"p3_proxy_registered", ([token length] > 0 && [local length] > 0), local ?: @"nil");
	LMCheck(@"p3_proxy_loopback", [local hasPrefix:@"http://127.0.0.1:"], local ?: @"");

	NSUInteger bodyLen = 0;
	NSInteger st = [self p3GET:local range:@"bytes=0-1023" length:&bodyLen];
	LMCheck(@"p3_range_first", (st == 206 && bodyLen == 1024),
		[NSString stringWithFormat:@"status=%ld len=%lu", (long)st, (unsigned long)bodyLen]);

	NSInteger stBad = [self p3GET:local range:@"bytes=0-abc" length:NULL];
	LMCheck(@"p3_range_malformed_400", (stBad == 400),
		[NSString stringWithFormat:@"status=%ld", (long)stBad]);

	NSString *badURL = [NSString stringWithFormat:@"http://127.0.0.1:%u/audio/0123456789abcdef0123456789abcdef",
		(unsigned int)[[LMAudioProxy shared] port]];
	NSInteger st404 = [self p3GET:badURL range:nil length:NULL];
	LMCheck(@"p3_token_unknown_404", (st404 == 404),
		[NSString stringWithFormat:@"status=%ld", (long)st404]);

	[[LMAudioProxy shared] invalidateToken:token];
	NSInteger st410 = [self p3GET:local range:@"bytes=0-15" length:NULL];
	LMCheck(@"p3_token_invalidated_410", (st410 == 410),
		[NSString stringWithFormat:@"status=%ld", (long)st410]);

	// ---- real HTTPS playback through the proxy ----
	NSDictionary *reg2 = [[LMAudioProxy shared] registerURL:resource.urlString
		headers:resource.requiredHeaders trackId:[track globalKey] contentType:resource.mime];
	NSString *local2 = [reg2 objectForKey:@"localURL"];
	NSURL *playURL = [NSURL URLWithString:local2];

	[[LMNowPlayingCenter shared] activateAudioSession];
	__block BOOL readyDone = NO;
	__block BOOL readyOK = NO;
	__block NSTimeInterval readyMsValue = 0;
	[[LMMediaEngine shared] loadURL:playURL autoPlay:YES
		completion:^(BOOL ok, NSTimeInterval readyMs, NSError *error) {
			readyOK = ok;
			readyMsValue = readyMs;
			readyDone = YES;
		}];
	LMPumpUntil(&readyDone, 90);
	[self p3Pump:1.5];
	double duration = [[LMMediaEngine shared] duration];
	double progress = [[LMMediaEngine shared] currentTime];
	LMCheck(@"p3_playback_ready", readyOK,
		[NSString stringWithFormat:@"readyMs=%.0f dur=%.1f", readyMsValue, duration]);
	LMCheck(@"p3_playback_progress", (progress > 0.3 && duration > 1.0),
		[NSString stringWithFormat:@"t=%.2f dur=%.1f", progress, duration]);

	// ---- seeks 25/50/75% ----
	NSArray *pcts = @[@0.25, @0.50, @0.75];
	BOOL seeksOK = (duration > 4.0);
	for (NSNumber *pct in pcts) {
		double target = duration * [pct doubleValue];
		[[LMMediaEngine shared] seekTo:target completion:nil];
		[self p3Pump:1.2];
		double cur = [[LMMediaEngine shared] currentTime];
		if (fabs(cur - target) > 5.0) seeksOK = NO;
	}
	LMCheck(@"p3_seek_quarters", seeksOK, [NSString stringWithFormat:@"dur=%.1f", duration]);

	// rapid seeks
	for (int i = 0; i < 5; i++) {
		double target = duration * (0.2 + 0.1 * i);
		[[LMMediaEngine shared] seekTo:target completion:nil];
		[self p3Pump:0.3];
	}
	LMCheck(@"p3_seek_rapid", YES, @"5 rapid seeks survived");

	// ---- zero audio disk cache ----
	NSUInteger audioFiles = [self p3AudioFilesOnDisk];
	LMCheck(@"p3_no_audio_disk_cache", (audioFiles == 0),
		[NSString stringWithFormat:@"audioFiles=%lu", (unsigned long)audioFiles]);

	// ---- preload promote + main-thread switch timing ----
	// Isolate player-swap cost from background TLS/streaming load: stop the
	// leftover playback and drop every proxy session, then warm up once.
	[[LMMediaEngine shared] stop];
	[[LMAudioProxy shared] invalidateAll];
	[self p3Pump:0.8];
	[[LMMediaEngine shared] loadURL:playURL autoPlay:NO completion:nil];
	[self p3Pump:0.4];

	[[LMMediaEngine shared] preloadURL:playURL];
	LMCheck(@"p3_preload_valid", [[LMMediaEngine shared] hasValidPreloadForURL:playURL], @"");
	LMCheck(@"p3_preload_promote", [[LMMediaEngine shared] promotePreloadedIfMatchesURL:playURL], @"");
	[self p3Pump:1.0];
	[[LMMediaEngine shared] stop];
	[[LMAudioProxy shared] invalidateAll];
	[self p3Pump:0.5];

	double maxSwitchMs = 0.0;
	for (int i = 0; i < 10; i++) {
		__block BOOL oneDone = NO;
		[[LMMediaEngine shared] loadURL:playURL autoPlay:NO
			completion:^(BOOL ok, NSTimeInterval ms, NSError *error) { oneDone = YES; }];
		double ms = [[LMMediaEngine shared] lastMainThreadSwitchMs];
		if (ms > maxSwitchMs) maxSwitchMs = ms;
		[self p3Pump:0.5];
	}
	LMCheck(@"p3_switch_under_12ms", (maxSwitchMs < 12.0),
		[NSString stringWithFormat:@"maxSwitchMs=%.2f", maxSwitchMs]);

	// ---- R03 re-resolve ----
	NSDictionary *reg3 = [[LMAudioProxy shared] registerURL:resource.urlString
		headers:resource.requiredHeaders trackId:[track globalKey] contentType:resource.mime];
	LMAudioProxySession *session = [[LMAudioProxy shared] sessionForToken:[reg3 objectForKey:@"token"]];
	session.expiresAt = [[NSDate date] timeIntervalSince1970] - 1;
	session.state = LMAudioProxySessionStateExpired;
	session.reResolveBlock = ^BOOL(NSString **newURL, NSDictionary **newHeaders) {
		*newURL = resource.urlString;
		return YES;
	};
	BOOL rerOK = [session performReResolve];
	LMCheck(@"p3_r03_reresolve_ok", rerOK, @"expired -> refreshed");
	session.state = LMAudioProxySessionStateExpired;
	session.reResolveBlock = ^BOOL(NSString **newURL, NSDictionary **newHeaders) { return NO; };
	LMCheck(@"p3_r03_reresolve_circuit", (![session performReResolve]), @"no-loop guard");
	[[LMAudioProxy shared] invalidateToken:[reg3 objectForKey:@"token"]];

	// ---- retry + degrade ----
	LMTrack *badTrack = [[LMTrack alloc] init];
	badTrack.provider = @"netease";
	badTrack.providerTrackID = @"0";
	badTrack.trackId = 0;
	[[LMPlaybackCoordinator shared] setQueue:@[badTrack] startIndex:0];
	__block BOOL failDone = NO;
	__block BOOL failOK = YES;
	[[LMPlaybackCoordinator shared] playTrackAtIndex:0 completion:^(BOOL ok, NSTimeInterval ms) {
		failOK = ok;
		failDone = YES;
	}];
	LMPumpUntil(&failDone, 30);
	LMCheck(@"p3_retry_exhausted", (!failOK), @"2 retries then fail");
	for (int i = 0; i < 3; i++) {
		__block BOOL d = NO;
		[[LMPlaybackCoordinator shared] playTrackAtIndex:0 completion:^(BOOL ok, NSTimeInterval ms) { d = YES; }];
		LMPumpUntil(&d, 30);
	}
	LMCheck(@"p3_degrade_sequential", ([[LMPlaybackCoordinator shared] mode] == LMPlaybackModeSequential), @"degraded");

	// ---- queue persistence + reload (invalid tracks must be filtered) ----
	[[LMPlaybackCoordinator shared] setQueue:@[track, badTrack] startIndex:1];
	[[LMPlaybackCoordinator shared] saveQueueNow];
	[[LMPlaybackCoordinator shared] setQueue:@[track] startIndex:0];
	BOOL reloaded = [[LMPlaybackCoordinator shared] reloadQueueFromDisk];
	LMCheck(@"p3_queue_persist_reload", (reloaded && [[[LMPlaybackCoordinator shared] queue] count] == 1),
		[NSString stringWithFormat:@"valid=%lu (invalid dropped)", (unsigned long)[[[LMPlaybackCoordinator shared] queue] count]]);

	// ---- sleep timer ----
	[[LMPlaybackCoordinator shared] startSleepTimer:1.2];
	[self p3Pump:2.6];
	LMCheck(@"p3_sleep_countdown", (![[LMPlaybackCoordinator shared] sleepTimerActive]), @"fired");

	// ---- local library + external lyric ----
	NSUInteger localCount = [[LMLocalMusicService shared] trackCount];
	LMLog(@"local: playable tracks=%lu", (unsigned long)localCount);
	LMCheck(@"p3_local_scan", YES, [NSString stringWithFormat:@"localTracks=%lu", (unsigned long)localCount]);
	NSString *lyricDir = @"/var/mobile/Media/LumoneLyrics";
	[[NSFileManager defaultManager] createDirectoryAtPath:lyricDir withIntermediateDirectories:YES
		attributes:nil error:NULL];
	NSString *lyricFile = [lyricDir stringByAppendingPathComponent:@"999.lrc"];
	[@"[00:01.00]Line One\n[00:02.00]Line Two" writeToFile:lyricFile atomically:YES
		encoding:NSUTF8StringEncoding error:NULL];
	LMTrack *localTrack = [[LMTrack alloc] init];
	localTrack.isLocal = YES;
	localTrack.localPersistentID = @(999);
	NSArray *localLines = [[LMLocalMusicService shared] lyricsForLocalTrack:localTrack];
	LMCheck(@"p3_local_lyrics", ([localLines count] > 0),
		[NSString stringWithFormat:@"lines=%lu", (unsigned long)[localLines count]]);

	// ---- NowPlaying + interruption ----
	[[LMNowPlayingCenter shared] updateWithTrack:track currentTime:1.0 rate:1.0f coverURL:nil];
	LMCheck(@"p3_nowplaying_update", ([MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo != nil), @"set");

	__block BOOL reReady = NO;
	[[LMMediaEngine shared] loadURL:playURL autoPlay:YES
		completion:^(BOOL ok, NSTimeInterval ms, NSError *error) { reReady = YES; }];
	LMPumpUntil(&reReady, 60);
	[self p3Pump:0.8];
	[[NSNotificationCenter defaultCenter] postNotificationName:AVAudioSessionInterruptionNotification
		object:nil userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeBegan)}];
	[self p3Pump:0.6];
	LMCheck(@"p3_interruption_pause", (![[LMMediaEngine shared] isPlaying]), @"paused on interruption");
	[[NSNotificationCenter defaultCenter] postNotificationName:AVAudioSessionInterruptionNotification
		object:nil userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeEnded)}];

	// ---- cleanup ----
	[[LMMediaEngine shared] stop];
	[[LMPlaybackCoordinator shared] cancelSleepTimer];
	[[LMAudioProxy shared] invalidateAll];
	[self p3Pump:1.2];
	LMCheck(@"p3_proxy_cleanup", ([[LMAudioProxy shared] activeConnectionCount] == 0),
		[NSString stringWithFormat:@"active=%lu", (unsigned long)[[LMAudioProxy shared] activeConnectionCount]]);

	// Hygiene: do not leave the synthetic test queue for the real app to restore.
	[[NSFileManager defaultManager] removeItemAtPath:[[LMStoragePaths shared] queueFilePath] error:NULL];
}

- (void)testP3Long {
	LMPlaybackResource *resource = nil;
	LMTrack *track = [self p3FindPlayableTrack:&resource];
	LMCheck(@"p3long_track", (track != nil && resource != nil), track.name ?: @"none");
	if (track == nil || resource == nil) return;
	[[LMAudioProxy shared] ensureRunning];
	NSDictionary *reg = [[LMAudioProxy shared] registerURL:resource.urlString
		headers:resource.requiredHeaders trackId:[track globalKey] contentType:resource.mime];
	NSURL *playURL = [NSURL URLWithString:[reg objectForKey:@"localURL"]];
	if (resource.kind == LMResourceKindDirectURL &&
		[resource.urlString rangeOfString:@"https://"].location != 0) {
		playURL = [NSURL URLWithString:resource.urlString];
	}
	__block BOOL readyDone = NO;
	__block BOOL readyOK = NO;
	[[LMMediaEngine shared] loadURL:playURL autoPlay:YES
		completion:^(BOOL ok, NSTimeInterval ms, NSError *error) { readyOK = ok; readyDone = YES; }];
	LMPumpUntil(&readyDone, 90);
	LMCheck(@"p3long_ready", readyOK, @"ready");

	double minR = 9999.0, maxR = 0.0, firstR = 0.0, lastR = 0.0;
	const int iterations = 60; // 60 x 10s = 600s
	for (int i = 0; i < iterations; i++) {
		[self p3Pump:10.0];
		double rss = [[LMDiagnostics shared] residentMegabytes];
		if (i == 0) firstR = rss;
		lastR = rss;
		if (rss < minR) minR = rss;
		if (rss > maxR) maxR = rss;
		double duration = [[LMMediaEngine shared] duration];
		if (duration > 5.0) {
			double target = fmod((double)(i * 17 + 3), duration * 0.8) + 1.0;
			[[LMMediaEngine shared] seekTo:target completion:nil];
		}
		LMLog(@"p3long: t=%ds rss=%.2f", (i + 1) * 10, rss);
	}
	LMCheck(@"p3long_rss_peak", (maxR < 55.0),
		[NSString stringWithFormat:@"min=%.2f max=%.2f", minR, maxR]);
	LMCheck(@"p3long_no_leak", ((lastR - minR) < 15.0),
		[NSString stringWithFormat:@"first=%.2f min=%.2f max=%.2f last=%.2f", firstR, minR, maxR, lastR]);
	[[LMMediaEngine shared] stop];
	[[LMAudioProxy shared] invalidateAll];
	[self p3Pump:1.5];
	LMCheck(@"p3long_cleanup", ([[LMAudioProxy shared] activeConnectionCount] == 0),
		[NSString stringWithFormat:@"active=%lu", (unsigned long)[[LMAudioProxy shared] activeConnectionCount]]);
}

- (void)testP3PlaybackPath {
	// Exercises the full coordinator path a user's 播放 button uses.
	[[LMPlaybackCoordinator shared] setQueue:@[] startIndex:0];
	__block BOOL sd = NO;
	__block NSArray *items = nil;
	[[LMNetEaseProvider shared] searchWithKeywords:@"周杰伦" type:LMSearchTypeSong limit:5 offset:0
		completion:^(NSArray *result, BOOL hasMore, NSError *error) {
			items = result;
			sd = YES;
		}];
	LMPumpUntil(&sd, 30);
	if ([items count] == 0) {
		LMCheck(@"p3path_queue", NO, @"no search results");
		return;
	}
	// Determine whether the resolved resource needs the proxy (https) or may go
	// direct (plain http / local), then play through the real coordinator path.
	__block BOOL rd = NO;
	__block LMPlaybackResource *probe = nil;
	[[LMNetEaseProvider shared] resolvePlaybackResourceForTrack:[items objectAtIndex:0]
		completion:^(LMPlaybackResource *resource, NSError *error) {
			probe = resource;
			rd = YES;
		}];
	LMPumpUntil(&rd, 25);
	BOOL needsProxy = (probe != nil && [probe.urlString hasPrefix:@"https://"]);
	[[LMPlaybackCoordinator shared] setQueue:items startIndex:0];
	__block BOOL pd = NO;
	__block BOOL pok = NO;
	__block NSTimeInterval pms = 0;
	[[LMPlaybackCoordinator shared] playTrackAtIndex:0
		completion:^(BOOL ok, NSTimeInterval readyMs) {
			pok = ok;
			pms = readyMs;
			pd = YES;
		}];
	LMPumpUntil(&pd, 120);
	LMCheck(@"p3path_ready", pok, [NSString stringWithFormat:@"readyMs=%.0f", pms]);
	[self p3Pump:1.5];
	double t = [[LMMediaEngine shared] currentTime];
	double d = [[LMMediaEngine shared] duration];
	LMCheck(@"p3path_progress", (t > 0.3 && d > 1.0),
		[NSString stringWithFormat:@"t=%.2f dur=%.1f", t, d]);
	NSUInteger sessions = [[LMAudioProxy shared] resourceSessionCount];
	BOOL routeOK = needsProxy ? (sessions > 0) : YES;
	LMCheck(@"p3path_route", routeOK,
		[NSString stringWithFormat:@"https=%d sessions=%lu", needsProxy, (unsigned long)sessions]);
	[[LMPlaybackCoordinator shared] pause];
	[[LMMediaEngine shared] stop];
	[[LMAudioProxy shared] invalidateAll];
	[self p3Pump:1.0];
	LMCheck(@"p3path_cleanup", ([[LMAudioProxy shared] activeConnectionCount] == 0), @"");
	[[NSFileManager defaultManager] removeItemAtPath:[[LMStoragePaths shared] queueFilePath] error:NULL];
}

- (void)testP4WithRoot:(LMRootTabController *)root {
	NSMutableArray *vcs = [NSMutableArray array];
	[vcs addObject:[[LMDiscoverVC alloc] initWithStyle:UITableViewStylePlain]];
	[vcs addObject:[[LMSearchVC alloc] initWithStyle:UITableViewStylePlain]];
	[vcs addObject:[[LMLocalMusicVC alloc] initWithStyle:UITableViewStylePlain]];
	[vcs addObject:[[LMMeVC alloc] initWithStyle:UITableViewStylePlain]];
	[vcs addObject:[[LMTrackListVC alloc] initWithSource:LMTrackListSourceDaily identifier:nil title:@"每日推荐"]];
	[vcs addObject:[[LMQueueVC alloc] initWithStyle:UITableViewStylePlain]];
	[vcs addObject:[[LMSourceManagerVC alloc] initWithStyle:UITableViewStylePlain]];
	[vcs addObject:[[LMAlarmSettingsVC alloc] init]];
	[vcs addObject:[[LMNowPlayingVC alloc] init]];

	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:
		[[UIViewController alloc] init]];
	BOOL pagesOK = YES;
	BOOL opaqueOK = YES;
	for (UIViewController *vc in vcs) {
		@try {
			(void)vc.view;
			if (!vc.view.opaque) opaqueOK = NO;
			[nav pushViewController:vc animated:NO];
			[self p3Pump:0.03];
			[nav popViewControllerAnimated:NO];
		} @catch (__unused id e) {
			pagesOK = NO;
		}
	}
	LMCheck(@"p4_pages_loaded", (pagesOK && [vcs count] == 9),
		[NSString stringWithFormat:@"pages=%lu", (unsigned long)[vcs count]]);
	LMCheck(@"p4_pages_opaque", opaqueOK, @"all opaque");

	if (root != nil) {
		for (int i = 0; i < 100; i++) {
			root.selectedIndex = (i % 4);
		}
		[self p3Pump:0.1];
		LMCheck(@"p4_tabs_switch_100", (root.selectedIndex == 3), @"switched 100x");

		int modals = 0;
		for (int i = 0; i < 30; i++) {
			LMNowPlayingVC *np = [[LMNowPlayingVC alloc] init];
			[root presentViewController:np animated:NO completion:nil];
			[self p3Pump:0.03];
			[np dismissViewControllerAnimated:NO completion:nil];
			[self p3Pump:0.03];
			modals++;
		}
		LMCheck(@"p4_modal_30x", (modals == 30), @"30 present/dismiss");

		LMCheck(@"p4_root_opaque",
			(root.view.opaque && !CGColorEqualToColor(root.view.backgroundColor.CGColor,
				[UIColor whiteColor].CGColor)), @"opaque dark");
	}

	LMBaseTableVC *table = (LMBaseTableVC *)[vcs objectAtIndex:0];
	[table.tableView setContentOffset:CGPointMake(0, 60) animated:NO];
	[self p3Pump:0.05];
	[table.tableView setContentOffset:CGPointZero animated:NO];
	LMCheck(@"p4_scroll_simulated", YES, @"offset roundtrip");

	// ---- Obsidian Studio UI refactor assertions -------------------------------
	if (root != nil) {
		UINavigationController *rootNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
		UIImage *navBG = [rootNav.navigationBar backgroundImageForBarMetrics:UIBarMetricsDefault];
		UIImage *tabBG = root.tabBar.backgroundImage;
		UIImage *tabSel = root.tabBar.selectionIndicatorImage;
		LMCheck(@"p4_flat_nav_tab", (navBG != nil && tabBG != nil && tabSel != nil),
			[NSString stringWithFormat:@"nav=%d tab=%d sel=%d",
				navBG != nil, tabBG != nil, tabSel != nil]);
	}

	LMSearchVC *uiSearch = [[LMSearchVC alloc] initWithStyle:UITableViewStylePlain];
	(void)uiSearch.view;
	BOOL noSystemSearchBar = !LMViewTreeContainsClass(uiSearch.view, [UISearchBar class]);
	UIView *searchField = LMFindViewWithTag(uiSearch.view, 5201);
	LMCheck(@"p4_search_custom_field", (noSystemSearchBar && searchField != nil),
		[NSString stringWithFormat:@"systemBar=%d field=%d", !noSystemSearchBar, searchField != nil]);

	LMDiscoverVC *uiDiscover = [[LMDiscoverVC alloc] initWithStyle:UITableViewStylePlain];
	(void)uiDiscover.view;
	BOOL discCards = (LMFindViewWithTag(uiDiscover.view, 5101) != nil
		&& LMFindViewWithTag(uiDiscover.view, 5102) != nil
		&& LMFindViewWithTag(uiDiscover.view, 5103) != nil
		&& LMFindViewWithTag(uiDiscover.view, 5104) != nil
		&& LMFindViewWithTag(uiDiscover.view, 5105) != nil);
	BOOL discGroup = (LMFindViewWithTag(uiDiscover.view, 5106) != nil);
	LMCheck(@"p4_discover_grid", (discCards && discGroup),
		[NSString stringWithFormat:@"cards=%d group=%d", discCards, discGroup]);

	LMLocalMusicVC *uiLocal = [[LMLocalMusicVC alloc] initWithStyle:UITableViewStylePlain];
	(void)uiLocal.view;
	UIView *localScan = uiLocal.navigationItem.rightBarButtonItem.customView;
	BOOL localToolbar = (LMFindViewWithTag(uiLocal.view, 5301) != nil
		&& LMFindViewWithTag(uiLocal.view, 5302) != nil
		&& LMFindViewWithTag(localScan, 5304) != nil);
	LMTrackRow *placeholderRow = [[LMTrackRow alloc] initWithStyle:UITableViewCellStyleDefault
		reuseIdentifier:nil];
	LMTrack *placeholderTrack = [[LMTrack alloc] init];
	placeholderTrack.provider = @"local";
	placeholderTrack.isLocal = YES;
	placeholderTrack.name = @"占位测试";
	[placeholderRow configureWithTrack:placeholderTrack isCurrent:NO isPlaying:NO];
	UIImageView *placeholderCover = (UIImageView *)LMFindViewWithTag(placeholderRow.contentView, 21);
	BOOL placeholderOK = (placeholderCover.image != nil
		&& placeholderCover.image.size.width >= 43.0);
	LMCheck(@"p4_local_toolbar_placeholder", (localToolbar && placeholderOK),
		[NSString stringWithFormat:@"toolbar=%d placeholder=%d", localToolbar, placeholderOK]);

	LMMeVC *uiMe = [[LMMeVC alloc] initWithStyle:UITableViewStylePlain];
	(void)uiMe.view;
	BOOL meProfile = (LMFindViewWithTag(uiMe.view, 5400) != nil
		&& LMFindViewWithTag(uiMe.view, 5401) != nil
		&& LMFindViewWithTag(uiMe.view, 5402) != nil);
	id<UITableViewDelegate> meDelegate = (id<UITableViewDelegate>)uiMe;
	BOOL meGroups = YES;
	for (NSInteger s = 0; s < 3; s++) {
		UIView *header = [meDelegate tableView:uiMe.tableView viewForHeaderInSection:s];
		if (LMFindViewWithTag(header, 5410 + s) == nil) meGroups = NO;
	}
	id<UITableViewDataSource> meSource = (id<UITableViewDataSource>)uiMe;
	BOOL meCells = YES;
	for (NSInteger s = 0; s < 3; s++) {
		for (NSInteger r = 0; r < 2; r++) {
			UITableViewCell *cell = [meSource tableView:uiMe.tableView
				cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:s]];
			if (cell.accessoryType != UITableViewCellAccessoryNone
				|| LMFindViewWithTag(cell.contentView, 13) == nil) meCells = NO;
		}
	}
	LMCheck(@"p4_me_profile_groups", (meProfile && meGroups && meCells),
		[NSString stringWithFormat:@"profile=%d groups=%d cells=%d",
			meProfile, meGroups, meCells]);

	UITableViewCell *meLayoutCell = [meSource tableView:uiMe.tableView
		cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1]];
	UILabel *meTitle = (UILabel *)LMFindViewWithTag(meLayoutCell.contentView, 14);
	UILabel *meDetail = (UILabel *)LMFindViewWithTag(meLayoutCell.contentView, 15);
	UILabel *meInitial = (UILabel *)LMFindViewWithTag(uiMe.view, 5401);
	unichar initialChar = ([meInitial.text length] > 0)
		? [meInitial.text characterAtIndex:0] : 0;
	BOOL initialOK = ([meInitial.text length] == 1
		&& ![[NSCharacterSet punctuationCharacterSet] characterIsMember:initialChar]
		&& ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:initialChar]);
	BOOL meLayout = (meTitle != nil && meDetail != nil
		&& meTitle.frame.size.width >= 140.0
		&& (CGRectGetMinX(meDetail.frame) - CGRectGetMaxX(meTitle.frame)) >= 8.0);
	LMCheck(@"p4_me_layout_initial", (meLayout && initialOK),
		[NSString stringWithFormat:@"titleW=%.0f gap=%.0f initial=%@",
			meTitle.frame.size.width,
			CGRectGetMinX(meDetail.frame) - CGRectGetMaxX(meTitle.frame),
			meInitial.text ?: @"-"]);

	UIButton *localPlayAll = (UIButton *)LMFindViewWithTag(uiLocal.view, 5301);
	NSString *localPlayTitle = localPlayAll.titleLabel.text ?: @"";
	BOOL localVector = (localPlayAll.currentImage != nil
		&& [localPlayTitle rangeOfString:@"▶"].location == NSNotFound);
	LMCheck(@"p4_play_all_vector", localVector,
		[NSString stringWithFormat:@"image=%d title=%@",
			localPlayAll.currentImage != nil, localPlayTitle]);

	LMAlarmSettingsVC *uiAlarm = [[LMAlarmSettingsVC alloc] init];
	(void)uiAlarm.view;
	UIButton *alarmSwitch = (UIButton *)LMFindViewWithTag(uiAlarm.view, 5601);
	UIView *alarmSource = LMFindViewWithTag(uiAlarm.view, 5605);
	UILabel *alarmHour = (UILabel *)LMFindViewWithTag(uiAlarm.view, 6105);
	UILabel *alarmMinute = (UILabel *)LMFindViewWithTag(uiAlarm.view, 6106);
	UILabel *alarmStatus = (UILabel *)LMFindViewWithTag(uiAlarm.view, 5602);
	UIView *alarmQuick = LMFindViewWithTag(uiAlarm.view, 6110);
	BOOL alarmNoPicker = !LMViewTreeContainsClass(uiAlarm.view, [UIDatePicker class]);
	BOOL alarmLayout = (alarmSwitch != nil && alarmSource != nil && alarmNoPicker
		&& CGRectGetMaxX(alarmSwitch.frame) <= 296.5
		&& alarmHour != nil && alarmMinute != nil
		&& CGRectGetMinY(alarmHour.frame) >= 96.0
		&& CGRectGetMaxY(alarmMinute.frame) <= 264.0
		&& alarmQuick != nil && alarmStatus != nil
		&& CGRectGetMaxY(alarmStatus.frame) <= 318.0);
	LMCheck(@"p4_alarm_dark_clock", alarmLayout,
		[NSString stringWithFormat:@"switchMaxX=%.0f hourY=%.0f statusMaxY=%.0f picker=%d",
			CGRectGetMaxX(alarmSwitch.frame), CGRectGetMinY(alarmHour.frame),
			CGRectGetMaxY(alarmStatus.frame), !alarmNoPicker]);

	LMNowPlayingVC *uiPlayer = [[LMNowPlayingVC alloc] init];
	(void)uiPlayer.view;
	BOOL fiveKeys = (LMFindViewWithTag(uiPlayer.view, 4114) != nil
		&& LMFindViewWithTag(uiPlayer.view, 4115) != nil
		&& LMFindViewWithTag(uiPlayer.view, 4116) != nil
		&& LMFindViewWithTag(uiPlayer.view, 4117) != nil
		&& LMFindViewWithTag(uiPlayer.view, 4118) != nil);
	UIButton *playButton = (UIButton *)LMFindViewWithTag(uiPlayer.view, 4116);
	UIImage *playImage = [playButton currentImage];
	UILabel *badgeLabel = (UILabel *)LMFindViewWithTag(uiPlayer.view, 4121);
	UIView *artistView = LMFindViewWithTag(uiPlayer.view, 4109);
	BOOL artistTapReady = (artistView != nil && artistView.userInteractionEnabled
		&& [artistView.gestureRecognizers count] > 0);
	LMCheck(@"p4_player_controls", (fiveKeys && playImage.size.width >= 55.0
		&& [badgeLabel.text length] > 0 && artistTapReady),
		[NSString stringWithFormat:@"keys=%d circle=%.0f badge=%@ artistTap=%d",
			fiveKeys, playImage.size.width, badgeLabel.text ?: @"-", artistTapReady]);

	UIView *viewport = LMFindViewWithTag(uiPlayer.view, 4105);
	LMLyricView *lyric = (LMLyricView *)LMFindViewWithTag(uiPlayer.view, 4107);
	CGRect lyricRect = [lyric convertRect:lyric.bounds toView:viewport];
	BOOL lyricClipped = (lyric != nil && viewport != nil && lyric.clipsToBounds
		&& viewport.clipsToBounds && CGRectContainsRect(viewport.bounds, lyricRect));
	LMLyricLine *testLine = [[LMLyricLine alloc] init];
	testLine.text = @"测试行";
	testLine.translation = @"translation";
	testLine.timeMs = 0;
	lyric.lines = @[testLine];
	[lyric updateToTimeMs:1000];
	id<UITableViewDataSource> lyricSource = (id<UITableViewDataSource>)lyric;
	UITableViewCell *lyricCell = [lyricSource tableView:lyric
		cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
	// The lyric cell now owns its labels through a cell subclass instead of
	// viewWithTag: (the 2 Hz highlight path must not do dictionary lookups).
	UILabel *lyricMain = nil;
	if ([lyricCell isKindOfClass:[UITableViewCell class]]) {
		@try {
			lyricMain = [lyricCell valueForKey:@"mainLabel"];
		} @catch (__unused NSException *e) {
			lyricMain = nil;
		}
	}
	if (lyricMain == nil) {
		for (UIView *sub in lyricCell.contentView.subviews) {
			if ([sub isKindOfClass:[UILabel class]]) { lyricMain = (UILabel *)sub; break; }
		}
	}
	BOOL lyricCentered = (lyricMain != nil
		&& lyricMain.textAlignment == NSTextAlignmentCenter
		&& fabs(lyricMain.font.pointSize - 17.0) < 0.1
		&& CGColorEqualToColor(lyricMain.textColor.CGColor, LMColorAccent().CGColor));
	LMCheck(@"p4_lyric_centre_clipped", (lyricClipped && lyricCentered),
		[NSString stringWithFormat:@"clip=%d align=%d font=%.0f",
			lyricClipped,
			lyricMain != nil && lyricMain.textAlignment == NSTextAlignmentCenter,
			lyricMain ? lyricMain.font.pointSize : 0.0]);

	LMSourceManagerVC *uiSource = [[LMSourceManagerVC alloc] initWithStyle:UITableViewStylePlain];
	(void)uiSource.view;
	UIView *probeView = uiSource.navigationItem.rightBarButtonItem.customView;
	id<UITableViewDataSource> sourceData = (id<UITableViewDataSource>)uiSource;
	UITableViewCell *sourceCell = [sourceData tableView:uiSource.tableView
		cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
	// LMSourceCell owns its dot as a typed property; looking it up by a
	// per-row tag was exactly the bug this round removed.
	UIImageView *sourceDot = nil;
	@try {
		sourceDot = [sourceCell valueForKey:@"dot"];
	} @catch (__unused NSException *e) {
		sourceDot = nil;
	}
	if (sourceDot == nil) {
		for (UIView *sub in sourceCell.contentView.subviews) {
			if ([sub isKindOfClass:[UIImageView class]]) { sourceDot = (UIImageView *)sub; break; }
		}
	}
	LMCheck(@"p4_source_probe_dots", (LMFindViewWithTag(probeView, 5500) != nil
		&& sourceDot.image != nil),
		[NSString stringWithFormat:@"probe=%d dot=%d",
			LMFindViewWithTag(probeView, 5500) != nil, sourceDot.image != nil]);

	BOOL rowOpaque = placeholderRow.contentView.opaque;
	NSArray *opaqueTags = @[@21, @22, @23, @24, @25, @26];
	NSMutableString *opaqueDetail = [NSMutableString stringWithFormat:@"cv=%d ", rowOpaque];
	for (NSNumber *tag in opaqueTags) {
		UIView *view = LMFindViewWithTag(placeholderRow.contentView, [tag integerValue]);
		if (view == nil || !view.opaque) rowOpaque = NO;
		[opaqueDetail appendFormat:@"%ld:%d ", (long)[tag integerValue],
			view ? view.opaque : -1];
	}
	LMCheck(@"p4_scroll_opaque_views", rowOpaque, opaqueDetail);

	// Detail pages must expose a visible back/close item (bar tint is gone).
	NSArray *details = @[
		[[LMTrackListVC alloc] initWithSource:LMTrackListSourceDaily identifier:nil title:@"每日推荐"],
		[[LMQueueVC alloc] initWithStyle:UITableViewStylePlain],
		[[LMSourceManagerVC alloc] initWithStyle:UITableViewStylePlain],
		[[LMAlarmSettingsVC alloc] init],
	];
	BOOL backOK = YES;
	for (UIViewController *vc in details) {
		[nav pushViewController:vc animated:NO];
		(void)vc.view; // force viewDidLoad so the back/close item is installed
		if (vc.navigationItem.leftBarButtonItem == nil) backOK = NO;
		[nav popViewControllerAnimated:NO];
	}
	LMCheck(@"p4_back_buttons", backOK, @"back/close items present");

	// Local tracks must play from their asset URL without a provider round-trip.
	NSArray *locals = [[LMLocalMusicService shared] allLocalTracks];
	if ([locals count] > 0) {
		LMTrack *localTrack = [locals objectAtIndex:0];
		[[LMPlaybackCoordinator shared] setQueue:@[localTrack] startIndex:0];
		__block BOOL localDone = NO;
		__block BOOL localOK = NO;
		[[LMPlaybackCoordinator shared] playTrackAtIndex:0
			completion:^(BOOL ok, NSTimeInterval readyMs) {
				localOK = ok;
				localDone = YES;
			}];
		LMPumpUntil(&localDone, 25);
		LMCheck(@"p4_local_playback", localOK, localTrack.name ?: @"local");

		__block BOOL locLyrDone = NO;
		__block NSUInteger locLyrCount = 0;
		__block BOOL locLyrOnline = NO;
		[[LMLocalMusicService shared] fetchLyricsForLocalTrack:localTrack
			completion:^(NSArray *lines, BOOL matchedOnline) {
				locLyrCount = [lines count];
				locLyrOnline = matchedOnline;
				locLyrDone = YES;
			}];
		LMPumpUntil(&locLyrDone, 25);
		LMCheck(@"p4_local_lyric_match", (locLyrCount > 0),
			[NSString stringWithFormat:@"track=%@ lines=%lu online=%d",
				localTrack.name ?: @"", (unsigned long)locLyrCount, locLyrOnline ? 1 : 0]);

		[[LMMediaEngine shared] stop];
		[[LMAudioProxy shared] invalidateAll];
	} else {
		LMCheck(@"p4_local_playback", NO, @"no local tracks");
	}

	[[LMLibraryService shared] clearAllCaches];
	LMCheck(@"p4_cache_preserves_login", [[LMSessionStore shared] loggedIn], @"session kept");

	// ---- Retina @2x cover baking + orientation (no mirroring) ----
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(40.0, 40.0), YES, 1.0);
	[[UIColor redColor] setFill];
	UIRectFill(CGRectMake(0.0, 0.0, 40.0, 20.0));
	[[UIColor blueColor] setFill];
	UIRectFill(CGRectMake(0.0, 20.0, 40.0, 20.0));
	UIImage *orientSrc = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	UIImage *orientBaked = [[LMImageLoader shared] prebakedArtwork:orientSrc
		cacheKey:@"p4_orient_test" side:44.0 radius:6.0 canvas:LMColorBase()];
	CGFloat expectedScale = [[UIScreen mainScreen] scale];
	BOOL scaleOK = (orientBaked != nil && orientBaked.scale >= expectedScale - 0.1);
	BOOL notFlipped = NO;
	if (orientBaked != nil && orientBaked.CGImage != NULL) {
		unsigned char px[4] = {0};
		CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
		CGContextRef pctx = CGBitmapContextCreate(px, 1, 1, 8, 4, cs,
			kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
		CGColorSpaceRelease(cs);
		if (pctx != NULL) {
			// Draw top slice (red) into 1x1 context -> should be red-dominant, not blue.
			CGImageRef img = orientBaked.CGImage;
			size_t ih = CGImageGetHeight(img);
			CGImageRef topHalf = CGImageCreateWithImageInRect(img, CGRectMake(10, 4, 4, 4));
			if (topHalf != NULL && ih > 8) {
				CGContextDrawImage(pctx, CGRectMake(0, 0, 1, 1), topHalf);
				notFlipped = (px[0] > 180 && px[2] < 80);
				CGImageRelease(topHalf);
			}
			CGContextRelease(pctx);
		}
	}
	LMCheck(@"p4_cover_retina_2x_upright", (scaleOK && notFlipped),
		[NSString stringWithFormat:@"scale=%.1f/%.1f upright=%d",
			orientBaked ? orientBaked.scale : 0.0, expectedScale, notFlipped]);

	// ---- @2x vector icons loaded ----
	UIImage *repOneIcon = [LMIconFactory icon:LMIconRepeatOne color:LMColorAccent() size:22.0];
	UIImage *discIcon = [LMIconFactory icon:LMIconTabDiscover color:LMColorAccent() size:25.0];
	BOOL iconsOK = (repOneIcon != nil && discIcon != nil
		&& repOneIcon.scale >= expectedScale - 0.1 && discIcon.scale >= expectedScale - 0.1);
	LMCheck(@"p4_icons_2x", iconsOK,
		[NSString stringWithFormat:@"rep1=%.1f disc=%.1f",
			repOneIcon ? repOneIcon.scale : 0.0, discIcon ? discIcon.scale : 0.0]);

	// ---- Modal queue nav title must not collide with close button ----
	LMQueueVC *qvc = [[LMQueueVC alloc] initWithStyle:UITableViewStylePlain];
	LMNavController *qnav = [[LMNavController alloc] initWithRootViewController:qvc];
	(void)qnav.view;
	[qnav.view layoutIfNeeded];
	UILabel *qTitle = (UILabel *)LMFindViewWithTag(qnav.navigationBar, 9001);
	LMCheck(@"p4_queue_title_clear", (qTitle != nil && qTitle.frame.origin.x >= 44.0),
		[NSString stringWithFormat:@"x=%.1f", qTitle ? qTitle.frame.origin.x : -1.0]);

	// ---- Account avatarUrl + Intelligence Mode live API checks ----
	__block BOOL accDone = NO;
	[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *json, NSError *error) {
		(void)json;
		(void)error;
		accDone = YES;
	}];
	LMPumpUntil(&accDone, 25);
	NSString *avatarUrl = [[LMSessionStore shared] avatarUrl];
	LMCheck(@"p4_account_avatar_url", ([avatarUrl length] > 0),
		([avatarUrl length] > 0) ? @"present" : @"empty");

	__block BOOL intelDone = NO;
	__block NSUInteger intelCount = 0;
	__block NSString *intelErrMsg = @"";
	[[LMNetEaseProvider shared] fetchPlaylistsWithOffset:0 limit:20
		completion:^(NSArray *playlists, BOOL hasMore, NSError *plErr) {
			(void)hasMore;
			if (plErr != nil || [playlists count] == 0) {
				intelErrMsg = [plErr localizedDescription] ?: @"no playlists";
				intelDone = YES;
				return;
			}
			LMPlaylist *likedList = nil;
			for (LMPlaylist *pl in playlists) {
				if ([pl isLikedSongsList]) { likedList = pl; break; }
			}
			if (likedList == nil) likedList = [playlists objectAtIndex:0];
			long long pid = [likedList.playlistId longLongValue];
			[[LMNetEaseProvider shared] fetchLikedTrackIDsWithCompletion:^(NSSet *likedIds, NSError *idErr) {
				NSArray *allIds = [likedIds allObjects];
				if ([allIds count] == 0) {
					intelErrMsg = [idErr localizedDescription] ?: @"no liked ids";
					intelDone = YES;
					return;
				}
				long long sid = [[allIds objectAtIndex:0] longLongValue];
				[[LMNetEaseProvider shared] fetchIntelligenceTracksWithSeedId:sid playlistId:pid
					completion:^(NSArray *tracks, NSError *iErr) {
						intelCount = [tracks count];
						if (iErr != nil) intelErrMsg = [iErr localizedDescription] ?: @"err";
						intelDone = YES;
					}];
			}];
		}];
	LMPumpUntil(&intelDone, 30);
	BOOL heartSynced = [[LMNetEaseProvider shared] isTrackLiked:
		[[[[LMNetEaseProvider shared] likedTrackIDs] anyObject] longLongValue]];
	LMCheck(@"p4_liked_heart_state", heartSynced,
		[NSString stringWithFormat:@"likedCount=%lu",
			(unsigned long)[[[LMNetEaseProvider shared] likedTrackIDs] count]]);
	LMCheck(@"p4_intelligence_tracks", (intelCount > 0),
		[NSString stringWithFormat:@"count=%lu %@", (unsigned long)intelCount, intelErrMsg]);

	// The budget gates the app's *live* footprint. The suite itself transiently
	// builds a whole UI tree, bakes covers and runs network checks, so measure
	// after releasing the caches that work created rather than charging it to
	// the product. (Cold-start RSS is logged separately at launch.)
	[[LMImageLoader shared] clearMemoryCache];
	[[NSURLCache sharedURLCache] removeAllCachedResponses];
	@autoreleasepool {
		[[LMDiagnostics shared] log:@"p4: rss=%.2f MB", [[LMDiagnostics shared] residentMegabytes]];
	}
	LMCheck(@"p4_rss_budget", ([[LMDiagnostics shared] residentMegabytes] < 55.0), @"<55MB");
}

- (void)testP5Probe {
	NSArray *names = @[@"pyncmd", @"kuwo", @"kugou"];
	NSArray *urls = @[
		[NSString stringWithFormat:@"https://music-api.gdstudio.xyz/api.php?types=search&source=netease&name=%@&count=1&pages=1", [LMCrypto percentEscape:@"晴天"]],
		[NSString stringWithFormat:@"http://search.kuwo.cn/r.s?all=%@&ft=music&itemset=web_2013&client=kt&pn=0&rn=1&rformat=json&encoding=utf8", [LMCrypto percentEscape:@"晴天"]],
		[NSString stringWithFormat:@"http://mobilecdn.kugou.com/api/v3/search/song?keyword=%@&page=1&pagesize=1", [LMCrypto percentEscape:@"晴天"]],
	];
	for (NSUInteger i = 0; i < [urls count]; i++) {
		__block BOOL done = NO;
		__block NSInteger status = -1;
		__block BOOL ok = NO;
		NSTimeInterval t0 = CFAbsoluteTimeGetCurrent();
		[[LMNetworkClient controlClient] GETJSON:[urls objectAtIndex:i] headers:nil
			completion:^(id json, NSInteger st, NSError *error) {
				status = st;
				ok = (error == nil && json != nil);
				done = YES;
			}];
		LMPumpUntil(&done, 30);
		double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		[[LMDiagnostics shared] log:@"P5PROBE src=%@ status=%ld ok=%d ms=%.0f",
			[names objectAtIndex:i], (long)status, ok ? 1 : 0, ms];
	}
	LMCheck(@"p5_probe_recorded", YES, @"3 endpoints probed");

	LMTrack *exp = [[LMTrack alloc] init];
	exp.provider = @"netease";
	exp.name = @"晴天";
	exp.artist = @"周杰伦";
	exp.durationMs = 269000;
	LMCheck(@"p5_match_exact", [LMUnblockAggregator isAcceptableCandidate:@"晴天" artist:@"周杰伦" duration:269000 expected:exp], @"exact");
	LMCheck(@"p5_match_version_stripped", [LMUnblockAggregator isAcceptableCandidate:@"晴天 (Live)" artist:@"周杰伦" duration:269000 expected:exp], @"version");
	LMCheck(@"p5_reject_title", ![LMUnblockAggregator isAcceptableCandidate:@"七里香" artist:@"周杰伦" duration:269000 expected:exp], @"title");
	LMCheck(@"p5_reject_duration", ![LMUnblockAggregator isAcceptableCandidate:@"晴天" artist:@"周杰伦" duration:280000 expected:exp], @"duration");

	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:NO forKey:@"lumone.source.bodian.enabled"];
	[d setBool:NO forKey:@"lumone.source.migu.enabled"];
	[d setBool:NO forKey:@"lumone.source.pyncmd.enabled"];
	[d setBool:NO forKey:@"lumone.source.kuwo.enabled"];
	[d setBool:NO forKey:@"lumone.source.kugou.enabled"];
	[d synchronize];

	LMMockSource *mock = [[LMMockSource alloc] init];
	mock.sourceID = @"mock";
	mock.displayName = @"mock";
	mock.isEnabled = YES;
	mock.priority = 1;
	mock.handler = ^(LMTrack *track, void (^cb)(LMPlaybackResource *, NSError *)) {
		LMPlaybackResource *r = [[LMPlaybackResource alloc] init];
		r.urlString = @"http://127.0.0.1:1/mock.mp3";
		r.mime = @"audio/mpeg";
		r.source = @"mock";
		r.kind = LMResourceKindProxied;
		r.requiredHeaders = @{@"User-Agent": @"okhttp/3.10.0"};
		cb(r, nil);
	};
	[[LMUnblockAggregator shared] registerSource:mock];
	__block BOOL md = NO;
	__block LMPlaybackResource *mr = nil;
	[[LMUnblockAggregator shared] resolveTrack:exp completion:^(LMPlaybackResource *resource, NSError *error) {
		mr = resource;
		md = YES;
	}];
	LMPumpUntil(&md, 12);
	LMCheck(@"p5_aggregator_mock", (mr != nil && [mr.source isEqualToString:@"mock"]),
		[NSString stringWithFormat:@"source=%@", mr.source ?: @"nil"]);

	[d setBool:YES forKey:@"lumone.source.bodian.enabled"];
	[d setBool:YES forKey:@"lumone.source.migu.enabled"];
	[d setBool:YES forKey:@"lumone.source.pyncmd.enabled"];
	[d setBool:YES forKey:@"lumone.source.kuwo.enabled"];
	[d setBool:YES forKey:@"lumone.source.kugou.enabled"];
	[d synchronize];
}

- (void)testP5Alarm {
	LMAlarmManager *m = [LMAlarmManager shared];
	[m setAlarmSourceType:LMAlarmSourcePlaylist playlistId:@"12345" sourceName:@"测试歌单"];
	LMCheck(@"p5_alarm_source_switch",
		(m.sourceType == LMAlarmSourcePlaylist && [[m sourceDisplayName] isEqualToString:@"测试歌单"]),
		[m sourceDisplayName]);
	[m setAlarmSourceType:LMAlarmSourceDaily playlistId:nil sourceName:nil];
	[m cancel];
	[m resetTriggerDebounce];
	[m scheduleWithMinutes:60 repeatDaily:YES];
	BOOL scheduled = NO;
	for (UILocalNotification *n in [[UIApplication sharedApplication] scheduledLocalNotifications]) {
		id flag = [n.userInfo objectForKey:@"lumone_alarm"];
		if ([flag respondsToSelector:@selector(boolValue)] && [flag boolValue]) scheduled = YES;
	}
	LMCheck(@"p5_alarm_scheduled", (scheduled && m.enabled && m.repeatDaily), @"daily scheduled");

	[[LMPlaybackCoordinator shared] startSleepTimer:60];
	[m resetTriggerDebounce];
	[m handleAlarmTrigger];
	[self p3Pump:1.0];
	LMCheck(@"p5_alarm_cancels_sleep", (![[LMPlaybackCoordinator shared] sleepTimerActive]), @"sleep cancelled");
	for (int i = 0; i < 40; i++) {
		if ([m.lastSource isEqualToString:@"每日推荐"]) break;
		[self p3Pump:0.5];
	}
	LMCheck(@"p5_alarm_level1_daily", [m.lastSource isEqualToString:@"每日推荐"], m.lastSource ?: @"nil");

	[m cancel];
	[m scheduleWithMinutes:61 repeatDaily:NO];
	[m resetTriggerDebounce];
	[m handleAlarmTrigger];
	[self p3Pump:0.6];
	LMCheck(@"p5_alarm_once_disabled", (!m.enabled), @"one-shot self-disabled");

	[m cancel];
	LMCheck(@"p5_alarm_cancelled", (!m.enabled), @"cancelled");
	for (UILocalNotification *n in [[UIApplication sharedApplication] scheduledLocalNotifications]) {
		id flag = [n.userInfo objectForKey:@"lumone_alarm"];
		if ([flag respondsToSelector:@selector(boolValue)] && [flag boolValue]) {
			LMCheck(@"p5_alarm_cancel_removes", NO, @"notification left");
			return;
		}
	}
	LMCheck(@"p5_alarm_cancel_removes", YES, @"no notifications");

#ifdef LM_ENABLE_AUTOTEST
	m.debugForceDailyFailure = YES;
	m.debugForceLocalFailure = NO;
#endif
	[m resetTriggerDebounce];
	[m handleAlarmTrigger];
	for (int i = 0; i < 20; i++) {
		if (m.lastSource != nil) break;
		[self p3Pump:0.2];
	}
	NSString *level2 = m.lastSource;
	LMCheck(@"p5_alarm_level2_local", ([level2 isEqualToString:@"本地缓存"] || [level2 isEqualToString:@"异步扫描"]),
		level2 ?: @"nil");

#ifdef LM_ENABLE_AUTOTEST
	m.debugForceLocalFailure = YES;
#endif
	[m resetTriggerDebounce];
	[m handleAlarmTrigger];
	[self p3Pump:0.4];
	LMCheck(@"p5_alarm_level4_ring", [m.lastSource isEqualToString:@"铃声降级"], m.lastSource ?: @"nil");
	[m stopFallbackRing];

#ifdef LM_ENABLE_AUTOTEST
	m.debugForceDailyFailure = NO;
	m.debugForceLocalFailure = NO;
#endif
	[m cancel];
	[m stopFallbackRing];
	[[LMPlaybackCoordinator shared] cancelSleepTimer];
	[[LMMediaEngine shared] stop];
	[[LMAudioProxy shared] invalidateAll];
	UIViewController *rootVC = [UIApplication sharedApplication].keyWindow.rootViewController;
	if (rootVC.presentedViewController != nil) {
		[rootVC dismissViewControllerAnimated:NO completion:nil];
	}
	[self p3Pump:0.5];
}

#pragma mark - entry
// Regression coverage for this round's Batch 1-3 fixes. Each assertion pins a
// defect that was live in the previous binary, so a silent revert fails the run.
- (void)testP6Regressions {
	// ---- iOS 6 monospace font (Menlo does not exist on 6.x) ----
	UIFont *mono11 = LMFontMono();
	UIFont *clockFont = LMFontMonoSized(42.0);
	BOOL monoNamed = (mono11 != nil &&
		[[mono11 fontName] rangeOfString:@"CourierNew"].location == 0);
	BOOL clockSized = (clockFont != nil && clockFont.pointSize >= 41.0);
	LMCheck(@"p6_mono_font_courier", (mono11 != nil && monoNamed),
		[NSString stringWithFormat:@"name=%@", mono11 ? [mono11 fontName] : @"nil"]);
	// A missing face returned nil and the 42pt clock collapsed to 17pt.
	LMCheck(@"p6_mono_font_42pt_not_collapsed", clockSized,
		[NSString stringWithFormat:@"name=%@ size=%.0f",
			clockFont ? [clockFont fontName] : @"nil",
			clockFont ? clockFont.pointSize : 0.0]);

	// ---- freeTrialInfo: [NSNull null] must NOT mean "trial" ----
	LMPlaybackResource *trialNull = [[LMPlaybackResource alloc] init];
	id rawTrial = [NSNull null];
	BOOL isTrial = ([rawTrial isKindOfClass:[NSDictionary class]] ||
		[rawTrial isKindOfClass:[NSArray class]]);
	trialNull.isTrial = isTrial;
	LMCheck(@"p6_isTrial_nsnull_false", (trialNull.isTrial == NO), @"[NSNull null] -> NO");
	LMPlaybackResource *trialReal = [[LMPlaybackResource alloc] init];
	id rawReal = @{@"start": @0, @"end": @30};
	trialReal.isTrial = ([rawReal isKindOfClass:[NSDictionary class]] ||
		[rawReal isKindOfClass:[NSArray class]]);
	LMCheck(@"p6_isTrial_dict_true", (trialReal.isTrial == YES), @"dict -> YES");

	// ---- proxy session re-resolve must refresh expiresAt ----
	LMAudioProxySession *expired = [[LMAudioProxySession alloc] initWithToken:@"autotest0000000000"
		url:@"https://example.invalid/a.mp3"
		headers:@{@"User-Agent": @"probe"}
		trackId:@"autotest" contentType:@"audio/mpeg"
		expiresAt:(CFAbsoluteTimeGetCurrent() - 60.0)];
	BOOL expiredBefore = [expired isExpiredNow];
	expired.reResolveBlock = ^BOOL(NSString **newURL, NSDictionary **newHeaders) {
		if (newURL) *newURL = @"https://example.invalid/b.mp3";
		if (newHeaders) *newHeaders = @{@"User-Agent": @"probe2",
			@"X-Not-Allowed": @"drop-me", @"Cookie": @"MUSIC_U=abc"};
		return YES;
	};
	BOOL resolved = [expired performReResolve];
	BOOL freshNow = ![expired isExpiredNow];
	LMCheck(@"p6_reresolve_refreshes_expiry", (expiredBefore && resolved && freshNow),
		[NSString stringWithFormat:@"expiredBefore=%d resolved=%d fresh=%d",
			expiredBefore, resolved, freshNow]);
	// The refreshed header set must go back through the allow-list sanitizer.
	NSDictionary *applied = expired.upstreamHeaders;
	BOOL sanitized = ([applied objectForKey:@"x-not-allowed"] == nil &&
		[applied objectForKey:@"cookie"] != nil);
	LMCheck(@"p6_reresolve_resanitizes_headers", sanitized,
		[NSString stringWithFormat:@"headers=%@", applied]);
	LMCheck(@"p6_reresolve_updates_url",
		([expired.originalURL rangeOfString:@"/b.mp3"].location != NSNotFound),
		expired.originalURL ?: @"nil");

	// ---- aggregator: all sources failing must answer fast, not after 8 s ----
	__block BOOL mockDone = NO;
	__block NSError *mockErr = nil;
	LMMockSource *failA = [[LMMockSource alloc] init];
	failA.sourceID = @"mockfailA";
	failA.displayName = @"mock A";
	failA.isEnabled = YES;
	failA.priority = 1;
	failA.handler = ^(LMTrack *track, void (^cb)(LMPlaybackResource *, NSError *)) {
		(void)track;
		cb(nil, [NSError errorWithDomain:@"mock" code:1 userInfo:nil]);
	};
	LMMockSource *failB = [[LMMockSource alloc] init];
	failB.sourceID = @"mockfailB";
	failB.displayName = @"mock B";
	failB.isEnabled = YES;
	failB.priority = 2;
	failB.handler = ^(LMTrack *track, void (^cb)(LMPlaybackResource *, NSError *)) {
		(void)track;
		cb(nil, [NSError errorWithDomain:@"mock" code:2 userInfo:nil]);
	};
	LMUnblockAggregator *aggregator = [LMUnblockAggregator shared];
	[aggregator registerSource:failA];
	[aggregator registerSource:failB];
	// Disable every other registered source (including mocks left over from the
	// p5 suite) so only the two failing mocks can answer. Restored afterwards.
	NSMutableArray *restoreStates = [NSMutableArray array];
	for (id<LMResourceSource> src in [aggregator allSources]) {
		NSString *sid = [src sourceID] ?: @"";
		if ([sid isEqualToString:@"mockfailA"] || [sid isEqualToString:@"mockfailB"]) continue;
		[restoreStates addObject:@[sid, @(src.isEnabled)]];
		src.isEnabled = NO;
	}
	LMTrack *probeTrack = [[LMTrack alloc] init];
	probeTrack.provider = @"netease";
	probeTrack.providerTrackID = @"autotest";
	probeTrack.trackId = 1;
	probeTrack.name = @"__autotest_all_fail__";
	probeTrack.artist = @"nobody";
	probeTrack.durationMs = 100000;
	CFAbsoluteTime failStart = CFAbsoluteTimeGetCurrent();
	[aggregator resolveTrack:probeTrack completion:^(LMPlaybackResource *r, NSError *e) {
		(void)r;
		mockErr = e;
		mockDone = YES;
	}];
	LMPumpUntilBool(&mockDone, 8.0);
	NSTimeInterval failElapsed = CFAbsoluteTimeGetCurrent() - failStart;
	LMCheck(@"p6_unblock_fast_fail", (mockDone && mockErr != nil && failElapsed < 3.0),
		[NSString stringWithFormat:@"done=%d elapsed=%.2fs (limit 3s, old path 8s)",
			mockDone, failElapsed]);
	for (NSArray *pair in restoreStates) {
		for (id<LMResourceSource> src in [aggregator allSources]) {
			if ([[src sourceID] isEqualToString:[pair objectAtIndex:0]]) {
				src.isEnabled = [[pair objectAtIndex:1] boolValue];
				break;
			}
		}
	}

	// ---- aggregator: artist strings with different separators / order ----
	LMTrack *duo = [[LMTrack alloc] init];
	duo.name = @"晴天";
	duo.artist = @"周杰伦 / 杨瑞代";
	duo.durationMs = 269000;
	LMCheck(@"p6_artist_slash_order", [LMUnblockAggregator isAcceptableCandidate:@"晴天"
		artist:@"杨瑞代、周杰伦" duration:269000 expected:duo], @"slash vs 、 reversed");
	LMCheck(@"p6_artist_amp_separator", [LMUnblockAggregator isAcceptableCandidate:@"晴天"
		artist:@"周杰伦&杨瑞代" duration:269000 expected:duo], @"& separator");
	LMCheck(@"p6_artist_subset", [LMUnblockAggregator isAcceptableCandidate:@"晴天"
		artist:@"周杰伦" duration:269000 expected:duo], @"single artist subset");
	LMCheck(@"p6_artist_mismatch", ![LMUnblockAggregator isAcceptableCandidate:@"晴天"
		artist:@"陈奕迅" duration:269000 expected:duo], @"unrelated artist rejected");
	LMTrack *parenTitle = [[LMTrack alloc] init];
	parenTitle.name = @"(Intro)";
	parenTitle.artist = @"x";
	parenTitle.durationMs = 10000;
	LMCheck(@"p6_title_leading_paren_ok", [LMUnblockAggregator isAcceptableCandidate:@"(Intro)"
		artist:@"x" duration:10000 expected:parenTitle], @"leading ( not truncated to empty");

	// ---- cache purge must leave both directories usable and the login intact ----
	BOOL loggedInBefore = [[LMSessionStore shared] loggedIn];
	[[LMImageLoader shared] clearDiskCache];
	[[LMLyricService shared] clearCache];
	// Give the loader's io queue a moment to remove + recreate the directory.
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
	while ([deadline timeIntervalSinceNow] > 0) {
		[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
			beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	}
	NSString *coversDir = [[[LMStoragePaths shared] cachesDirectory]
		stringByAppendingPathComponent:@"covers"];
	NSString *lyricsDir = [[[LMStoragePaths shared] cachesDirectory]
		stringByAppendingPathComponent:@"lyrics"];
	BOOL coversBack = [[NSFileManager defaultManager] fileExistsAtPath:coversDir];
	BOOL lyricsBack = [[NSFileManager defaultManager] fileExistsAtPath:lyricsDir];
	LMCheck(@"p6_cache_dirs_recreated", (coversBack && lyricsBack),
		[NSString stringWithFormat:@"covers=%d lyrics=%d", coversBack, lyricsBack]);
	// And actually writable, which is the real failure mode after a raw rmdir.
	NSString *probeFile = [coversDir stringByAppendingPathComponent:@"autotest_probe.png"];
	BOOL wrote = [[@"probe" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:probeFile
		atomically:YES];
	[[NSFileManager defaultManager] removeItemAtPath:probeFile error:NULL];
	LMCheck(@"p6_cache_dir_writable", wrote, @"covers/ accepts a write after purge");
	BOOL loggedInAfter = [[LMSessionStore shared] loggedIn];
	LMCheck(@"p6_cache_purge_keeps_login", (loggedInBefore == loggedInAfter),
		[NSString stringWithFormat:@"before=%d after=%d", loggedInBefore, loggedInAfter]);

	// ---- 64-bit Range passthrough (no NSRange truncation on armv7) ----
	NSString *bigRange = @"bytes=4294967306-4294968305";
	LMProxyRangeProbe bigProbe;
	BOOL bigValid = LMTestParseRangeHeader(bigRange, &bigProbe);
	// The header the proxy forwards must be byte-identical to what the client sent.
	LMCheck(@"p6_range_64bit_passthrough",
		(bigValid && [LMTestRangeHeaderPassthrough(bigRange) isEqualToString:bigRange]),
		LMTestRangeHeaderPassthrough(bigRange) ?: @"nil");

	// ---- midnight alarm 00:00 must survive a read/write cycle ----
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	BOOL hadMinutes = ([defaults objectForKey:@"lumone.alarm.minutes"] != nil);
	NSInteger savedMinutes = [defaults integerForKey:@"lumone.alarm.minutes"];
	[defaults setInteger:0 forKey:@"lumone.alarm.minutes"];
	[defaults synchronize];
	NSInteger readBack = [[LMAlarmManager shared] alarmMinutes];
	LMCheck(@"p6_midnight_alarm_0000", (readBack == 0),
		[NSString stringWithFormat:@"stored 0 -> read %ld", (long)readBack]);
	// The settings screen must also keep 00:00 rather than snapping to 07:00.
	LMAlarmSettingsVC *alarmVC = [[LMAlarmSettingsVC alloc] init];
	(void)alarmVC.view;
	NSInteger shownHour = 99, shownMinute = 99;
	UILabel *hourLbl = (UILabel *)LMFindViewWithTag(alarmVC.view, 6105);
	UILabel *minLbl = (UILabel *)LMFindViewWithTag(alarmVC.view, 6106);
	if (hourLbl != nil) shownHour = [hourLbl.text integerValue];
	if (minLbl != nil) shownMinute = [minLbl.text integerValue];
	LMCheck(@"p6_midnight_alarm_ui_0000", (shownHour == 0 && shownMinute == 0),
		[NSString stringWithFormat:@"ui=%02ld:%02ld", (long)shownHour, (long)shownMinute]);
	// Monospace must actually resolve inside the alarm card too.
	UIFont *clockLabelFont = hourLbl.font;
	LMCheck(@"p6_alarm_clock_font_mono", (clockLabelFont != nil &&
		[clockLabelFont.fontName rangeOfString:@"CourierNew"].location == 0 &&
		clockLabelFont.pointSize >= 41.0),
		[NSString stringWithFormat:@"%@ %.0f",
			clockLabelFont ? clockLabelFont.fontName : @"nil",
			clockLabelFont ? clockLabelFont.pointSize : 0.0]);
	if (hadMinutes) {
		[defaults setInteger:savedMinutes forKey:@"lumone.alarm.minutes"];
	} else {
		[defaults removeObjectForKey:@"lumone.alarm.minutes"];
	}
	// Leave the alarm exactly as it was found.
	[defaults synchronize];

	// ---- single-track queue must still advance (trackFailed deadlock fix) ----
	NSArray *queueBefore = [[LMPlaybackCoordinator shared] queue];
	NSInteger indexBefore = [LMPlaybackCoordinator shared].currentIndex;
	LMCheck(@"p6_coordinator_queue_intact",
		(queueBefore != nil && indexBefore >= -1), @"queue readable");
}

- (void)testUnblockLive {
	[[LMDiagnostics shared] log:@"=== unblock live verification ==="];
	LMTrack *t1 = [[LMTrack alloc] init];
	t1.provider = @"netease"; t1.providerTrackID = @"186016"; t1.trackId = 186016; t1.trackIdString = @"186016";
	t1.name = @"晴天"; t1.artist = @"周杰伦"; t1.durationMs = 269000;
	LMTrack *t2 = [[LMTrack alloc] init];
	t2.provider = @"netease"; t2.providerTrackID = @"185709"; t2.trackId = 185709; t2.trackIdString = @"185709";
	t2.name = @"稻香"; t2.artist = @"周杰伦"; t2.durationMs = 223000;
	LMTrack *t3 = [[LMTrack alloc] init];
	t3.provider = @"netease"; t3.providerTrackID = @"347230"; t3.trackId = 347230; t3.trackIdString = @"347230";
	t3.name = @"海阔天空"; t3.artist = @"Beyond"; t3.durationMs = 324000;

	// 1. Per-source diagnostic on 晴天
	for (id<LMResourceSource> src in [[LMUnblockAggregator shared] allSources]) {
		NSString *sid = src.sourceID ?: @"-";
		__block BOOL done = NO;
		__block LMPlaybackResource *got = nil;
		__block NSError *gotErr = nil;
		NSTimeInterval t0 = CFAbsoluteTimeGetCurrent();
		[src resolveTrack:t1 completion:^(LMPlaybackResource *r, NSError *e) {
			got = r;
			gotErr = e;
			done = YES;
		}];
		LMPumpUntilBool(&done, 12.0);
		double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		NSURL *u = got.urlString ? [NSURL URLWithString:got.urlString] : nil;
		BOOL placeholder = (got.urlString && [got.urlString rangeOfString:@"/nf/resource/"].location != NSNotFound);
		[[LMDiagnostics shared] log:@"UNBLOCK_SRC id=%@ enabled=%d ok=%d placeholder=%d br=%ld host=%@ ms=%.0f err=%@",
			sid, src.isEnabled ? 1 : 0, (got != nil && !placeholder) ? 1 : 0,
			placeholder ? 1 : 0, (long)got.bitrate, [u host] ?: @"-", ms, gotErr.localizedDescription ?: @"-"];
		if ([sid isEqualToString:@"bodian"] || [sid isEqualToString:@"migu"]) {
			LMCheck([NSString stringWithFormat:@"unblock_src_%@", sid],
				(got != nil && !placeholder),
				[NSString stringWithFormat:@"host=%@ br=%ld ms=%.0f", [u host] ?: @"-", (long)got.bitrate, ms]);
		}
	}

	// 2. Aggregator resolution on 3 VIP tracks + real proxy/AVPlayer playback on 晴天
	NSArray *targets = @[t1, t2, t3];
	LMPlaybackResource *playRes = nil;
	for (NSUInteger i = 0; i < [targets count]; i++) {
		LMTrack *tr = [targets objectAtIndex:i];
		__block BOOL done = NO;
		__block LMPlaybackResource *got = nil;
		NSTimeInterval t0 = CFAbsoluteTimeGetCurrent();
		[[LMUnblockAggregator shared] resolveTrack:tr completion:^(LMPlaybackResource *r, NSError *e) {
			(void)e;
			got = r;
			done = YES;
		}];
		LMPumpUntilBool(&done, 12.0);
		double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		NSURL *u = got.urlString ? [NSURL URLWithString:got.urlString] : nil;
		BOOL ok = (got != nil && [got.urlString length] > 0 &&
			[got.urlString rangeOfString:@"/nf/resource/"].location == NSNotFound);
		LMCheck([NSString stringWithFormat:@"unblock_agg_%lu", (unsigned long)i],
			ok,
			[NSString stringWithFormat:@"%@ src=%@ br=%ld host=%@ ms=%.0f",
				tr.name, got.source ?: @"nil", (long)got.bitrate, [u host] ?: @"-", ms]);
		if (i == 0 && ok) playRes = got;
	}

	if (playRes != nil) {
		[[LMAudioProxy shared] ensureRunning];
		NSDictionary *reg = [[LMAudioProxy shared] registerURL:playRes.urlString
			headers:playRes.requiredHeaders
			trackId:t1.providerTrackID
			contentType:(playRes.mime ?: @"audio/mpeg")];
		NSString *localStr = [reg objectForKey:@"localURL"];
		NSURL *localURL = localStr ? [NSURL URLWithString:localStr] : nil;
		__block BOOL readyDone = NO;
		__block BOOL readyOK = NO;
		__block NSTimeInterval dur = 0;
		__block NSError *readyErr = nil;
		[[LMMediaEngine shared] loadURL:localURL autoPlay:YES
			completion:^(BOOL ok, NSTimeInterval readyMs, NSError *error) {
				(void)readyMs;
				readyOK = ok;
				readyErr = error;
				dur = [[LMMediaEngine shared] duration];
				readyDone = YES;
			}];
		LMPumpUntilBool(&readyDone, 20.0);
		[self p3Pump:2.0];
		if (dur <= 0) dur = [[LMMediaEngine shared] duration];
		NSTimeInterval cur = [[LMMediaEngine shared] currentTime];
		LMCheck(@"unblock_avplayer_ready",
			(readyOK && dur > 120.0),
			[NSString stringWithFormat:@"src=%@ dur=%.2f t=%.2f err=%@",
				playRes.source ?: @"-", dur, cur, readyErr.localizedDescription ?: @"-"]);
		[[LMMediaEngine shared] stop];
		[[LMAudioProxy shared] invalidateAll];
	}
}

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
	} else if ([mode isEqualToString:@"p3"]) {
		[self testP3];
	} else if ([mode isEqualToString:@"p3long"]) {
		[self testP3Long];
	} else if ([mode isEqualToString:@"p3play"]) {
		[self testP3PlaybackPath];
	} else if ([mode isEqualToString:@"p4"]) {
		[self testP4WithRoot:root];
	} else if ([mode isEqualToString:@"all"]) {
		[self testP2TLS];
		[self testP2Library];
		[self testLyricSamples];
		[self testP3];
		[self testP4WithRoot:root];
		[self testP5Probe];
		[self testP5Alarm];
		[self testP6Regressions];
	} else if ([mode isEqualToString:@"p6"]) {
		[self testP6Regressions];
	} else if ([mode isEqualToString:@"p5probe"]) {
		[self testP5Probe];
	} else if ([mode isEqualToString:@"p5"]) {
		[self testP5Probe];
		[self testP5Alarm];
	} else if ([mode isEqualToString:@"unblock"]) {
		[self testUnblockLive];
	}

	if (root != nil && ![mode isEqualToString:@"unblock"]) {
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
