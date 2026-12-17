#import "PPImageView.h"
#import "PPImageCache.h"
#import "PPTheme.h"

@implementation PPImageView {
    UIImageView *_brokenView;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [PPTheme groupBackground];
        self.contentMode = UIViewContentModeScaleAspectFill;
        self.clipsToBounds = YES;
        self.opaque = YES;
        _requestedURLString = @"";
        _brokenView = [[UIImageView alloc] initWithFrame:CGRectMake((frame.size.width - 28.0)/2.0, (frame.size.height - 28.0)/2.0, 28.0, 28.0)];
        _brokenView.image = [UIImage imageNamed:@"player_image_broken_white"];
        _brokenView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        _brokenView.hidden = YES;
        _brokenView.userInteractionEnabled = NO;
        [self addSubview:_brokenView];
    }
    return self;
}

- (void)cancelLoading {
    _requestedURLString = @"";
    if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO);
}

- (void)setImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height {
    NSString *key = urlString ?: @"";
    _requestedURLString = [key copy];
    self.image = nil;
    _brokenView.hidden = YES;
    if ([key length] == 0) { if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO); return; }
    if (self.onLoadingStateChanged) self.onLoadingStateChanged(YES);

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
            if (image == nil) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    PPImageView *strongSelf = weakSelf;
                    if (strongSelf == nil || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                    strongSelf->_brokenView.hidden = NO;
                    if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
                });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPImageView *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                if (![strongSelf.requestedURLString isEqualToString:expected]) return;
                strongSelf.image = image;
                strongSelf->_brokenView.hidden = YES;
                if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
            });
        }
    });
}

@end
