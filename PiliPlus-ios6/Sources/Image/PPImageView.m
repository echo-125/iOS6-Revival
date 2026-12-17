#import "PPImageView.h"
#import <QuartzCore/QuartzCore.h>
#import "PPImageCache.h"
#import "PPTheme.h"

@implementation PPImageView {
    UIImageView *_placeholderView;
    UIImageView *_brokenView;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        // v1.2.0: light-gray placeholder while loading (static glyph, never a spinner)
        // and a dark broken glyph on failure so it stays visible on the light fill.
        self.backgroundColor = [PPTheme placeholderBackground];
        self.contentMode = UIViewContentModeScaleAspectFill;
        self.clipsToBounds = YES;
        self.opaque = YES;
        _requestedURLString = @"";
        _avatarDiameter = 0.0;
        _placeholderView = [[UIImageView alloc] initWithFrame:CGRectMake((frame.size.width - 28.0)/2.0, (frame.size.height - 28.0)/2.0, 28.0, 28.0)];
        _placeholderView.image = [UIImage imageNamed:@"player_image_placeholder"];
        _placeholderView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
        _placeholderView.userInteractionEnabled = NO;
        _placeholderView.hidden = NO;
        [self addSubview:_placeholderView];
        _brokenView = [[UIImageView alloc] initWithFrame:_placeholderView.frame];
        _brokenView.image = [UIImage imageNamed:@"player_image_broken_dark"];
        _brokenView.autoresizingMask = _placeholderView.autoresizingMask;
        _brokenView.userInteractionEnabled = NO;
        _brokenView.hidden = YES;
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
    _avatarDiameter = 0.0;
    // Regular covers: light-gray fill while loading, rectangular clip.
    self.backgroundColor = [PPTheme placeholderBackground];
    self.opaque = YES;
    self.clipsToBounds = YES;
    self.layer.masksToBounds = YES;
    self.layer.cornerRadius = 0.0;
    _requestedURLString = [key copy];
    self.image = nil;
    _brokenView.hidden = YES;
    _placeholderView.hidden = ([key length] == 0);
    if ([key length] == 0) { if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO); return; }
    if (self.onLoadingStateChanged) self.onLoadingStateChanged(YES);

    UIImage *memoryHit = [[PPImageCache sharedCache] imageForURLString:[[PPImageCache normalizedJPEGURLString:key width:width height:height] copy]];
    if (memoryHit != nil) {
        self.image = memoryHit;
        _placeholderView.hidden = YES;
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
                    if (strongSelf == nil || strongSelf.avatarDiameter > 0.0 || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                    strongSelf->_placeholderView.hidden = YES;
                    strongSelf->_brokenView.hidden = NO;
                    if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
                });
                return;
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPImageView *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                if (strongSelf.avatarDiameter > 0.0 || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                strongSelf.image = image;
                strongSelf->_placeholderView.hidden = YES;
                strongSelf->_brokenView.hidden = YES;
                if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
            });
        }
    });
}

// v1.2.0 (audit P2-4): circular avatars. The circle is rasterized once by
// PPImageCache on the background fetch queue; the view just displays that
// already-round bitmap, so its layer never needs cornerRadius/masksToBounds.
- (void)setAvatarURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    NSString *key = urlString ?: @"";
    _avatarDiameter = diameter > 0.0 ? diameter : 0.0;
    // v1.2.0: avatars are already-round bitmaps. No layer cornerRadius /
    // masksToBounds, no opaque gray square behind the transparent corners.
    self.backgroundColor = [UIColor clearColor];
    self.opaque = NO;
    self.clipsToBounds = NO;
    self.layer.masksToBounds = NO;
    self.layer.cornerRadius = 0.0;
    _requestedURLString = [key copy];
    self.image = nil;
    _brokenView.hidden = YES;
    _placeholderView.hidden = ([key length] == 0);
    if ([key length] == 0 || _avatarDiameter <= 0.0) {
        if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO);
        return;
    }
    if (self.onLoadingStateChanged) self.onLoadingStateChanged(YES);
    PPImageCache *cache = [PPImageCache sharedCache];
    NSInteger side = (NSInteger)ceil(_avatarDiameter);
    NSInteger fetchSide = side <= 36 ? 96 : 160;
    NSString *normalized = [PPImageCache normalizedJPEGURLString:key width:fetchSide height:fetchSide];
    UIImage *round = [cache circularAvatarForURLString:normalized diameter:_avatarDiameter];
    if (round != nil) {
        self.image = round;
        _placeholderView.hidden = YES;
        if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO);
        return;
    }
    NSString *expected = [key copy];
    CGFloat wantedDiameter = _avatarDiameter;
    __weak PPImageView *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        @autoreleasepool {
            UIImage *avatar = [cache avatarImageForURLString:expected diameter:wantedDiameter];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPImageView *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                if (strongSelf.avatarDiameter != wantedDiameter || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                if (avatar == nil) {
                    strongSelf->_placeholderView.hidden = YES;
                    strongSelf->_brokenView.hidden = NO;
                } else {
                    strongSelf.image = avatar;
                    strongSelf->_placeholderView.hidden = YES;
                    strongSelf->_brokenView.hidden = YES;
                }
                if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
            });
        }
    });
}

@end
