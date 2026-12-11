#import <Foundation/Foundation.h>

@class LMTrack;
@class LMPlaybackResource;

// A pluggable grey-track unlock source (pyncmd / kuwo / kugou).
@protocol LMResourceSource <NSObject>
@property (nonatomic, readonly, copy) NSString *sourceID;
@property (nonatomic, readonly, copy) NSString *displayName;
@property (nonatomic, assign) BOOL isEnabled;
@property (nonatomic, assign) NSInteger priority; // lower = higher priority
- (void)resolveTrack:(LMTrack *)track
          completion:(void (^)(LMPlaybackResource *resource, NSError *error))completion;
@end
