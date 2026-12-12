#import "LMNetEaseAuth.h"
#import "LMNetEaseProvider.h"
#import "LMQRCodeGenerator.h"
#import "LMCrypto.h"
#import "LMSessionStore.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

@implementation LMNetEaseAuth

+ (instancetype)shared {
	static LMNetEaseAuth *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMNetEaseAuth alloc] init];
	});
	return shared;
}

- (BOOL)isLoggedIn {
	return [[LMSessionStore shared] loggedIn];
}

- (void)createQRCodeWithCompletion:(LMAuthQRCompletion)completion {
	[[LMNetEaseProvider shared] postEAPI:@"/login/qrcode/unikey"
		payload:@{@"type": @3}
		absorbCookies:NO
		timeout:25.0
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(nil, nil, error);
				return;
			}
			NSString *unikey = [json objectForKey:@"unikey"];
			if (![unikey isKindOfClass:[NSString class]] || [unikey length] == 0) {
				// `error` is nil on this path (the transport succeeded), so the old
				// code handed the caller (nil, nil, nil): a failure with no reason,
				// which the login screen rendered as a dead button.
				NSError *missing = [NSError errorWithDomain:@"LMNetEaseAuthErrorDomain"
					code:-2
					userInfo:@{NSLocalizedDescriptionKey: @"二维码 unikey 缺失"}];
				[[LMDiagnostics shared] log:@"auth: qrcode unikey missing"];
				if (completion) completion(nil, nil, missing);
				return;
			}
			LMLog(@"auth: unikey prefix=%.6s", [unikey UTF8String]);
			NSString *loginURL = [NSString stringWithFormat:@"https://music.163.com/login?codekey=%@", unikey];
			UIImage *image = [LMQRCodeGenerator qrImageForString:loginURL pixelSize:200];
			if (completion) completion(unikey, image, nil);
		}];
}

- (void)checkQRWithKey:(NSString *)key completion:(LMAuthPollCompletion)completion {
	if ([key length] == 0) {
		if (completion) completion(0, @"", nil);
		return;
	}
	NSSet *passthrough = [NSSet setWithObjects:@800, @801, @802, @803, nil];
	[[LMNetEaseProvider shared] postEAPI:@"/login/qrcode/client/login"
		payload:@{@"key": key, @"type": @3}
		absorbCookies:YES
		passthroughCodes:passthrough
		timeout:25.0
		completion:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				if (completion) completion(-1, @"", error);
				return;
			}
			// Some 802/803 responses carry the cookie string in the JSON body
			// rather than as Set-Cookie headers; ingest both.
			id rawCookie = [json objectForKey:@"cookie"];
			if ([rawCookie isKindOfClass:[NSString class]] && [(NSString *)rawCookie length] > 0) {
				NSDictionary *parsed = [LMCrypto parseCookieString:rawCookie];
				if ([parsed count] > 0) {
					[[LMSessionStore shared] ingestCookies:parsed];
				}
			}
			NSInteger code = [[json objectForKey:@"code"] integerValue];
			LMLog(@"auth: poll code=%ld", (long)code);
			NSString *nickname = [json objectForKey:@"nickname"];
			if (![nickname isKindOfClass:[NSString class]]) {
				nickname = @"";
			}
			if (code == 803) {
				// Cookies are already absorbed inside postEAPI; confirm the account.
				[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *accJson, NSError *accErr) {
					NSString *nick = nickname;
					if (accErr == nil) {
						nick = [[LMSessionStore shared] nickname];
					}
					[[LMDiagnostics shared] log:@"auth: qr 803 login ok (nicknameLen=%lu)",
						(unsigned long)[nick length]];
					if (completion) completion(803, nick ?: @"", accErr);
				}];
				return;
			}
			if (completion) completion(code, nickname, nil);
		}];
}

- (void)resolveInitialSessionWithCompletion:(void (^)(BOOL, BOOL, NSError *))completion {
	LMSessionStore *store = [LMSessionStore shared];
	[store purgeTestCookies];
	if ([store loggedIn]) {
		if (completion) completion(YES, NO, nil);
		return;
	}
	if (![store hasLegacySession]) {
		if (completion) completion(NO, NO, nil);
		return;
	}
	NSData *data = [NSData dataWithContentsOfFile:[store legacySessionFilePath]];
	id parsed = ([data length] > 0)
		? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
	NSDictionary *legacyCookies = nil;
	if ([parsed isKindOfClass:[NSDictionary class]]) {
		id raw = [(NSDictionary *)parsed objectForKey:@"cookies"];
		if ([raw isKindOfClass:[NSDictionary class]]) {
			legacyCookies = raw;
		}
	}
	if ([legacyCookies count] == 0) {
		[store archiveLegacySessionWithoutImporting:NULL];
		if (completion) completion(NO, NO, nil);
		return;
	}
	[[LMDiagnostics shared] log:@"auth: probing legacy session (%lu cookies)",
		(unsigned long)[legacyCookies count]];
	NSDictionary *snapshot = [store temporarilyReplaceCookies:legacyCookies];
	// Probing with absorbCookies:YES let a *successful* probe write the legacy
	// jar into the live store before the snapshot was restored, and a *failed*
	// probe could still rewrite the on-disk session. Absorb nothing: the probe
	// only needs to know whether the cookies are accepted.
	[[LMNetEaseProvider shared] postEAPI:@"/nuser/account/get" payload:@{}
		absorbCookies:NO timeout:25.0
		completion:^(NSDictionary *json, NSError *error) {
		id profile = [json objectForKey:@"profile"];
		BOOL valid = (error == nil && [profile isKindOfClass:[NSDictionary class]]);
		[store restoreCookiesSnapshot:snapshot];
		if (valid) {
			NSError *migrateError = nil;
			BOOL moved = [store migrateLegacySession:&migrateError];
			[[LMDiagnostics shared] log:@"auth: legacy session valid -> migrated=%d", moved];
			[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *json2, NSError *error2) {
				if (completion) completion([store loggedIn], moved, error2);
			}];
		} else {
			[store archiveLegacySessionWithoutImporting:NULL];
			[[LMDiagnostics shared] log:@"auth: legacy session invalid -> archived (.legacy.bak)"];
			if (completion) completion(NO, NO, nil);
		}
	}];
}

@end
