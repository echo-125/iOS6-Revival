#import <UIKit/UIKit.h>

@interface RRImageCache : NSObject

@property (nonatomic, readonly) NSInteger hitCount;
@property (nonatomic, readonly) NSInteger decodedCount;
@property (nonatomic, readonly) NSInteger failedCount;
@property (nonatomic, readonly) NSInteger httpsDecodedCount;
@property (nonatomic, readonly) NSInteger icoDecodedCount;
@property (nonatomic, readonly) NSUInteger memoryCountLimit;
@property (nonatomic, readonly) NSUInteger memoryCostLimit;

+ (instancetype)sharedCache;

// Station icons / favicons: target pixel = 80 for list sizes (<100pt), 240 for large sizes.
- (void)loadIconForURL:(NSString *)urlString
                  size:(CGFloat)size
            completion:(void (^)(UIImage *image, NSString *urlString))completion;

// Album artwork: pixelSize explicit (e.g. 240), cached in favicons/artworks (<= 15 MB).
- (void)loadArtworkForURL:(NSString *)urlString
                 pixelSize:(CGFloat)pixelSize
                completion:(void (^)(UIImage *image, NSString *urlString))completion;

- (void)clearMemoryCache;
- (void)clearDiskCache;
- (unsigned long long)diskCacheBytes;
- (NSString *)statsSummary;

@end