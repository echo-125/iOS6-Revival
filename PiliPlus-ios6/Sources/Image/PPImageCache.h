#import <UIKit/UIKit.h>

@class LNKTask;

@interface PPImageFetchResult : NSObject
@property (nonatomic, copy, readonly) NSString *sourceURL;
@property (nonatomic, copy, readonly) NSString *normalizedURL;
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, copy, readonly) NSString *contentType;
@property (nonatomic, assign, readonly) NSUInteger byteLength;
@property (nonatomic, assign, readonly) BOOL jpegMagicOK;
@property (nonatomic, strong, readonly) UIImage *image;
@property (nonatomic, strong, readonly) NSData *rawData;
@property (nonatomic, assign, readonly) NSTimeInterval decodeMilliseconds;
@property (nonatomic, assign, readonly) BOOL memoryCacheHit;
@property (nonatomic, assign, readonly) BOOL diskCacheHit;
@end

@interface PPImageCache : NSObject

@property (nonatomic, assign) NSUInteger maxMemoryBytes;
@property (nonatomic, assign) NSUInteger maxMemoryCount;
@property (nonatomic, assign) unsigned long long maxDiskBytes;
@property (nonatomic, assign, readonly) unsigned long long currentDiskUsageBytes;
@property (nonatomic, assign, readonly) NSUInteger currentMemoryUsageBytes;

+ (instancetype)sharedCache;
+ (NSString *)normalizedJPEGURLString:(NSString *)sourceURL width:(NSInteger)width height:(NSInteger)height;

- (PPImageFetchResult *)fetchImageFromSourceURL:(NSString *)sourceURL
                                         width:(NSInteger)width
                                        height:(NSInteger)height
                                    forceReload:(BOOL)forceReload
                                         error:(NSError **)error;

- (PPImageFetchResult *)fetchImageDataFromSourceURL:(NSString *)sourceURL
                                         width:(NSInteger)width
                                        height:(NSInteger)height
                                    forceReload:(BOOL)forceReload
                                         error:(NSError **)error;
// Cancellable variant used by PPImageView so scrolling offscreen cancels the
// underlying LNKTask instead of pinning a download queue slot.
- (PPImageFetchResult *)fetchImageDataFromSourceURL:(NSString *)sourceURL
                                              width:(NSInteger)width
                                             height:(NSInteger)height
                                        forceReload:(BOOL)forceReload
                                        taskHandler:(void (^)(LNKTask *task))taskHandler
                                              error:(NSError **)error;
- (UIImage *)decodeImageResult:(PPImageFetchResult *)result width:(NSInteger)width height:(NSInteger)height;
- (UIImage *)imageForURLString:(NSString *)urlString;
// v1.3.1: low-priority prefetch (JSON arrival / scroll-ahead).
- (void)prefetchImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height;
- (void)prefetchAvatarURLString:(NSString *)urlString diameter:(CGFloat)diameter;
- (void)cancelPrefetches;
- (BOOL)beginInFlightForNormalizedURL:(NSString *)normalizedURL;
- (void)endInFlightForNormalizedURL:(NSString *)normalizedURL;
- (BOOL)isInFlightForNormalizedURL:(NSString *)normalizedURL;
// v1.4.1: sleep-based wait for another loader's in-flight bitmap (no 15 ms spin).
- (void)waitForInFlightURL:(NSString *)normalizedURL
                   timeout:(NSTimeInterval)timeout
                 cancelled:(BOOL (^)(void))isCancelled;
- (void)storeImage:(UIImage *)image forURLString:(NSString *)urlString;
// v1.2.0 (audit P2-4): CPU pre-clipped circular avatar bitmap rendered once on
// the background fetch queue. Returned image is already round, so views never
// need layer.cornerRadius + masksToBounds (no on-screen offscreen rendering).
- (UIImage *)circularAvatarFromImage:(UIImage *)image diameter:(CGFloat)diameter;
// Same as above, but memoized in the memory cache by (url, diameter).
- (UIImage *)circularAvatarForURLString:(NSString *)urlString diameter:(CGFloat)diameter;
// Fetches (or reuses) the image and returns the pre-clipped circular bitmap.
- (UIImage *)avatarImageForURLString:(NSString *)urlString diameter:(CGFloat)diameter;
- (NSString *)diskCachePathForURLString:(NSString *)urlString;
- (void)clearMemoryCache;
- (void)clearDiskCache;
@end
