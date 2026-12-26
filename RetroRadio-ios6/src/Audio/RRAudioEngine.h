#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

@class RRStation;

typedef NS_ENUM(NSInteger, RRAudioState) {
    RRAudioStateIdle = 0,
    RRAudioStateResolving,
    RRAudioStateBuffering,
    RRAudioStatePlaying,
    RRAudioStatePaused,
    RRAudioStateReconnecting,
    RRAudioStateFailed
};

extern NSString *const RRAudioEngineStateDidChangeNotification;
extern NSString *const RRAudioEngineMetadataDidChangeNotification;
extern NSString *const RRAudioEngineStationDidChangeNotification;
extern NSString *const RRAudioEngineSleepTimerDidChangeNotification;
extern NSString *const RRAudioEngineArtworkDidChangeNotification;

@interface RRAudioEngine : NSObject

@property (nonatomic, readonly) RRAudioState state;
@property (nonatomic, readonly, strong) RRStation *currentStation;
@property (nonatomic, readonly, copy) NSString *currentStreamTitle;
@property (nonatomic, readonly, copy) NSString *lastErrorMessage;
@property (nonatomic, readonly) double currentTimeSeconds;
@property (nonatomic, readonly) NSTimeInterval lastStartLatencyMs;
@property (nonatomic, readonly) NSInteger retryCount;
@property (nonatomic, readonly) NSInteger sleepTimerRemainingSeconds;
@property (nonatomic, readonly) NSInteger signalLevel; // legacy 0..5 activity level
@property (nonatomic, readonly) BOOL isLoading;             // Resolving / Buffering / Reconnecting
@property (nonatomic, readonly, copy) NSString *loadingStageText;
@property (nonatomic, readonly) CGFloat currentAudioEnergy; // 0..1 audio energy delayed to playhead
@property (nonatomic, readonly) double currentTransferKBps; // relay 1s sliding window
@property (nonatomic, readonly) NSTimeInterval bufferedAheadSeconds; // -1 = unknown / fluent
@property (nonatomic, readonly) CGFloat bufferHealth;       // 0..1 buffer sufficiency
@property (nonatomic, readonly) NSInteger rxPulseCount;
@property (nonatomic, readonly, strong) UIImage *albumArtwork;      // ICY-resolved album cover (240px)
@property (nonatomic, readonly, strong) UIImage *stationArtwork;    // favicon fallback (240px)
@property (nonatomic, readonly) NSInteger artworkSource;           // 0=default vinyl, 1=station cover, 2=album art
@property (nonatomic, readonly) BOOL albumArtworkResolved;
@property (nonatomic, readonly) BOOL albumArtworkDegraded;
@property (nonatomic, readonly, copy) NSString *resolvedAlbumTitle;
@property (nonatomic, copy) NSArray *playlist;
@property (nonatomic, copy) NSString *playlistTitle;
@property (nonatomic, readonly, copy) NSArray *activeTuningPlaylist;
@property (nonatomic, assign) NSInteger currentPlaylistIndex;

+ (instancetype)sharedEngine;

- (void)configureAudioSession;
- (void)playStation:(RRStation *)station;
- (void)playStation:(RRStation *)station inPlaylist:(NSArray *)playlist;
- (void)playStation:(RRStation *)station inPlaylist:(NSArray *)playlist title:(NSString *)title;
- (void)pause;
- (void)resume;
- (void)togglePlayPause;
- (void)stop;
- (void)playNext;
- (void)playPrevious;

- (void)updateNowPlayingArtwork:(UIImage *)artwork;
- (void)handleRemoteControlEvent:(UIEvent *)event;

- (void)setSleepTimerMinutes:(NSInteger)minutes;
- (NSString *)stateDisplayText;
- (BOOL)isLivePlaying;      // YES only in RRAudioStatePlaying (green LED)
- (BOOL)isTransportPlaying; // YES in Playing/Buffering/Reconnecting (pause icon)

@end
