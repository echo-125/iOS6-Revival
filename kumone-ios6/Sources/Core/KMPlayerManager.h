#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class KMTrack;
@class KMLyricIndex;

typedef NS_ENUM(NSInteger, KMPlaybackMode) {
	KMPlaybackModeSequential = 0, // play through the queue once
	KMPlaybackModeRepeatOne,      // loop the current track
	KMPlaybackModeShuffle,        // random order, no repeats until exhausted
};

typedef NS_ENUM(NSInteger, KMSleepTimerMode) {
	KMSleepTimerOff = 0,
	KMSleepTimerCountdown,
	KMSleepTimerAfterCurrentTrack,
};

extern NSString *const kKMPlayerTrackDidChangeNotification;
extern NSString *const kKMPlayerStateDidChangeNotification;
extern NSString *const kKMPlayerLyricDidChangeNotification;
extern NSString *const kKMPlayerArtworkDidChangeNotification;
extern NSString *const kKMPlayerItemDidBecomeReadyNotification;
extern NSString *const kKMPlayerProgressDidChangeNotification;
extern NSString *const kKMPlayerSleepTimerDidChangeNotification;

@interface KMPlayerManager : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) NSArray *queue;
@property (nonatomic, readonly) NSInteger currentIndex;
@property (nonatomic, readonly) KMTrack *currentTrack;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, readonly) BOOL isLoading;
@property (nonatomic, readonly) BOOL currentItemFailed;
@property (nonatomic, readonly) BOOL isFMMode;
@property (nonatomic, readonly) NSTimeInterval currentTime;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) KMPlaybackMode playbackMode;
@property (nonatomic, readonly) NSUInteger consecutiveFailures;
@property (nonatomic, readonly) KMLyricIndex *lyricIndex;
@property (nonatomic, readonly) double lastSwitchLatencyMs;
@property (nonatomic, readonly, copy) NSString *lyricSourceLabel;

// Sleep timer state.
@property (nonatomic, readonly) KMSleepTimerMode sleepTimerMode;
@property (nonatomic, readonly) NSInteger sleepRemainingSeconds;

// Diagnostics for the currently resolved stream.
@property (nonatomic, readonly, copy) NSString *currentAudioSource;
@property (nonatomic, readonly) NSInteger currentAudioBitrate;
@property (nonatomic, readonly) BOOL lastSwitchWasPreloaded;
@property (nonatomic, readonly, copy) NSString *preloadedTrackKey;
@property (nonatomic, readonly) BOOL isPreloadedItemReady;
@property (nonatomic, readonly) BOOL isPreloadedItemBuffered;

// Replaces the queue and starts playing at `startIndex` (exits FM mode).
- (void)playQueue:(NSArray *)tracks startIndex:(NSInteger)startIndex;

// Enters Personal FM mode with `tracks` and starts playing at index 0.
- (void)startPersonalFMWithTracks:(NSArray *)tracks;

// Trashes the current FM track and immediately advances to the next one.
- (void)fmTrashCurrentTrack;

- (void)togglePlayPause;
- (void)play;
- (void)pause;
- (void)playNext;
- (void)playPrevious;
- (void)seekToSeconds:(NSTimeInterval)seconds;
- (void)setPlaybackMode:(KMPlaybackMode)mode;

- (void)setSleepTimerMinutes:(NSInteger)minutes;
- (void)setSleepTimerSeconds:(NSInteger)seconds;
- (void)setStopAfterCurrentTrack;
- (void)cancelSleepTimer;

- (void)loadLyricsForCurrentTrack;
- (void)prefetchUpcomingTracks;
- (void)clearPreloadedItem;
- (void)clearMemoryCaches;

// Single-track 400x400 artwork sharing with KMNowPlayingVC (avoids NSCache bloat).
- (UIImage *)currentArtworkForTrack:(KMTrack *)track;
- (void)adoptArtwork:(UIImage *)image forTrack:(KMTrack *)track;

// Cold-start queue persistence (JSON metadata only; never caches audio).
- (NSString *)savedQueueFilePath;
- (BOOL)restoreLastQueueIfNeeded;
- (void)clearSavedQueue;

- (void)handleRemoteControlEvent:(UIEvent *)event;

@end
