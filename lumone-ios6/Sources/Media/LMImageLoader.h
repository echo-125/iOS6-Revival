#import <UIKit/UIKit.h>

// A cancellable image request.
@interface LMImageRequest : NSObject
- (void)cancel;
@end

// Two-level cover loader.
//   L1 memory: thumbnails in NSCache (8 MB / 240), latest 6 400px covers in an
//              LRU for instant track switches.
//   L2 disk:   Library/Caches/lumone/covers/<md5>.png
// Images are decoded at scale 1.0 on a background queue and pre-baked into an
// opaque, dark-background-coloured bitmap with 6pt (list) / 10pt (player)
// rounded corners and a 1px hairline, so the UI layer never uses
// layer.cornerRadius / clearColor on a scrolling path.
@interface LMImageLoader : NSObject

+ (instancetype)shared;

- (LMImageRequest *)loadImageWithURL:(NSURL *)url
                          completion:(void (^)(UIImage *image))completion;
- (UIImage *)cachedImageForURL:(NSURL *)url;

// Full-size (400px) variant for the player page.
- (LMImageRequest *)loadLargeImageWithURL:(NSURL *)url
                               completion:(void (^)(UIImage *image))completion;

// General canvas-aware variant. The pre-baked bitmap's corners are filled with
// `canvas` (the destination background), so covers in the mini player (#161920)
// or the player page (#08090C) carry no black fringe. Cached by URL+size+canvas.
- (LMImageRequest *)loadImageWithURL:(NSURL *)url
                                side:(CGFloat)side
                              radius:(CGFloat)radius
                              canvas:(UIColor *)canvas
                          completion:(void (^)(UIImage *image))completion;
- (LMImageRequest *)loadImageWithURL:(NSURL *)url
                                side:(CGFloat)side
                              radius:(CGFloat)radius
                              canvas:(UIColor *)canvas
                         borderColor:(UIColor *)borderColor
                          completion:(void (^)(UIImage *image))completion;

// Pre-bake a locally supplied artwork (MPMediaItemArtwork) onto an opaque
// rounded bitmap with a 1px hairline, cached by key. The UI layer must never
// round corners with CALayer on a scrolling path.
- (UIImage *)prebakedArtwork:(UIImage *)source cacheKey:(NSString *)key
	side:(CGFloat)side radius:(CGFloat)radius;
- (UIImage *)prebakedArtwork:(UIImage *)source cacheKey:(NSString *)key
	side:(CGFloat)side radius:(CGFloat)radius canvas:(UIColor *)canvas;

- (void)clearMemoryCache;
// Wipes memory + the on-disk covers directory, then recreates the directory on
// the loader's io queue so later downloads cache normally again.
- (void)clearDiskCache;
- (NSUInteger)currentCost;
- (NSUInteger)largeCacheCount;

@end
