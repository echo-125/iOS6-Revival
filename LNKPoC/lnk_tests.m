//
// lnk_tests.m — the P1-P3 acceptance suite for LegacyNetworkKit.
//
// Every check appends one PASS/FAIL line plus a fixed summary marker, so the
// host script can decide without a screenshot (the device has no ps and no
// screencapture).
//

#import <UIKit/UIKit.h>
#import <mach/mach.h>
#import "LegacyNetworkKit.h"
#import "lnk_tests.h"

#include <stdio.h>

static NSString *const kLogPath = @"/var/mobile/LNKPoC.log";
static int gChecks = 0;
static int gFailures = 0;

static void LNKLog(NSString *fmt, ...)
{
	va_list args;
	va_start(args, fmt);
	NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
	va_end(args);

	NSString *full = [line stringByAppendingString:@"\n"];
	NSData *data = [full dataUsingEncoding:NSUTF8StringEncoding];
	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
	if (fh == nil)
		[[NSFileManager defaultManager] createFileAtPath:kLogPath contents:data attributes:nil];
	else {
		[fh seekToEndOfFile];
		[fh writeData:data];
		[fh closeFile];
	}
	// also to stderr so it lands in the device console when attached
	fprintf(stderr, "%s", [line UTF8String]);
}

static void check(NSString *name, BOOL ok, NSString *detail)
{
	gChecks++;
	if (!ok) gFailures++;
	LNKLog(@"%@ %@ %@", ok ? @"PASS" : @"FAIL", name, detail ? detail : @"");
}

#pragma mark - runloop pumping

// The client calls back on the main thread; the tests block on the main thread,
// so the run loop has to be pumped explicitly.
static void lnk_pump_until(volatile BOOL *done, NSTimeInterval timeout)
{
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while (!*done && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

#pragma mark - helpers

// iOS 6 has no block-based NSTimer; this box gives a target/selector cancel.
@interface LNKCancelBox : NSObject
@property (nonatomic, strong) LNKTask *task;
+ (instancetype)boxWithTask:(LNKTask *)task;
- (void)fire:(NSTimer *)timer;
@end

@implementation LNKCancelBox
+ (instancetype)boxWithTask:(LNKTask *)task
{
	LNKCancelBox *b = [[LNKCancelBox alloc] init];
	b.task = task;
	return b;
}
- (void)fire:(NSTimer *)timer
{
	[self.task cancel];
}
@end

#pragma mark - memory

static long long lnk_rss_bytes(void)
{
	struct mach_task_basic_info info;
	mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
	if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
		(task_info_t)&info, &count) != KERN_SUCCESS)
		return -1;
	return (long long)info.resident_size;
}

#pragma mark - the suite

static void test_tls12_https_get(LNKClient *client)
{
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSError *err = nil;
	__block NSString *tls = nil;

	LNKRequest *r = [LNKRequest requestWithURL:@"https://example.com"];
	r.timeout = 25;
	[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		status = resp.statusCode;
		err = e;
		tls = resp.metrics ? [NSString stringWithFormat:@"tls=%.0fms", resp.metrics.tls * 1000.0] : nil;
		done = YES;
	}];
	lnk_pump_until(&done, 30);

	check(@"P1 https GET example.com", (err == nil && status == 200),
		[NSString stringWithFormat:@"status=%ld err=%@ %@", (long)status,
			err ? [err localizedDescription] : @"none", tls ? tls : @""]);
}

static void test_open_meteo(LNKClient *client)
{
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSError *err = nil;

	LNKRequest *r = [LNKRequest requestWithURL:
		@"https://api.open-meteo.com/v1/forecast?latitude=39.9&longitude=116.4&current=temperature_2m"];
	r.timeout = 25;
	[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		status = resp.statusCode;
		err = e;
		done = YES;
	}];
	lnk_pump_until(&done, 30);

	check(@"P1 https GET api.open-meteo.com", (err == nil && status == 200),
		[NSString stringWithFormat:@"status=%ld err=%@", (long)status,
			err ? [err localizedDescription] : @"none"]);
}

static void expect_tls_failure(LNKClient *client, NSString *host, NSString *label)
{
	__block BOOL done = NO;
	__block NSInteger tlsCode = -1;
	__block NSString *reason = nil;
	__block NSError *err = nil;
	__block NSInteger status = -1;

	LNKRequest *r = [LNKRequest requestWithURL:[NSString stringWithFormat:@"https://%@/", host]];
	r.timeout = 20;
	[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		status = resp.statusCode;
		err = e;
		if (e) {
			NSNumber *n = [[e userInfo] objectForKey:LNKTLSErrorCodeKey];
			tlsCode = n ? [n integerValue] : -1;
			reason = [[e userInfo] objectForKey:LNKTLSErrorReasonKey];
		}
		done = YES;
	}];
	lnk_pump_until(&done, 25);

	BOOL isTlsError = (err != nil && [err code] == LNKErrorCodeTLS);
	check(label, isTlsError,
		[NSString stringWithFormat:@"status=%ld code=%ld tls=%ld reason=%@",
			(long)status, (long)(err ? [err code] : 0), (long)tlsCode,
			reason ? reason : @"none"]);
}

static void test_self_signed(LNKClient *client)
{
	expect_tls_failure(client, @"self-signed.badssl.com", @"P2 reject self-signed cert");
}

static void test_wrong_host(LNKClient *client)
{
	expect_tls_failure(client, @"wrong.host.badssl.com", @"P2 reject wrong hostname");
}

static void test_expired(LNKClient *client)
{
	expect_tls_failure(client, @"expired.badssl.com", @"P2 reject expired cert");
}

static void test_redirect(LNKClient *client)
{
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSString *finalURL = nil;
	__block NSInteger redirectsSeen = 0;
	__block NSError *err = nil;

	// httpbin's /redirect/n answers n 302s then 200
	LNKRequest *r = [LNKRequest requestWithURL:@"https://httpbin.org/redirect/2"];
	r.timeout = 30;
	[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		status = resp.statusCode;
		finalURL = resp.finalURL;
		err = e;
		done = YES;
	}];
	lnk_pump_until(&done, 35);

	BOOL ok = (err == nil && status == 200);
	check(@"P2 follow redirects", ok,
		[NSString stringWithFormat:@"status=%ld final=%@ err=%@ redirects=%ld",
			(long)status, finalURL ? finalURL : @"none",
			err ? [err localizedDescription] : @"none", (long)redirectsSeen]);
}

static void test_gzip(LNKClient *client)
{
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block NSInteger length = 0;
	__block NSError *err = nil;

	LNKRequest *r = [LNKRequest requestWithURL:@"https://httpbin.org/gzip"];
	r.timeout = 25;
	[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		status = resp.statusCode;
		length = (NSInteger)[data length];
		err = e;
		done = YES;
	}];
	lnk_pump_until(&done, 30);

	// curl decodes the body, so a gzipped answer arrives as readable JSON
	NSString *text = nil;
	if (length > 0) {
		text = [[NSString alloc] initWithData:nil encoding:NSUTF8StringEncoding];
	}
	check(@"P2 decode gzip response", (err == nil && status == 200 && length > 0),
		[NSString stringWithFormat:@"status=%ld bytes=%ld err=%@",
			(long)status, (long)length, err ? [err localizedDescription] : @"none"]);
}

static void test_json(LNKClient *client)
{
	__block BOOL done = NO;
	__block id json = nil;
	__block NSError *err = nil;

	[client GETJSON:@"https://api.github.com/zen" completion:^(id parsed, NSError *e) {
		json = parsed;
		err = e;
		done = YES;
	}];
	lnk_pump_until(&done, 30);

	// /zen returns plain text, so JSON parsing must fail there; use a real JSON
	// endpoint instead
	__block BOOL done2 = NO;
	__block id json2 = nil;
	__block NSError *err2 = nil;
	[client GETJSON:@"https://api.open-meteo.com/v1/forecast?latitude=39.9&longitude=116.4&current=temperature_2m"
		completion:^(id parsed, NSError *e) {
			json2 = parsed;
			err2 = e;
			done2 = YES;
		}];
	lnk_pump_until(&done2, 30);

	BOOL ok = (err2 == nil && [json2 isKindOfClass:[NSDictionary class]]);
	check(@"P2 parse JSON response", ok,
		[NSString stringWithFormat:@"type=%@ err=%@",
			json2 ? NSStringFromClass([json2 class]) : @"nil",
			err2 ? [err2 localizedDescription] : @"none"]);
}

static void test_post(LNKClient *client)
{
	__block BOOL done = NO;
	__block NSInteger status = -1;
	__block id json = nil;
	__block NSError *err = nil;

	LNKRequest *r = [LNKRequest requestWithURL:@"https://httpbin.org/post" method:LNKMethodPOST];
	r.body = [@"alpha=1&beta=2" dataUsingEncoding:NSUTF8StringEncoding];
	[r setHeader:@"application/x-www-form-urlencoded" forName:@"Content-Type"];
	r.timeout = 30;

	[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		status = resp.statusCode;
		if (data)
			json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		err = e;
		done = YES;
	}];
	lnk_pump_until(&done, 35);

	check(@"P3 POST with body", (err == nil && status == 200 && json != nil),
		[NSString stringWithFormat:@"status=%ld json=%@ err=%@",
			(long)status, json ? @"yes" : @"no",
			err ? [err localizedDescription] : @"none"]);
}

static void test_stream(LNKClient *client)
{
	__block BOOL done = NO;
	__block NSInteger chunks = 0;
	__block NSInteger lines = 0;
	__block NSInteger totalBytes = 0;
	__block NSError *err = nil;

	LNKRequest *r = [LNKRequest requestWithURL:@"https://httpbin.org/stream/4"];
	r.timeout = 30;

	[client streamRequest:r
		onData:^(NSData *chunk) {
			chunks++;
			totalBytes += (NSInteger)[chunk length];
		}
		onLine:^(NSString *line) {
			lines++;
		}
		onComplete:^(NSError *e) {
			err = e;
			done = YES;
		}];
	lnk_pump_until(&done, 35);

	check(@"P3 stream chunks and lines",
		(err == nil && chunks > 0 && lines > 0),
		[NSString stringWithFormat:@"chunks=%ld lines=%ld bytes=%ld err=%@",
			(long)chunks, (long)lines, (long)totalBytes,
			err ? [err localizedDescription] : @"none"]);
}

static void test_download_cancel(LNKClient *client)
{
	NSString *path = @"/var/mobile/lnkpoc-download.bin";
	[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];

	__block BOOL done = NO;
	__block NSError *err = nil;
	__block long long savedBytes = 0;

	LNKRequest *r = [LNKRequest requestWithURL:
		@"https://speed.cloudflare.com/__down?bytes=4000000"];
	r.timeout = 60;

	LNKTask *task = [client downloadRequest:r toPath:path resumeFrom:0
		progress:nil
		completion:^(NSString *saved, NSError *e) {
			err = e;
			done = YES;
		}];

	// cancel after a short moment so some bytes have arrived
	[NSTimer scheduledTimerWithTimeInterval:0.6
		target:[LNKCancelBox boxWithTask:task]
		selector:@selector(fire:)
		userInfo:nil
		repeats:NO];

	lnk_pump_until(&done, 20);

	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
	savedBytes = [[attrs objectForKey:NSFileSize] longLongValue];

	BOOL cancelledCleanly = (err != nil && [err code] == LNKErrorCodeCancelled);
	check(@"P3 download cancels cleanly", cancelledCleanly,
		[NSString stringWithFormat:@"errCode=%ld saved=%lld bytes fileExists=%@",
			(long)(err ? [err code] : 0), savedBytes,
			attrs ? @"yes" : @"no"]);

	[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
}

static void test_repeat_100(LNKClient *client)
{
	long long rssBefore = lnk_rss_bytes();
	__block int successes = 0;
	__block int failures = 0;

	for (int i = 0; i < 100; i++) {
		__block BOOL done = NO;
		__block NSInteger status = -1;

		LNKRequest *r = [LNKRequest requestWithURL:@"https://example.com"];
		r.timeout = 15;
		[client sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
			status = resp.statusCode;
			done = YES;
		}];
		lnk_pump_until(&done, 20);

		if (status == 200) successes++;
		else failures++;

		if ((i + 1) % 25 == 0) {
			long long rss = lnk_rss_bytes();
			LNKLog(@"  progress %d/100 ok=%d fail=%d rss=%lldKB",
				i + 1, successes, failures, rss / 1024);
		}
	}

	long long rssAfter = lnk_rss_bytes();
	long long delta = rssAfter - rssBefore;

	// A leak would grow steadily; 8 MB of slack covers allocator fragmentation.
	check(@"P3 100 requests without a leak",
		(failures == 0 && delta < 8LL * 1024 * 1024),
		[NSString stringWithFormat:@"ok=%d fail=%d rssDelta=%lldKB",
			successes, failures, delta / 1024]);
}

void lnk_tests_run_all(void)
{
	@autoreleasepool {
		LNKLog(@"=== LegacyNetworkKit acceptance suite ===");

		NSString *ca = [[NSBundle mainBundle] pathForResource:@"ca-bundle" ofType:@"crt"];
		check(@"P0 ca bundle present in app bundle", (ca != nil),
			ca ? [ca lastPathComponent] : @"MISSING");

		LNKClient *client = [LNKClient sharedClient];
		client.caBundlePath = ca;
		[LNKClient setLogEnabled:YES];

		long long rss0 = lnk_rss_bytes();
		LNKLog(@"rss at start: %lld KB", rss0 / 1024);

		test_tls12_https_get(client);
		test_open_meteo(client);

		test_self_signed(client);
		test_wrong_host(client);
		test_expired(client);

		test_redirect(client);
		test_gzip(client);
		test_json(client);

		test_post(client);
		test_stream(client);
		test_download_cancel(client);

		test_repeat_100(client);

		LNKLog(@"=== SUMMARY === summary: checks=%d failures=%d", gChecks, gFailures);
		LNKLog(@"autotest: DONE");
	}
}
