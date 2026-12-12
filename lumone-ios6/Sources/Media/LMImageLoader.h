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

// Pre-bake a locally supplied artwork (MPMediaItemArtwork) onto an opaque
// rounded bitmap with a 1px hairline, cached by key. The UI layer must never
// round corners with CALayer on a scrolling path.
- (UIImage *)prebakedArtwork:(UIImage *)source cacheKey:(NSString *)key
	side:(CGFloat)side radius:(CGFloat)radius;

- (void)clearMemoryCache;
- (NSUInteger)currentCost;
- (NSUInteger)largeCacheCount;

@end
