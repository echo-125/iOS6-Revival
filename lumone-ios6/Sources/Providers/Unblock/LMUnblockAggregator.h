#import <Foundation/Foundation.h>
#import "LMResourceSource.h"

@class LNKTask;

// Runs enabled sources concurrently, picks the first strictly-matching result,
// rejects lossless/placeholder formats, and returns a proxied resource.
@interface LMUnblockAggregator : NSObject

+ (instancetype)shared;

- (void)registerSource:(id<LMResourceSource>)source;
- (NSArray *)allSources;
- (NSArray *)enabledSources; // sorted by priority asc

// Runs enabled sources concurrently, picks the first strictly-matching result,
// rejects lossless/placeholder formats, and returns a proxied resource. The
// first acceptable answer cancels the sources still running, and an all-failed
// set answers immediately instead of waiting out the 8 s deadline.
- (LNKTask *)resolveTrack:(LMTrack *)track
               completion:(void (^)(LMPlaybackResource *resource, NSError *error))completion;

// Strict-match helper exposed for tests.
+ (BOOL)isAcceptableCandidate:(NSString *)title
                     artist:(NSString *)artist
                   duration:(NSInteger)durationMs
                   expected:(LMTrack *)expected;

@end
