#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

FOUNDATION_EXPORT NSString * const PPSleepTimerDidChangeNotification;
FOUNDATION_EXPORT NSString * const PPSleepTimerWillExitNotification;

typedef NS_ENUM(NSInteger, PPSleepTimerMode) {
    PPSleepTimerModeOff = 0,
    PPSleepTimerModeCountdown = 1,
    PPSleepTimerModeEndOfVideo = 2
};

// Lightweight wall-clock sleep timer shared by VOD and live playback.
// Allocates zero timers while inactive (0% CPU / idle overhead).
@interface PPSleepTimer : NSObject

@property (nonatomic, assign, readonly) PPSleepTimerMode mode;
@property (nonatomic, assign, readonly) NSTimeInterval remainingSeconds;
@property (nonatomic, assign, readonly) BOOL isActive;

+ (instancetype)sharedTimer;

- (void)cancel;
- (void)startCountdownMinutes:(NSInteger)minutes;
- (void)startEndOfVideo;
// Called by PPVideoDetailViewController when a video finishes naturally.
// Returns YES if the timer consumed the event and is exiting the app.
- (BOOL)handleVideoDidEndIfNeeded;

- (NSString *)formattedStatus;
- (void)presentPickerFromView:(UIView *)view allowEndOfVideo:(BOOL)allowEndOfVideo;

#ifdef ENABLE_AUTOTEST
@property (nonatomic, assign, readonly) BOOL didFireWithoutExitForTesting;
- (void)resetForTesting;
#endif

@end
