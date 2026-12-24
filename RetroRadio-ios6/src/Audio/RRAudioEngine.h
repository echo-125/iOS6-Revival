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

@interface RRAudioEngine : NSObject

@property (nonatomic, readonly) RRAudioState state;
@property (nonatomic, readonly, strong) RRStation *currentStation;
@property (nonatomic, readonly, copy) NSString *currentStreamTitle;
@property (nonatomic, readonly, copy) NSString *lastErrorMessage;
@property (nonatomic, readonly) double currentTimeSeconds;
@property (nonatomic, readonly) NSTimeInterval lastStartLatencyMs;
@property (nonatomic, readonly) NSInteger retryCount;
@property (nonatomic, readonly) NSInteger sleepTimerRemainingSeconds;
@property (nonatomic, copy) NSArray *playlist;
@property (nonatomic, assign) NSInteger currentPlaylistIndex;

+ (instancetype)sharedEngine;

- (void)configureAudioSession;
- (void)playStation:(RRStation *)station;
- (void)playStation:(RRStation *)station inPlaylist:(NSArray *)playlist;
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

@end
