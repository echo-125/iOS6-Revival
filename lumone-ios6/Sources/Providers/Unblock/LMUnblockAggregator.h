#import <Foundation/Foundation.h>
#import "LMResourceSource.h"

// Runs enabled sources concurrently, picks the first strictly-matching result,
// rejects lossless/placeholder formats, and returns a proxied resource.
@interface LMUnblockAggregator : NSObject

+ (instancetype)shared;

- (void)registerSource:(id<LMResourceSource>)source;
- (NSArray *)allSources;
- (NSArray *)enabledSources; // sorted by priority asc

- (void)resolveTrack:(LMTrack *)track
          completion:(void (^)(LMPlaybackResource *resource, NSError *error))completion;

// Strict-match helper exposed for tests.
+ (BOOL)isAcceptableCandidate:(NSString *)title
                     artist:(NSString *)artist
                   duration:(NSInteger)durationMs
                   expected:(LMTrack *)expected;

@end
