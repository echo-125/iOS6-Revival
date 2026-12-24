#import <UIKit/UIKit.h>

@interface RRImageCache : NSObject

+ (instancetype)sharedCache;

- (void)loadIconForURL:(NSString *)urlString
				  size:(CGFloat)size
			completion:(void (^)(UIImage *image, NSString *urlString))completion;

- (void)clearMemoryCache;
- (void)clearDiskCache;
- (unsigned long long)diskCacheBytes;

@end
