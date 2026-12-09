#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <substrate.h>

static NSString *const kKMHookBundleID = @"com.kumone.ios6";
static NSString *const kKMHookFlagKey = @"kumone_alarm";
static NSString *const kKMHookLogPath = @"/var/mobile/kumone_alarm_hook.log";
static const unsigned long long kKMHookMaxLogBytes = 262144ULL; // 256 KB
static CFAbsoluteTime sLastTriggerAt = 0.0;

static void KMHookLog(NSString *fmt, ...) {
	va_list args;
	va_start(args, fmt);
	NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:args];
	va_end(args);
	NSTimeInterval ts = [[NSDate date] timeIntervalSince1970];
	NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", ts, msg];
	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:kKMHookLogPath error:NULL];
	unsigned long long existingSize = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
	if (existingSize >= kKMHookMaxLogBytes) {
		NSString *resetLine = [NSString stringWithFormat:@"[%.3f] [hook log truncated at 256KB]\n%@", ts, line];
		[[resetLine dataUsingEncoding:NSUTF8StringEncoding] writeToFile:kKMHookLogPath atomically:YES];
		return;
	}
	NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kKMHookLogPath];
	if (fh == nil) {
		[data writeToFile:kKMHookLogPath atomically:YES];
	} else {
		[fh seekToEndOfFile];
		[fh writeData:data];
		[fh closeFile];
	}
}

static BOOL KMIsPasscodeProtected(id userAgent) {
	if (userAgent != nil && [userAgent respondsToSelector:@selector(deviceIsPasscodeLocked)]) {
		if (((BOOL (*)(id, SEL))objc_msgSend)(userAgent, @selector(deviceIsPasscodeLocked))) {
			return YES;
		}
	}
	Class lockCls = objc_getClass("SBDeviceLockController");
	id lockCtrl = (lockCls && [lockCls respondsToSelector:@selector(sharedController)])
		? ((id (*)(id, SEL))objc_msgSend)(lockCls, @selector(sharedController)) : nil;
	if (lockCtrl != nil && [lockCtrl respondsToSelector:@selector(isPasswordProtected)]) {
		if (((BOOL (*)(id, SEL))objc_msgSend)(lockCtrl, @selector(isPasswordProtected))) {
			return YES;
		}
	}
	return NO;
}

static void KMTriggerAlarmLaunch(void) {
	dispatch_async(dispatch_get_main_queue(), ^{
		Class uaCls = objc_getClass("SBUserAgent");
		id ua = (uaCls && [uaCls respondsToSelector:@selector(sharedUserAgent)])
			? ((id (*)(id, SEL))objc_msgSend)(uaCls, @selector(sharedUserAgent)) : nil;
		if (KMIsPasscodeProtected(ua)) {
			KMHookLog(@"passcode protected; keeping system alert/sound");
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
			KMHookLog(@"unlocked away controller (locked=%d dimmed=%d)", locked ? 1 : 0, dimmed ? 1 : 0);
		}
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
					   dispatch_get_main_queue(), ^{
			NSURL *url = [NSURL URLWithString:@"kumone://alarm"];
			SEL openSel = @selector(openURL:allowUnlock:animated:);
			if (ua != nil && url != nil && [ua respondsToSelector:openSel]) {
				((BOOL (*)(id, SEL, id, BOOL, BOOL))objc_msgSend)(ua, openSel, url, YES, NO);
				KMHookLog(@"dispatched kumone://alarm via SBUserAgent");
			} else {
				KMHookLog(@"SBUserAgent openURL unavailable");
			}
		});
	});
}

static void (*orig_SBApp_fireNotification)(__unsafe_unretained id, SEL, __unsafe_unretained id);
static void hook_SBApp_fireNotification(__unsafe_unretained id self, SEL _cmd, __unsafe_unretained id notif) {
	orig_SBApp_fireNotification(self, _cmd, notif);
	@autoreleasepool {
		NSString *bid = [self respondsToSelector:@selector(bundleIdentifier)]
			? ((NSString *(*)(id, SEL))objc_msgSend)(self, @selector(bundleIdentifier)) : nil;
		if (![bid isEqualToString:kKMHookBundleID] || ![notif isKindOfClass:[UILocalNotification class]]) {
			return;
		}
		NSDictionary *info = [(UILocalNotification *)notif userInfo];
		id flag = [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:kKMHookFlagKey] : nil;
		if (!([flag respondsToSelector:@selector(boolValue)] && [flag boolValue])) {
			return;
		}
		CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
		if (sLastTriggerAt > 0.0 && (now - sLastTriggerAt) < 15.0) {
			KMHookLog(@"hook debounced");
			return;
		}
		sLastTriggerAt = now;
		KMHookLog(@"intercepted kumone_alarm notification");
		KMTriggerAlarmLaunch();
	}
}

__attribute__((constructor)) static void KumoneAlarmHookInit(void) {
	Class cls = objc_getClass("SBApplication");
	if (cls != Nil) {
		MSHookMessageEx(cls, @selector(_fireNotification:),
						(IMP)hook_SBApp_fireNotification,
						(IMP *)&orig_SBApp_fireNotification);
	}
}
