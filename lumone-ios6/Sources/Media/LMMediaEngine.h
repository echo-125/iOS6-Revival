#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

typedef void (^LMMediaReadyBlock)(BOOL ok, NSTimeInterval readyMs, NSError *error);

// Pure dual-AVPlayer engine. It only ever sees URLs (the loopback proxy URL or a
// local file URL) — it never parses provider JSON. One active player plus one
// preload player; both are torn down serially off the main thread.
@interface LMMediaEngine : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) AVPlayer *player;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, readonly) NSTimeInterval currentTime;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) NSTimeInterval lastMainThreadSwitchMs;
// Monotonic load counter. The KVO helper compares it so a late `status`
// callback for an already-superseded item cannot report a ready track.
@property (nonatomic, readonly) NSUInteger generation;
@property (nonatomic, copy) void (^onEnded)(void);

// Loads url into the active player. `completion` fires on the main queue once
// the item is ready (or fails). `autoPlay` starts playback immediately.
- (void)loadURL:(NSURL *)url autoPlay:(BOOL)autoPlay completion:(LMMediaReadyBlock)completion;

- (void)play;
- (void)pause;
- (void)stop;
- (void)seekTo:(NSTimeInterval)seconds completion:(void (^)(void))completion;

// Preload into the second player and promote in place when the URL matches.
- (void)preloadURL:(NSURL *)url;
- (BOOL)hasValidPreloadForURL:(NSURL *)url;
- (BOOL)promotePreloadedIfMatchesURL:(NSURL *)url;
- (void)clearPreload;

@end
