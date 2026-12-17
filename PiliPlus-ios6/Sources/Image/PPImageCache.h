#import <UIKit/UIKit.h>

@interface PPImageFetchResult : NSObject
@property (nonatomic, copy, readonly) NSString *sourceURL;
@property (nonatomic, copy, readonly) NSString *normalizedURL;
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, copy, readonly) NSString *contentType;
@property (nonatomic, assign, readonly) NSUInteger byteLength;
@property (nonatomic, assign, readonly) BOOL jpegMagicOK;
@property (nonatomic, strong, readonly) UIImage *image;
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

- (UIImage *)imageForURLString:(NSString *)urlString;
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
