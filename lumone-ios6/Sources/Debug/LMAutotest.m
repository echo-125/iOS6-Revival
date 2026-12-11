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
#import "LMPlaybackResource.h"
#import "LMCredentialPolicy.h"
#import "LMNetworkClient.h"
#import "LMRouter.h"
#import "LMTheme.h"
#import "LMDefines.h"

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

	// P2-0: the live session file must live inside the lumone-namespaced dir.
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
	// FIPS-197 / SP 800-38A AES-128 ECB single-block vector. Our helper adds a
	// full PKCS#7 block, so the first 16 bytes must equal the known ciphertext.
	unsigned char keyBytes[16] = {0x2b,0x7e,0x15,0x16,0x28,0xae,0xd2,0xa6,
		0xab,0xf7,0x15,0x88,0x09,0xcf,0x4f,0x3c};
	unsigned char ptBytes[16] = {0x6b,0xc1,0xbe,0xe2,0x2e,0x40,0x9f,0x96,
		0xe9,0x3d,0x7e,0x11,0x73,0x93,0x17,0x2a};
	NSData *key = [NSData dataWithBytes:keyBytes length:16];
	NSData *pt = [NSData dataWithBytes:ptBytes length:16];
	NSString *hex = [LMCrypto aes128ECBHexOfData:pt key:key];
	BOOL ok = [[hex uppercaseString] hasPrefix:@"3AD77BB40D7A3660A89ECAF32466EF97"];
	LMCheck(@"crypto_aes128_vector", ok, hex ?: @"nil");

	// P2-0: fixed eapi vector. A single-key payload makes NSJSONSerialization
	// deterministic ({"a":"1"}), so the ciphertext is stable and identical to
	// KMDirectCrypto for the same input. eapiExpect was computed independently
	// with OpenSSL AES-128-ECB/PKCS7 over the exact eapi plaintext.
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

	// P2-0: the store must resolve exactly the LMStoragePaths-owned path and it
	// must sit under the lumone/ subdirectory (no bare Application Support).
	NSString *sp = [s sessionFilePath];
	LMCheck(@"session_file_path_prefixed",
		[sp isEqualToString:[[LMStoragePaths shared] sessionFilePath]] &&
		[sp rangeOfString:@"/Application Support/lumone/"].location != NSNotFound, sp);
	LMCheck(@"session_schema_version", [s schemaVersion] == 1,
		[NSString stringWithFormat:@"v=%ld", (long)[s schemaVersion]]);
}

#pragma mark - network checks (P1)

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
	(void)root.view; // force load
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

#pragma mark - entry

- (void)runWithMode:(NSString *)mode root:(LMRootTabController *)root {
	gChecks = 0;
	gFailures = 0;
	// Device-side suites can run for minutes; keep the screen awake so uiopen
	// launches and long polls are not interrupted by the lock screen.
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	[[LMDiagnostics shared] log:@"=== autotest mode: %@ ===", mode];

	[self testStorage];
	[self testCrypto];
	[self testModels];
	[self testPolicyAndRouter];
	[self testSession];

	if ([mode isEqualToString:@"p1"]) {
		[self testDualClients];
		[self testSetCookie];
		[self testPostNoExpect];
		[self testTLSNegative];
		[self testPlainHTTP];
	}
	if (root != nil) {
		[self testUIWithRoot:root];
	}

	[[LMDiagnostics shared] log:@"rss_empty_shell=%.2f MB",
		[[LMDiagnostics shared] residentMegabytes]];
	[[LMDiagnostics shared] log:@"=== SUMMARY === summary: checks=%d failures=%d", gChecks, gFailures];
	[[LMDiagnostics shared] log:@"autotest: DONE"];
	[[LMDiagnostics shared] flush];
	[UIApplication sharedApplication].idleTimerDisabled = NO;
}

@end
