#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>

// Every static symbol is lm_-prefixed so this dylib can coexist with
// KumoneAlarmHook.dylib in the same SpringBoard process.
static NSString *const lm_HookBundleID = @"com.lumone.ios6";
static NSString *const lm_HookFlagKey = @"lumone_alarm";
static NSString *const lm_HookLogPath = @"/var/mobile/lumone_alarm_hook.log";
static const unsigned long long lm_HookMaxLogBytes = 262144ULL;
static CFAbsoluteTime lm_lastTriggerAt = 0.0;

static void lm_HookLog(NSString *fmt, ...) {
	va_list args;
	va_start(args, fmt);
	NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
	va_end(args);
	NSTimeInterval ts = [[NSDate date] timeIntervalSince1970];
	NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", ts, msg];
	// This runs inside SpringBoard. A throwing filesystem call (full data
	// partition, unreadable handle) would take the whole shell down with it, so
	// every file operation is fenced and a failure is simply dropped.
	@try {
		NSDictionary *attrs = [[NSFileManager defaultManager]
			attributesOfItemAtPath:lm_HookLogPath error:NULL];
		unsigned long long size = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
		if (size >= lm_HookMaxLogBytes) {
			NSString *reset = [NSString stringWithFormat:@"[%.3f] [hook log truncated]\n%@", ts, line];
			[[reset dataUsingEncoding:NSUTF8StringEncoding] writeToFile:lm_HookLogPath atomically:YES];
			return;
		}
		NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
		NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:lm_HookLogPath];
		if (fh == nil) {
			[data writeToFile:lm_HookLogPath atomically:YES];
		} else {
			@try {
				[fh seekToEndOfFile];
				[fh writeData:data];
			} @finally {
				[fh closeFile];
			}
		}
	} @catch (__unused NSException *e) {
	}
}

static BOOL lm_IsPasscodeProtected(id userAgent) {
	if (userAgent != nil && [userAgent respondsToSelector:@selector(deviceIsPasscodeLocked)]) {
		if (((BOOL (*)(id, SEL))objc_msgSend)(userAgent, @selector(deviceIsPasscodeLocked))) return YES;
	}
	Class lockCls = objc_getClass("SBDeviceLockController");
	id lockCtrl = (lockCls && [lockCls respondsToSelector:@selector(sharedController)])
		? ((id (*)(id, SEL))objc_msgSend)(lockCls, @selector(sharedController)) : nil;
	if (lockCtrl != nil && [lockCtrl respondsToSelector:@selector(isPasswordProtected)]) {
		if (((BOOL (*)(id, SEL))objc_msgSend)(lockCtrl, @selector(isPasswordProtected))) return YES;
	}
	return NO;
}

static void lm_TriggerAlarmLaunch(void) {
	dispatch_async(dispatch_get_main_queue(), ^{
		Class uaCls = objc_getClass("SBUserAgent");
		id ua = (uaCls && [uaCls respondsToSelector:@selector(sharedUserAgent)])
			? ((id (*)(id, SEL))objc_msgSend)(uaCls, @selector(sharedUserAgent)) : nil;
		if (lm_IsPasscodeProtected(ua)) {
			lm_HookLog(@"passcode protected; keeping system alert/sound");
			return;
		}
		Class awayCls = objc_getClass("SBAwayController");
		id away = (awayCls && [awayCls respondsToSelector:@selector(sharedAwayController)])
			? ((id (*)(id, SEL))objc_msgSend)(awayCls, @selector(sharedAwayController)) : nil;
		BOOL locked = (away && [away respondsToSelector:@selector(isLocked)])
			? ((BOOL (*)(id, SEL))objc_msgSend)(away, @selector(isLocked)) : NO;
		BOOL dimmed = (away && [away respondsToSelector:@selector(isDimmed)])
			? ((BOOL (*)(id, SEL))objc_msgSend)(away, @selector(isDimmed)) : NO;
		if (dimmed && [away respondsToSelector:@selector(undimScreen)]) {
			((void (*)(id, SEL))objc_msgSend)(away, @selector(undimScreen));
		}
		if ((locked || dimmed) && [away respondsToSelector:@selector(unlockWithSound:unlockSource:)]) {
			((void (*)(id, SEL, BOOL, NSInteger))objc_msgSend)(
				away, @selector(unlockWithSound:unlockSource:), NO, 0);
			lm_HookLog(@"unlocked away controller (locked=%d dimmed=%d)", locked ? 1 : 0, dimmed ? 1 : 0);
		}
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
				NSURL *url = [NSURL URLWithString:@"lmone://alarm"];
				SEL openSel = @selector(openURL:allowUnlock:animated:);
				if (ua != nil && url != nil && [ua respondsToSelector:openSel]) {
					BOOL opened = ((BOOL (*)(id, SEL, id, BOOL, BOOL))objc_msgSend)(
						ua, openSel, url, YES, NO);
					// Record the return value: a NO here is the difference between
					// "SpringBoard refused the launch" and "the app never woke up",
					// which are completely different bugs.
					lm_HookLog(@"dispatched lmone://alarm via SBUserAgent (opened=%d)", opened ? 1 : 0);
				} else {
					lm_HookLog(@"SBUserAgent openURL unavailable");
				}
			});
	});
}

static void (*lm_orig_SBApp_fireNotification)(__unsafe_unretained id, SEL, __unsafe_unretained id);
static void lm_hook_SBApp_fireNotification(__unsafe_unretained id self, SEL _cmd, __unsafe_unretained id notif) {
	// ALL notifications (including other apps') are delivered untouched.
	lm_orig_SBApp_fireNotification(self, _cmd, notif);
	// The debounce check, the log lines and the launch dispatch all move to the
	// main queue: this hook runs on whichever thread SpringBoard posted from,
	// and the debounce timestamp plus the SB* controller calls below are only
	// safe when serialised against one another.
	@autoreleasepool {
		NSString *bid = [self respondsToSelector:@selector(bundleIdentifier)]
			? ((NSString *(*)(id, SEL))objc_msgSend)(self, @selector(bundleIdentifier)) : nil;
		if (![bid isEqualToString:lm_HookBundleID] || ![notif isKindOfClass:[UILocalNotification class]]) {
			return;
		}
		NSDictionary *info = [(UILocalNotification *)notif userInfo];
		id flag = [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:lm_HookFlagKey] : nil;
		if (!([flag respondsToSelector:@selector(boolValue)] && [flag boolValue])) {
			return;
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			@try {
				CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
				if (lm_lastTriggerAt > 0.0 && (now - lm_lastTriggerAt) < 15.0) {
					lm_HookLog(@"hook debounced");
					return;
				}
				lm_lastTriggerAt = now;
				lm_HookLog(@"intercepted lumone_alarm notification");
				lm_TriggerAlarmLaunch();
			} @catch (__unused NSException *e) {
				lm_HookLog(@"hook handler exception");
			}
		});
	}
}

__attribute__((constructor)) static void lm_LumoneAlarmHookInit(void) {
	Class cls = objc_getClass("SBApplication");
	if (cls != Nil) {
		MSHookMessageEx(cls, @selector(_fireNotification:),
			(IMP)lm_hook_SBApp_fireNotification,
			(IMP *)&lm_orig_SBApp_fireNotification);
	}
}