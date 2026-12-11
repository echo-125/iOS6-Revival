#import "LMAlarmManager.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "LMLibraryService.h"
#import "LMLocalMusicService.h"
#import "LMTrack.h"
#import "LMPlaybackCoordinator.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

static NSString *const kLMAlarmFlagKey = @"lumone_alarm";

@interface LMAlarmManager ()
@property (nonatomic, strong) AVAudioPlayer *ringPlayer;
@property (nonatomic, assign) CFAbsoluteTime lastTriggerAt;
@property (nonatomic, assign) NSInteger triggerCount;
@end

@implementation LMAlarmManager

+ (instancetype)shared {
	static LMAlarmManager *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ shared = [[LMAlarmManager alloc] init]; });
	return shared;
}

- (BOOL)enabled {
	return [[NSUserDefaults standardUserDefaults] boolForKey:@"lumone.alarm.enabled"];
}

- (NSInteger)alarmMinutes {
	NSInteger m = [[NSUserDefaults standardUserDefaults] integerForKey:@"lumone.alarm.minutes"];
	return (m > 0) ? m : (7 * 60);
}

- (BOOL)repeatDaily {
	return [[NSUserDefaults standardUserDefaults] boolForKey:@"lumone.alarm.repeatDaily"];
}

- (void)removeScheduledNotifications {
	for (UILocalNotification *n in [[UIApplication sharedApplication] scheduledLocalNotifications]) {
		id flag = [n.userInfo objectForKey:kLMAlarmFlagKey];
		if ([flag respondsToSelector:@selector(boolValue)] && [flag boolValue]) {
			[[UIApplication sharedApplication] cancelLocalNotification:n];
		}
	}
}

- (void)scheduleWithMinutes:(NSInteger)minutes repeatDaily:(BOOL)repeat {
	[self removeScheduledNotifications];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:YES forKey:@"lumone.alarm.enabled"];
	[d setInteger:minutes forKey:@"lumone.alarm.minutes"];
	[d setBool:repeat forKey:@"lumone.alarm.repeatDaily"];
	[d synchronize];

	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDate *now = [NSDate date];
	NSDateComponents *comp = [[NSDateComponents alloc] init];
	comp.hour = minutes / 60;
	comp.minute = minutes % 60;
	comp.second = 0;
	NSDate *fire = [cal dateFromComponents:comp];
	// dateFromComponents uses the reference date; rebuild against today's Y/M/D.
	NSDateComponents *today = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit) fromDate:now];
	today.hour = comp.hour; today.minute = comp.minute; today.second = 0;
	fire = [cal dateFromComponents:today];
	if ([fire timeIntervalSinceDate:now] <= 0) {
		fire = [fire dateByAddingTimeInterval:24 * 3600];
	}

	UILocalNotification *n = [[UILocalNotification alloc] init];
	n.fireDate = fire;
	n.timeZone = [NSTimeZone localTimeZone];
	n.alertBody = @"Lumone 闹钟";
	n.alertAction = @"打开";
	n.soundName = @"alarm_fallback.caf";
	n.userInfo = @{kLMAlarmFlagKey: @YES};
	if (repeat) n.repeatInterval = NSDayCalendarUnit;
	[[UIApplication sharedApplication] scheduleLocalNotification:n];
	LMLog(@"alarm: scheduled %02ld:%02ld repeat=%d fire=%@", (long)(minutes/60), (long)(minutes%60),
		repeat, fire);
}

- (void)cancel {
	[self removeScheduledNotifications];
	[[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"lumone.alarm.enabled"];
	[[NSUserDefaults standardUserDefaults] synchronize];
	LMLog(@"alarm: cancelled");
}

#pragma mark - trigger chain

- (void)handleAlarmTrigger {
	CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
	if (self.lastTriggerAt > 0.0 && (now - self.lastTriggerAt) < 30.0) {
		LMLog(@"alarm: debounced (30s)");
		return;
	}
	self.lastTriggerAt = now;
	self.triggerCount += 1;
	LMLog(@"alarm: trigger #%ld", (long)self.triggerCount);

	[[LMPlaybackCoordinator shared] cancelSleepTimer];
	[self stopFallbackRing];

	// One-shot alarms self-disable after firing.
	if (!self.repeatDaily) {
		[[NSUserDefaults standardUserDefaults] setBool:NO forKey:@"lumone.alarm.enabled"];
		[[NSUserDefaults standardUserDefaults] synchronize];
	}

#ifdef LM_ENABLE_AUTOTEST
	if (self.debugForceDailyFailure) {
		[self fallbackLocal];
		return;
	}
#endif
	[self attemptDaily:0];
}

- (void)attemptDaily:(NSInteger)attempt {
	__weak LMAlarmManager *weakSelf = self;
	[[LMLibraryService shared] fetchDailyRecommendWithCompletion:^(NSArray *tracks, NSError *error) {
		LMAlarmManager *self_ = weakSelf;
		if (self_ == nil) return;
		if ([tracks count] > 0) {
			[[LMPlaybackCoordinator shared] setQueue:tracks startIndex:0];
			[[LMPlaybackCoordinator shared] play];
			[self_ stopFallbackRing];
			self_.lastSource = @"每日推荐";
			LMLog(@"alarm: level1 daily recommend (%lu tracks)", (unsigned long)[tracks count]);
			return;
		}
		if (attempt < 3) {
			LMLog(@"alarm: daily unavailable, retry %ld", (long)(attempt + 1));
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{ [self_ attemptDaily:attempt + 1]; });
			return;
		}
		[self_ fallbackLocal];
	}];
}

- (void)fallbackLocal {
#ifdef LM_ENABLE_AUTOTEST
	if (self.debugForceLocalFailure) {
		[self playFallbackRing];
		return;
	}
#endif
	NSArray *cached = [[LMLocalMusicService shared] allLocalTracks];
	if ([cached count] > 0) {
		LMTrack *pick = [cached objectAtIndex:(NSUInteger)(arc4random() % [cached count])];
		[[LMPlaybackCoordinator shared] setQueue:@[pick] startIndex:0];
		[[LMPlaybackCoordinator shared] play];
		[self stopFallbackRing];
		self.lastSource = @"本地缓存";
		LMLog(@"alarm: level2 local cache %@", pick.name);
		return;
	}
	[[LMLocalMusicService shared] refresh];
	NSArray *scanned = [[LMLocalMusicService shared] allLocalTracks];
	if ([scanned count] > 0) {
		LMTrack *pick = [scanned objectAtIndex:0];
		[[LMPlaybackCoordinator shared] setQueue:@[pick] startIndex:0];
		[[LMPlaybackCoordinator shared] play];
		[self stopFallbackRing];
		self.lastSource = @"异步扫描";
		LMLog(@"alarm: level3 async scan %@", pick.name);
		return;
	}
	[self playFallbackRing];
}

- (void)playFallbackRing {
	NSURL *url = [[NSBundle mainBundle] URLForResource:@"alarm_fallback" withExtension:@"caf"];
	AVAudioPlayer *p = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:NULL];
	if (p == nil) {
		LMLog(@"alarm: fallback caf missing");
		self.lastSource = @"铃声缺失";
		return;
	}
	p.numberOfLoops = -1;
	[p play];
	self.ringPlayer = p;
	self.lastSource = @"铃声降级";
	LMLog(@"alarm: level4 fallback ring");
}

- (void)previewFallbackRing { [self playFallbackRing]; }

- (void)resetTriggerDebounce { self.lastTriggerAt = 0.0; }

- (void)stopFallbackRing {
	if (self.ringPlayer != nil) {
		[self.ringPlayer stop];
		self.ringPlayer = nil;
	}
}

@end