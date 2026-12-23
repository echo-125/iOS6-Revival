#import "PPImageView.h"
#import <QuartzCore/QuartzCore.h>
#import "PPImageCache.h"
#import "PPTheme.h"
#import "LegacyNetworkKit.h"

static NSOperationQueue *PPImageViewDownloadQueue(void) {
    static NSOperationQueue *queue = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = [[NSOperationQueue alloc] init];
        queue.name = @"com.piliplus.ios6.imagedownload";
        queue.maxConcurrentOperationCount = 10;
    });
    return queue;
}

static NSOperationQueue *PPImageViewDecodeQueue(void) {
    static NSOperationQueue *queue = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = [[NSOperationQueue alloc] init];
        queue.name = @"com.piliplus.ios6.imagedecode";
        queue.maxConcurrentOperationCount = 3;
    });
    return queue;
}

@implementation PPImageView {
    UIImageView *_placeholderView;
    UIImageView *_brokenView;
    NSBlockOperation *_downloadOperation;
    NSBlockOperation *_decodeOperation;
    LNKTask *_activeTask;
    NSUInteger _requestGeneration;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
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

- (void)dealloc {
    LNKTask *task = nil;
    @synchronized (self) {
        task = _activeTask;
        _activeTask = nil;
    }
    [task cancel];
    [_downloadOperation cancel];
    [_decodeOperation cancel];
}

- (void)cancelLoading {
    _requestGeneration += 1;
    LNKTask *task = nil;
    @synchronized (self) {
        task = _activeTask;
        _activeTask = nil;
    }
    [task cancel];
    [_downloadOperation cancel];
    [_decodeOperation cancel];
    _downloadOperation = nil;
    _decodeOperation = nil;
    _requestedURLString = @"";
    if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO);
}

- (void)attachTask:(LNKTask *)task forGeneration:(NSUInteger)generation {
    BOOL shouldCancel = NO;
    @synchronized (self) {
        if (generation != _requestGeneration) {
            shouldCancel = YES;
        } else {
            _activeTask = task;
        }
    }
    if (shouldCancel) [task cancel];
}

- (void)clearTaskForGeneration:(NSUInteger)generation {
    @synchronized (self) {
        if (generation == _requestGeneration) _activeTask = nil;
    }
}

- (void)setImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height {
    [self cancelLoading];
    NSString *key = urlString ?: @"";
    NSUInteger generation = _requestGeneration;
    _avatarDiameter = 0.0;
    self.backgroundColor = [PPTheme placeholderBackground];
    self.opaque = YES;
    self.clipsToBounds = YES;
    self.layer.masksToBounds = YES;
    self.layer.cornerRadius = 0.0;
    _requestedURLString = [key copy];
    self.image = nil;
    _brokenView.hidden = YES;
    _placeholderView.hidden = ([key length] == 0);
    if ([key length] == 0) return;
    if (self.onLoadingStateChanged) self.onLoadingStateChanged(YES);
    NSString *normalized = [PPImageCache normalizedJPEGURLString:key width:width height:height];
    UIImage *memoryHit = [[PPImageCache sharedCache] imageForURLString:normalized];
    if (memoryHit != nil) {
        self.image = memoryHit;
        _placeholderView.hidden = YES;
        if (self.onLoadingStateChanged) self.onLoadingStateChanged(NO);
        return;
    }
    NSString *expected = [key copy];
    __weak PPImageView *weakSelf = self;
    __weak NSBlockOperation *weakDownload = nil;
    NSString *normalizedKey = normalized;
    NSBlockOperation *download = [NSBlockOperation blockOperationWithBlock:^{
        @autoreleasepool {
            if (weakDownload.isCancelled) return;
            PPImageCache *cache = [PPImageCache sharedCache];
            BOOL owner = [cache beginInFlightForNormalizedURL:normalizedKey];
            if (!owner) {
                // v1.4.1 (review P1-02): sleep on the owner's condition instead of
                // spinning for up to 5 s; cancelLoading wakes us immediately.
                [cache waitForInFlightURL:normalizedKey timeout:10.0 cancelled:^BOOL{ return weakDownload.isCancelled; }];
            }
            if (weakDownload.isCancelled) { if (owner) [cache endInFlightForNormalizedURL:normalizedKey]; return; }
            PPImageFetchResult *result = [cache fetchImageDataFromSourceURL:expected width:width height:height forceReload:NO taskHandler:^(LNKTask *task) {
                PPImageView *ss = weakSelf;
                if (ss != nil) [ss attachTask:task forGeneration:generation];
                else [task cancel];
            } error:NULL];
            {
                PPImageView *ss = weakSelf;
                if (ss != nil) [ss clearTaskForGeneration:generation];
            }
            if (result == nil) { if (owner) [cache endInFlightForNormalizedURL:normalizedKey]; }
            if (weakDownload.isCancelled || result == nil) return;
            if (result.image != nil) {
                if (owner) [cache endInFlightForNormalizedURL:normalizedKey];
                UIImage *image = result.image;
                dispatch_async(dispatch_get_main_queue(), ^{
                    PPImageView *strongSelf = weakSelf;
                    if (strongSelf == nil || generation != strongSelf->_requestGeneration || strongSelf.avatarDiameter > 0.0 || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                    strongSelf->_downloadOperation = nil;
                    strongSelf->_decodeOperation = nil;
                    strongSelf.image = image;
                    strongSelf->_placeholderView.hidden = YES;
                    strongSelf->_brokenView.hidden = YES;
                    if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
                });
                return;
            }
            __weak NSBlockOperation *weakDecode = nil;
            NSBlockOperation *decode = [NSBlockOperation blockOperationWithBlock:^{
                @autoreleasepool {
                    if (weakDecode.isCancelled || weakDownload.isCancelled) {
                        if (owner) [cache endInFlightForNormalizedURL:normalizedKey];
                        return;
                    }
                    UIImage *image = [cache decodeImageResult:result width:width height:height];
                    if (owner) [cache endInFlightForNormalizedURL:normalizedKey];
                    if (weakDecode.isCancelled || weakDownload.isCancelled) return;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PPImageView *strongSelf = weakSelf;
                        if (strongSelf == nil || generation != strongSelf->_requestGeneration || strongSelf.avatarDiameter > 0.0 || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                        strongSelf->_downloadOperation = nil;
                        strongSelf->_decodeOperation = nil;
                        if (image == nil) {
                            strongSelf->_placeholderView.hidden = YES;
                            strongSelf->_brokenView.hidden = NO;
                        } else {
                            strongSelf.image = image;
                            strongSelf->_placeholderView.hidden = YES;
                            strongSelf->_brokenView.hidden = YES;
                        }
                        if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
                    });
                }
            }];
            decode.queuePriority = NSOperationQueuePriorityVeryHigh;
            weakDecode = decode;
            dispatch_async(dispatch_get_main_queue(), ^{
                PPImageView *strongSelf = weakSelf;
                if (strongSelf != nil && generation == strongSelf->_requestGeneration && !weakDownload.isCancelled) {
                    strongSelf->_decodeOperation = decode;
                }
            });
            [PPImageViewDecodeQueue() addOperation:decode];
        }
    }];
    download.queuePriority = NSOperationQueuePriorityVeryHigh;
    _downloadOperation = download;
    weakDownload = download;
    [PPImageViewDownloadQueue() addOperation:download];
}

- (void)setAvatarURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    [self cancelLoading];
    NSString *key = urlString ?: @"";
    NSUInteger generation = _requestGeneration;
    _avatarDiameter = diameter > 0.0 ? diameter : 0.0;
    self.backgroundColor = [UIColor clearColor];
    self.opaque = NO;
    self.clipsToBounds = NO;
    self.layer.masksToBounds = NO;
    self.layer.cornerRadius = 0.0;
    _requestedURLString = [key copy];
    self.image = nil;
    _brokenView.hidden = YES;
    _placeholderView.hidden = ([key length] == 0);
    if ([key length] == 0 || _avatarDiameter <= 0.0) return;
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
    __weak NSBlockOperation *weakOperation = nil;
    NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{
        @autoreleasepool {
            if (weakOperation.isCancelled) return;
            BOOL owner = [cache beginInFlightForNormalizedURL:normalized];
            if (!owner) {
                [cache waitForInFlightURL:normalized timeout:10.0 cancelled:^BOOL{ return weakOperation.isCancelled; }];
            }
            if (weakOperation.isCancelled) {
                if (owner) [cache endInFlightForNormalizedURL:normalized];
                return;
            }
            UIImage *cachedRound = [cache circularAvatarForURLString:normalized diameter:wantedDiameter];
            if (cachedRound != nil) {
                if (owner) [cache endInFlightForNormalizedURL:normalized];
                dispatch_async(dispatch_get_main_queue(), ^{
                    PPImageView *strongSelf = weakSelf;
                    if (strongSelf == nil || generation != strongSelf->_requestGeneration || strongSelf.avatarDiameter != wantedDiameter || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                    strongSelf->_downloadOperation = nil;
                    strongSelf->_decodeOperation = nil;
                    strongSelf.image = cachedRound;
                    strongSelf->_placeholderView.hidden = YES;
                    strongSelf->_brokenView.hidden = YES;
                    if (strongSelf.onLoadingStateChanged) strongSelf.onLoadingStateChanged(NO);
                });
                return;
            }
            PPImageFetchResult *result = [cache fetchImageDataFromSourceURL:expected width:fetchSide height:fetchSide forceReload:NO taskHandler:^(LNKTask *task) {
                PPImageView *ss = weakSelf;
                if (ss != nil) [ss attachTask:task forGeneration:generation];
                else [task cancel];
            } error:NULL];
            {
                PPImageView *ss = weakSelf;
                if (ss != nil) [ss clearTaskForGeneration:generation];
            }
            if (weakOperation.isCancelled || result == nil) {
                if (owner) [cache endInFlightForNormalizedURL:normalized];
                return;
            }
            __weak NSBlockOperation *weakDecode = nil;
            NSBlockOperation *decode = [NSBlockOperation blockOperationWithBlock:^{
                @autoreleasepool {
                    if (weakDecode.isCancelled || weakOperation.isCancelled) {
                        if (owner) [cache endInFlightForNormalizedURL:normalized];
                        return;
                    }
                    UIImage *source = result.image ?: [cache decodeImageResult:result width:fetchSide height:fetchSide];
                    if (owner) [cache endInFlightForNormalizedURL:normalized];
                    UIImage *avatar = source != nil ? [cache circularAvatarForURLString:normalized diameter:wantedDiameter] : nil;
                    if (weakDecode.isCancelled || weakOperation.isCancelled) return;
                    dispatch_async(dispatch_get_main_queue(), ^{
                        PPImageView *strongSelf = weakSelf;
                        if (strongSelf == nil || generation != strongSelf->_requestGeneration || strongSelf.avatarDiameter != wantedDiameter || ![strongSelf.requestedURLString isEqualToString:expected]) return;
                        strongSelf->_downloadOperation = nil;
                        strongSelf->_decodeOperation = nil;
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
            }];
            decode.queuePriority = NSOperationQueuePriorityVeryHigh;
            weakDecode = decode;
            dispatch_async(dispatch_get_main_queue(), ^{
                PPImageView *strongSelf = weakSelf;
                if (strongSelf != nil && generation == strongSelf->_requestGeneration && !weakOperation.isCancelled) {
                    strongSelf->_decodeOperation = decode;
                }
            });
            [PPImageViewDecodeQueue() addOperation:decode];
        }
    }];
    operation.queuePriority = NSOperationQueuePriorityVeryHigh;
    _downloadOperation = operation;
    weakOperation = operation;
    [PPImageViewDownloadQueue() addOperation:operation];
}

@end
