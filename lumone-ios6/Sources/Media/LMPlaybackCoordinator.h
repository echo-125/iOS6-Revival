#import <Foundation/Foundation.h>

@class LMTrack;

typedef NS_ENUM(NSInteger, LMPlaybackMode) {
	LMPlaybackModeSequential = 0,
	LMPlaybackModeRepeatOne  = 1,
	LMPlaybackModeShuffle    = 2,
};

// Business layer: queue, modes, resolve -> proxy registration -> engine, retry,
// queue persistence, sleep timer, and NowPlaying. It never parses provider JSON
// itself and never touches AVPlayer directly.
@interface LMPlaybackCoordinator : NSObject

+ (instancetype)shared;

@property (nonatomic, strong) NSArray *queue;        // LMTrack
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, assign) LMPlaybackMode mode;
@property (nonatomic, readonly) LMTrack *currentTrack;
@property (nonatomic, readonly) BOOL isPlaying;

@property (nonatomic, copy) void (^onStateChange)(void);
@property (nonatomic, copy) void (^onToast)(NSString *message);

+ (NSString *)modeName:(LMPlaybackMode)mode;
- (void)setQueue:(NSArray *)queue startIndex:(NSInteger)index;
- (void)play;
- (void)pause;
- (void)togglePlayPause;
- (void)next;
- (void)previous;
- (void)playTrackAtIndex:(NSInteger)index completion:(void (^)(BOOL ok, NSTimeInterval readyMs))completion;
- (void)seekTo:(NSTimeInterval)seconds;

// Sleep timer.
- (void)startSleepTimer:(NSTimeInterval)seconds;
- (void)startSleepAfterCurrentTrack;
- (void)cancelSleepTimer;
@property (nonatomic, readonly) BOOL sleepTimerActive;

// Queue persistence (writes Caches/lumone/last_queue.json; never audio URLs).
- (void)saveQueueSoon;
- (void)saveQueueNow;
- (BOOL)restoreQueueIfNeeded;
- (BOOL)reloadQueueFromDisk;

// R03 test hook (optional; when nil the real provider re-resolve is used).
@property (nonatomic, copy) BOOL (^testReResolveBlock)(NSString **newURL, NSDictionary **newHeaders);

@end
