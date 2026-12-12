#import <Foundation/Foundation.h>

@class LMTrack;
@class LMPlaybackResource;
@class LNKTask;

// A pluggable grey-track unlock source (pyncmd / kuwo / kugou).
@protocol LMResourceSource <NSObject>
@property (nonatomic, readonly, copy) NSString *sourceID;
@property (nonatomic, readonly, copy) NSString *displayName;
@property (nonatomic, assign) BOOL isEnabled;
@property (nonatomic, assign) NSInteger priority; // lower = higher priority
// Returns the in-flight task (or nil for a synchronous/failed reply) so the
// aggregator can cancel the slow sources once one of them wins.
- (LNKTask *)resolveTrack:(LMTrack *)track
               completion:(void (^)(LMPlaybackResource *resource, NSError *error))completion;
@end
