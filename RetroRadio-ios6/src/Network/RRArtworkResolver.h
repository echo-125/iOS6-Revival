#import <UIKit/UIKit.h>

extern NSString *const RRArtworkResolverDidResolveNotification;

@interface RRArtworkResolver : NSObject

@property (nonatomic, readonly) NSInteger resolveAttempts;
@property (nonatomic, readonly) NSInteger resolveSuccesses;
@property (nonatomic, readonly) NSInteger resolveFailures;
@property (nonatomic, readonly) BOOL lastResolutionSucceeded;
@property (nonatomic, readonly) BOOL lastResolutionDegraded;
@property (nonatomic, readonly, copy) NSString *lastResolvedStationUUID;
@property (nonatomic, readonly, copy) NSString *lastResolvedStreamTitle;
@property (nonatomic, readonly, copy) NSString *lastResolvedArtworkURL;

+ (instancetype)sharedResolver;
+ (BOOL)isNonMusicStreamTitle:(NSString *)streamTitle;

// Debounced 1.0s -> iTunes Search API -> artworkUrl100 replaced with 300x300bb.jpg
// -> RRImageCache (240px thumbnail + rounded/glossy pre-bake).
- (void)resolveArtworkForStreamTitle:(NSString *)streamTitle
                         stationUUID:(NSString *)stationUUID
                          completion:(void (^)(UIImage *image, NSString *artworkURL, NSError *error))completion;

- (void)cancelPending;

@end
