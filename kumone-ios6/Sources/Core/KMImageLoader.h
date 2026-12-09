#import <UIKit/UIKit.h>

// A cancellable image request. Holding it lets a reused cell or a fast track
// change abandon an in-flight download or local artwork decode immediately.
@interface KMImageRequest : NSObject
- (void)cancel;
@end

// Memory-only cover loader.
//
// Covers are never written to disk. List thumbnails (<= 160 px, i.e. 88x88) are
// cached in NSCache up to 8 MB (countLimit 240); the most recent 6 400x400
// player covers live in a dedicated 6-entry LRU cache for instant track switches.
@interface KMImageLoader : NSObject

+ (instancetype)shared;

// Loads `url`, calling `completion` on the main queue. The image is nil when
// the request was cancelled or failed. `completion` may be nil.
- (KMImageRequest *)loadImageWithURL:(NSURL *)url
						  completion:(void (^)(UIImage *image))completion;

// The image already in the cache for `url`, or nil. A cell uses this to paint
// a cached cover in the same run loop pass instead of waiting one turn for the
// async callback, which otherwise shows as a blank frame while scrolling.
- (UIImage *)cachedImageForURL:(NSURL *)url;

// Lazy-loads embedded artwork for a local MPMediaItem by persistent ID on the
// background decode queue at 1x scale (88px in NSCache, 400px in 6-cover LRU).
- (KMImageRequest *)loadLocalArtworkForPersistentID:(NSNumber *)persistentID
										  pixelSize:(NSInteger)pixelSize
										 completion:(void (^)(UIImage *image))completion;
- (UIImage *)cachedLocalArtworkForPersistentID:(NSNumber *)persistentID
									 pixelSize:(NSInteger)pixelSize;

// Drops everything in the cache. Called automatically on a memory warning.
- (void)clearMemoryCache;

// Current thumbnail cache cost in bytes and 400x400 LRU count, for diagnostics.
- (NSUInteger)currentCost;
- (NSUInteger)largeCacheCount;

@end
