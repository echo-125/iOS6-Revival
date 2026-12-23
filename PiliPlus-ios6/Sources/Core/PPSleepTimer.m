#import "PPSleepTimer.h"
#include <stdlib.h>

NSString * const PPSleepTimerDidChangeNotification = @"PPSleepTimerDidChangeNotification";
NSString * const PPSleepTimerWillExitNotification = @"PPSleepTimerWillExitNotification";

static NSString * const PPAutotestTriggerPath = @"/var/mobile/piliplus_autotest.trigger";

@interface PPSleepTimer () <UIActionSheetDelegate> {
    PPSleepTimerMode _mode;
    NSTimeInterval _deadline;
    NSTimer *_tickTimer;
    BOOL _exiting;
    UIActionSheet *_activeSheet;
    NSArray *_sheetActions;
#ifdef ENABLE_AUTOTEST
    BOOL _didFireWithoutExitForTesting;
#endif
}
@end

@implementation PPSleepTimer

+ (instancetype)sharedTimer {
    static PPSleepTimer *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPSleepTimer alloc] init];
    }
    return shared;
}

- (id)init {
    self = [super init];
    if (self) {
        _mode = PPSleepTimerModeOff;
        _deadline = 0.0;
        _exiting = NO;
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(applicationDidBecomeActive:)
                                                     name:UIApplicationDidBecomeActiveNotification
                                                   object:nil];
    }
    return self;
}

- (void)dealloc {
    [self invalidateTimer];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (PPSleepTimerMode)mode { return _mode; }
- (BOOL)isActive { return _mode != PPSleepTimerModeOff; }

#ifdef ENABLE_AUTOTEST
- (BOOL)didFireWithoutExitForTesting { return _didFireWithoutExitForTesting; }
- (void)resetForTesting {
    _didFireWithoutExitForTesting = NO;
    [self cancel];
}
#endif

- (NSTimeInterval)remainingSeconds {
    if (_mode != PPSleepTimerModeCountdown) return 0.0;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    return MAX(0.0, _deadline - now);
}

- (NSString *)formattedStatus {
    if (_mode == PPSleepTimerModeEndOfVideo) return @"播完关闭";
    if (_mode == PPSleepTimerModeCountdown) {
        NSInteger sec = (NSInteger)ceil([self remainingSeconds]);
        if (sec <= 0) return @"即将关闭";
        NSInteger h = sec / 3600;
        NSInteger m = (sec % 3600) / 60;
        NSInteger s = sec % 60;
        if (h > 0) return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
        return [NSString stringWithFormat:@"%02ld:%02ld", (long)m, (long)s];
    }
    return @"关闭";
}

- (void)invalidateTimer {
    if (_tickTimer != nil) {
        [_tickTimer invalidate];
        _tickTimer = nil;
    }
}

- (void)postChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:PPSleepTimerDidChangeNotification object:self];
}

- (void)cancel {
    [self invalidateTimer];
    _mode = PPSleepTimerModeOff;
    _deadline = 0.0;
    _exiting = NO;
    [self postChanged];
}

- (void)startCountdownMinutes:(NSInteger)minutes {
    if (minutes <= 0) {
        [self cancel];
        return;
    }
    [self invalidateTimer];
    _mode = PPSleepTimerModeCountdown;
    _exiting = NO;
    _deadline = [[NSDate date] timeIntervalSince1970] + (NSTimeInterval)(minutes * 60);
    _tickTimer = [NSTimer timerWithTimeInterval:1.0
                                         target:self
                                       selector:@selector(timerTick:)
                                       userInfo:nil
                                        repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:_tickTimer forMode:NSRunLoopCommonModes];
    [self postChanged];
}

- (void)startEndOfVideo {
    [self invalidateTimer];
    _mode = PPSleepTimerModeEndOfVideo;
    _deadline = 0.0;
    _exiting = NO;
    [self postChanged];
}

- (void)applicationDidBecomeActive:(NSNotification *)note {
    (void)note;
    if (_mode == PPSleepTimerModeCountdown) {
        if ([self remainingSeconds] <= 0.0) {
            [self fireAndExit];
        } else {
            [self postChanged];
        }
    }
}

- (void)timerTick:(NSTimer *)timer {
    (void)timer;
    if (_mode != PPSleepTimerModeCountdown) {
        [self invalidateTimer];
        return;
    }
    if ([self remainingSeconds] <= 0.0) {
        [self fireAndExit];
        return;
    }
    [self postChanged];
}

- (BOOL)handleVideoDidEndIfNeeded {
    if (_mode != PPSleepTimerModeEndOfVideo) return NO;
    [self fireAndExit];
    return YES;
}

- (void)fireAndExit {
    if (_exiting) return;
    _exiting = YES;
    [self invalidateTimer];
    _mode = PPSleepTimerModeOff;
    _deadline = 0.0;
    [[NSNotificationCenter defaultCenter] postNotificationName:PPSleepTimerWillExitNotification object:self];
    [self postChanged];
#ifdef ENABLE_AUTOTEST
    if ([[NSFileManager defaultManager] fileExistsAtPath:PPAutotestTriggerPath]) {
        _didFireWithoutExitForTesting = YES;
        _exiting = NO;
        return;
    }
#endif
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        exit(0);
    });
}

- (void)presentPickerFromView:(UIView *)view allowEndOfVideo:(BOOL)allowEndOfVideo {
    if (view == nil) return;
    if (_activeSheet != nil) {
        [_activeSheet dismissWithClickedButtonIndex:_activeSheet.cancelButtonIndex animated:NO];
        _activeSheet = nil;
    }
    NSMutableArray *titles = [NSMutableArray array];
    NSMutableArray *actions = [NSMutableArray array];
    NSString *title = [NSString stringWithFormat:@"定时关闭 App（当前：%@）", [self formattedStatus]];
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:title
                                                       delegate:self
                                              cancelButtonTitle:nil
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:nil];
    if (_mode != PPSleepTimerModeOff) {
        [titles addObject:@"关闭定时"];
        [actions addObject:@0];
    }
    NSArray *presets = @[@15, @30, @45, @60, @90];
    for (NSNumber *mins in presets) {
        [titles addObject:[NSString stringWithFormat:@"%ld 分钟后关闭", (long)[mins integerValue]]];
        [actions addObject:mins];
    }
    if (allowEndOfVideo) {
        [titles addObject:@"播完当前视频后关闭"];
        [actions addObject:@(-1)];
    }
    for (NSString *label in titles) {
        [sheet addButtonWithTitle:label];
    }
    [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = (NSInteger)[titles count];
    if (_mode != PPSleepTimerModeOff) {
        sheet.destructiveButtonIndex = 0;
    }
    _sheetActions = [actions copy];
    _activeSheet = sheet;
    [sheet showInView:view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (actionSheet != _activeSheet) return;
    NSArray *actions = _sheetActions;
    _activeSheet = nil;
    _sheetActions = nil;
    if (buttonIndex < 0 || buttonIndex >= (NSInteger)[actions count]) return;
    NSInteger value = [[actions objectAtIndex:buttonIndex] integerValue];
    if (value == 0) {
        [self cancel];
    } else if (value == -1) {
        [self startEndOfVideo];
    } else {
        [self startCountdownMinutes:value];
    }
}

- (void)actionSheet:(UIActionSheet *)actionSheet didDismissWithButtonIndex:(NSInteger)buttonIndex {
    (void)buttonIndex;
    if (actionSheet == _activeSheet) {
        _activeSheet = nil;
        _sheetActions = nil;
    }
}

@end
