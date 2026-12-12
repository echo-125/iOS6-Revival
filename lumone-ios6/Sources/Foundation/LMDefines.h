#ifndef LM_DEFINES_H
#define LM_DEFINES_H

#import <Foundation/Foundation.h>

// ---- identity (must never collide with the legacy app) ----
#define LM_APP_NAME        @"LumoneIOS6"
#define LM_BUNDLE_ID       @"com.lumone.ios6"
#define LM_URL_SCHEME      @"lmone"
#define LM_VERSION         @"2.0.0"

// ---- device-visible paths (all prefixed, all under /var/mobile) ----
#define LM_LOG_PATH        @"/var/mobile/lumone_m2.log"
#define LM_TRIGGER_PATH    @"/var/mobile/lumone_autotest.trigger"
#define LM_DATA_ROOT       @"/var/mobile/LegacyApps"

// ---- logging convenience ----
#define LMLog(fmt, ...)    [[LMDiagnostics shared] log:(fmt), ##__VA_ARGS__]

// ---- cross-module notifications ----
// Posted by the playback coordinator when a track cannot be produced at all
// (unresolvable after retries, or the player refused the item). userInfo:
//   @"globalKey" -> NSString global key of the failed track (may be absent)
//   @"reason"    -> NSString short human-readable cause
extern NSString *const kLMPlaybackDidFailNotification;

#endif
