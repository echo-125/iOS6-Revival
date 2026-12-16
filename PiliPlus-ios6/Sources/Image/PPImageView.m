#import "PPImageView.h"
#import "PPImageCache.h"
#import "PPTheme.h"

@implementation PPImageView

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [PPTheme groupBackground];
        self.contentMode = UIViewContentModeScaleAspectFill;
        self.clipsToBounds = YES;
        self.opaque = YES;
        _requestedURLString = @"";
    }
    return self;
}

- (void)cancelLoading {
    _requestedURLString = @"";
}

- (void)setImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height {
    NSString *key = urlString ?: @"";
    _requestedURLString = [key copy];
    self.image = nil;
    if ([key length] == 0) return;

    UIImage *memoryHit = [[PPImageCache sharedCache] imageForURLString:[[PPImageCache normalizedJPEGURLString:key width:width height:height] copy]];
    if (memoryHit != nil) {
        self.image = memoryHit;
        return;
    }
    NSString *expected = [key copy];
    __weak PPImageView *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        @autoreleasepool {
            PPImageCache *cache = [PPImageCache sharedCache];
            PPImageFetchResult *result = [cache fetchImageFromSourceURL:expected width:width height:height forceReload:NO error:NULL];
            UIImage *image = result.image;
            if (image == nil) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                PPImageView *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                if (![strongSelf.requestedURLString isEqualToString:expected]) return;
                strongSelf.image = image;
            });
        }
    });
}

@end
