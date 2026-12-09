#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

extern NSString *const kKMAlarmSettingsDidChangeNotification;
extern NSString *const kKMAlarmShouldShowNowPlayingNotification;
extern NSString *const kKMAlarmPlaybackStateDidChangeNotification;
extern NSString *const kKMAlarmUserInfoFlagKey;

typedef NS_ENUM(NSInteger, KMAlarmPlaybackSource) {
	KMAlarmPlaybackSourceNone = 0,
	KMAlarmPlaybackSourceDaily,
	KMAlarmPlaybackSourceLocal,
	KMAlarmPlaybackSourceRingtone,
};

// Manages RTC UILocalNotification scheduling and automatic Daily Recommend
// alarm playback (with 12s Wi-Fi wake retry, local library fallback, and
// bundled 24s alarm_fallback.caf loop fallback).
@interface KMAlarmManager : NSObject

+ (instancetype)shared;

@property (nonatomic, assign) BOOL alarmEnabled;
@property (nonatomic, assign) NSInteger alarmHour;        // 0..23
@property (nonatomic, assign) NSInteger alarmMinute;      // 0..59
@property (nonatomic, assign) BOOL alarmRepeatDaily;      // default YES

@property (nonatomic, readonly) BOOL isAlarmRingingFallback;
@property (nonatomic, readonly) BOOL isTriggering;
@property (nonatomic, readonly) KMAlarmPlaybackSource lastPlaybackSource;
@property (nonatomic, readonly, copy) NSString *lastStatusMessage;
@property (nonatomic, readonly) NSInteger lastAttemptCount;

// Test hook used by automated verification to exercise retry + fallback without
// disconnecting the device's SSH Wi-Fi connection.
@property (nonatomic, assign) BOOL debugForceDailyFailure;

- (void)setAlarmEnabled:(BOOL)enabled
				   hour:(NSInteger)hour
				 minute:(NSInteger)minute
			repeatDaily:(BOOL)repeatDaily;

- (NSString *)formattedTimeString;
- (NSString *)summaryText;
- (NSDate *)nextFireDateFromDate:(NSDate *)referenceDate;

- (void)rescheduleNotification;
- (void)cancelAlarmNotifications;
- (void)syncExpiredOneShotStateIfNeeded;
- (UILocalNotification *)scheduleTestNotificationAfterSeconds:(NSTimeInterval)seconds;

- (BOOL)isAlarmNotification:(UILocalNotification *)notification;
- (void)handleLaunchOptions:(NSDictionary *)launchOptions;
- (void)handleLocalNotification:(UILocalNotification *)notification;

- (void)triggerAlarmPlayback;
- (void)triggerAlarmPlaybackBypassingDebounce:(BOOL)bypassDebounce;
- (void)stopFallbackRingtone;

@end
