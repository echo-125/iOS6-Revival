#import "LMImageLoader.h"
#import "LMNetworkClient.h"
#import "LMStoragePaths.h"
#import "LMCrypto.h"
#import "LMTheme.h"
#import "LegacyNetworkKit.h"

static const NSUInteger kLMThumbBytesLimit = 6 * 1024 * 1024;
static const NSUInteger kLMThumbCountLimit = 160;
// Large covers are baked at @2x, so a 400pt entry is 800x800 px ~= 2.5 MB and a
// 248pt player cover ~= 1 MB. Six entries therefore cost up to 15 MB of the
// 55 MB budget; three still covers prev/current/next plus the lock screen.
static const NSUInteger kLMLargeCountLimit = 3;
static const CGFloat kLMThumbSide = 88.0;
static const CGFloat kLMLargeSide = 400.0;

@interface LMImageRequest ()
@property (nonatomic, strong) LNKTask *task;
// Read from the ioQueue and written from the main thread: must be atomic or
// the cached BOOL read can observe a torn/garbage value.
@property (atomic, assign) BOOL cancelled;
@end

@implementation LMImageRequest
- (void)cancel {
	self.cancelled = YES;
	[self.task cancel];
	self.task = nil;
}
@end

@interface LMImageLoader ()
@property (nonatomic, strong) NSCache *thumbCache;
@property (nonatomic, strong) NSMutableDictionary *largeCache;
@property (nonatomic, strong) NSMutableArray *largeOrder;
@property (nonatomic, strong) dispatch_queue_t ioQueue;
@property (nonatomic, copy) NSString *diskDirectory;
@property (nonatomic, assign) NSUInteger approxCost;
@end

@implementation LMImageLoader

+ (instancetype)shared {
	static LMImageLoader *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMImageLoader alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_thumbCache = [[NSCache alloc] init];
		_thumbCache.countLimit = kLMThumbCountLimit;
		_thumbCache.totalCostLimit = kLMThumbBytesLimit;
		_largeCache = [NSMutableDictionary dictionary];
		_largeOrder = [NSMutableArray array];
		_ioQueue = dispatch_queue_create("com.lumone.ios6.image", NULL);
		_diskDirectory = [[[LMStoragePaths shared] cachesDirectory] stringByAppendingPathComponent:@"covers"];
		[[NSFileManager defaultManager] createDirectoryAtPath:_diskDirectory
								  withIntermediateDirectories:YES attributes:nil error:NULL];
		[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(handleMemoryWarning:)
			name:UIApplicationDidReceiveMemoryWarningNotification
			object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)handleMemoryWarning:(NSNotification *)note {
	(void)note;
	[self clearMemoryCache];
}

- (NSString *)diskPathForKey:(NSString *)key {
	return [self.diskDirectory stringByAppendingPathComponent:
		[[LMCrypto md5HexOfString:key] stringByAppendingString:@".png"]];
}

- (NSString *)cacheKeyForURL:(NSString *)urlString side:(CGFloat)side
	radius:(CGFloat)radius canvas:(UIColor *)canvas borderColor:(UIColor *)borderColor {
	return [NSString stringWithFormat:@"%@|%.1f|%.1f|%@|%@", urlString, side, radius,
		LMColorCacheKey(canvas ?: LMColorBase()),
		LMColorCacheKey(borderColor ?: LMColorLineStrong())];
}

- (UIImage *)bakeSource:(UIImage *)source side:(CGFloat)side radius:(CGFloat)radius
	canvas:(UIColor *)canvas borderColor:(UIColor *)borderColor {
	if (source == nil || side < 2.0) {
		return nil;
	}
	UIColor *canvasColor = canvas ?: LMColorBase();
	UIColor *strokeColor = borderColor ?: LMColorLineStrong();
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		[canvasColor setFill];
		CGContextFillRect(ctx, CGRectMake(0.0, 0.0, side, side));
		CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
		CGContextSaveGState(ctx);
	}
	CGRect inner = CGRectMake(0.5, 0.5, side - 1.0, side - 1.0);
	UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:radius];
	[clip addClip];
	CGFloat sw = source.size.width;
	CGFloat sh = source.size.height;
	if (sw > 0.0 && sh > 0.0) {
		CGFloat scale = MAX(side / sw, side / sh);
		CGFloat w = sw * scale;
		CGFloat h = sh * scale;
		[source drawInRect:CGRectMake((side - w) / 2.0, (side - h) / 2.0, w, h)];
	}
	if (ctx != NULL) {
		CGContextRestoreGState(ctx);
	}
	// A hairline outline keeps very dark covers from dissolving into the page and
	// seals any 1px anti-aliased edge against the canvas colour.
	UIBezierPath *border = [UIBezierPath bezierPathWithRoundedRect:inner cornerRadius:radius];
	[strokeColor setStroke];
	border.lineWidth = 1.0;
	[border stroke];
	UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return result;
}

- (void)storeImage:(UIImage *)image key:(NSString *)key large:(BOOL)large {
	if (image == nil || [key length] == 0) {
		return;
	}
	CGFloat sc = image.scale > 0.0 ? image.scale : 1.0;
	NSUInteger cost = (NSUInteger)(image.size.width * sc * image.size.height * sc * 4.0);
	// _largeCache/_largeOrder/_approxCost are written from ioQueue decode blocks
	// and read from the main thread on every cell configure. NSCache is safe on
	// its own but NSMutableDictionary/NSMutableArray are not, so both halves of
	// the large LRU and the running cost counter live behind one lock.
	@synchronized (self) {
		if (large) {
			[self.largeCache setObject:image forKey:key];
			[self.largeOrder removeObject:key];
			[self.largeOrder addObject:key];
			while ([self.largeOrder count] > kLMLargeCountLimit) {
				NSString *victim = [self.largeOrder objectAtIndex:0];
				[self.largeCache removeObjectForKey:victim];
				[self.largeOrder removeObjectAtIndex:0];
			}
		} else {
			self.approxCost += cost;
		}
	}
	if (!large) {
		[self.thumbCache setObject:image forKey:key cost:cost];
	}
}

- (UIImage *)memoryImageForKey:(NSString *)key large:(BOOL)large {
	if ([key length] == 0) return nil;
	if (!large) return [self.thumbCache objectForKey:key];
	@synchronized (self) {
		return [self.largeCache objectForKey:key];
	}
}

- (UIImage *)cachedImageForURL:(NSURL *)url {
	NSString *urlString = [url absoluteString];
	if ([urlString length] == 0) {
		return nil;
	}
	NSString *thumbKey = [self cacheKeyForURL:urlString side:kLMThumbSide
		radius:6.0 canvas:LMColorBase() borderColor:LMColorLineStrong()];
	UIImage *thumb = [self memoryImageForKey:thumbKey large:NO];
	if (thumb != nil) return thumb;
	NSString *largeKey = [self cacheKeyForURL:urlString side:kLMLargeSide
		radius:10.0 canvas:LMColorBase() borderColor:LMColorLineStrong()];
	return [self memoryImageForKey:largeKey large:YES];
}

- (LMImageRequest *)loadImageWithURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
	return [self loadImageWithURL:url side:kLMThumbSide radius:6.0 canvas:LMColorBase()
		completion:completion];
}

- (LMImageRequest *)loadLargeImageWithURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
	return [self loadImageWithURL:url side:kLMLargeSide radius:10.0 canvas:LMColorBase()
		completion:completion];
}

- (LMImageRequest *)loadImageWithURL:(NSURL *)url large:(BOOL)large
	completion:(void (^)(UIImage *))completion {
	if (large) return [self loadLargeImageWithURL:url completion:completion];
	return [self loadImageWithURL:url completion:completion];
}

- (LMImageRequest *)loadImageWithURL:(NSURL *)url side:(CGFloat)side
	radius:(CGFloat)radius canvas:(UIColor *)canvas
	completion:(void (^)(UIImage *))completion {
	return [self loadImageWithURL:url side:side radius:radius canvas:canvas
		borderColor:LMColorLineStrong() completion:completion];
}

- (LMImageRequest *)loadImageWithURL:(NSURL *)url side:(CGFloat)side
	radius:(CGFloat)radius canvas:(UIColor *)canvas borderColor:(UIColor *)borderColor
	completion:(void (^)(UIImage *))completion {
	NSString *urlString = [url absoluteString];
	if ([urlString length] == 0) {
		if (completion) completion(nil);
		return nil;
	}
	side = side > 2.0 ? side : kLMThumbSide;
	radius = radius > 0.0 ? radius : 6.0;
	UIColor *canvasColor = canvas ?: LMColorBase();
	UIColor *strokeColor = borderColor ?: LMColorLineStrong();
	BOOL large = (side >= 200.0);
	NSString *cacheKey = [self cacheKeyForURL:urlString side:side radius:radius
		canvas:canvasColor borderColor:strokeColor];
	UIImage *memory = [self memoryImageForKey:cacheKey large:large];
	if (memory != nil) {
		if (completion) completion(memory);
		return nil;
	}

	LMImageRequest *request = [[LMImageRequest alloc] init];
	dispatch_async(self.ioQueue, ^{
		// Decoding and baking whole covers allocates megabyte-scale autoreleased
		// buffers; without a pool per item they only drain when the worker thread
		// happens to idle, which is what pushed RSS during long scrolls.
		@autoreleasepool {
			NSData *disk = [NSData dataWithContentsOfFile:[self diskPathForKey:urlString]];
			if ([disk length] > 0) {
				UIImage *source = [UIImage imageWithData:disk];
				UIImage *image = [self bakeSource:source side:side radius:radius
					canvas:canvasColor borderColor:strokeColor];
				if (image != nil) {
					[self storeImage:image key:cacheKey large:large];
					dispatch_async(dispatch_get_main_queue(), ^{
						if (!request.cancelled && completion) completion(image);
					});
					return;
				}
			}
			if (request.cancelled) {
				return;
			}
			dispatch_async(dispatch_get_main_queue(), ^{
				if (request.cancelled) {
					return;
				}
				request.task = [[LMNetworkClient mediaClient] GET:urlString headers:nil
					completion:^(LNKResponse *resp, NSData *data, NSError *error) {
						(void)resp; (void)error;
						if (request.cancelled || [data length] == 0) {
							if (!request.cancelled && completion) completion(nil);
							return;
						}
						dispatch_async(self.ioQueue, ^{
							@autoreleasepool {
								UIImage *source = [UIImage imageWithData:data];
								UIImage *image = [self bakeSource:source side:side radius:radius
									canvas:canvasColor borderColor:strokeColor];
								if (image != nil) {
									[data writeToFile:[self diskPathForKey:urlString] atomically:YES];
									[self storeImage:image key:cacheKey large:large];
								}
								dispatch_async(dispatch_get_main_queue(), ^{
									if (!request.cancelled && completion) completion(image);
								});
							}
						});
					}];
			});
		}
	});
	return request;
}

- (UIImage *)prebakedArtwork:(UIImage *)source cacheKey:(NSString *)key
	side:(CGFloat)side radius:(CGFloat)radius {
	return [self prebakedArtwork:source cacheKey:key side:side radius:radius canvas:LMColorBase()];
}

- (UIImage *)prebakedArtwork:(UIImage *)source cacheKey:(NSString *)key
	side:(CGFloat)side radius:(CGFloat)radius canvas:(UIColor *)canvas {
	if (source == nil || [key length] == 0) return source;
	UIColor *canvasColor = canvas ?: LMColorBase();
	NSString *fullKey = [NSString stringWithFormat:@"%@|%.1f|%.1f|%@", key, side, radius,
		LMColorCacheKey(canvasColor)];
	UIImage *cached = [self.thumbCache objectForKey:fullKey];
	if (cached != nil) return cached;
	UIImage *baked = [self bakeSource:source side:side radius:radius
		canvas:canvasColor borderColor:LMColorLineStrong()];
	if (baked != nil) {
		CGFloat sc = baked.scale > 0.0 ? baked.scale : 1.0;
		NSUInteger cost = (NSUInteger)(side * sc * side * sc * 4.0);
		[self.thumbCache setObject:baked forKey:fullKey cost:cost];
	}
	return baked ?: source;
}

- (void)clearMemoryCache {
	[self.thumbCache removeAllObjects];
	@synchronized (self) {
		[self.largeCache removeAllObjects];
		[self.largeOrder removeAllObjects];
		self.approxCost = 0;
	}
}

// Deletes the on-disk cover cache. The directory must be recreated immediately:
// every later write goes through diskPathForKey: -> stringByAppendingPathComponent:
// into this same directory, and a missing parent makes writeToFile: fail for the
// rest of the process lifetime (the "covers never cache again after clearing"
// bug). Called from the Me page, so removal happens off the main thread.
- (void)clearDiskCache {
	[self clearMemoryCache];
	NSString *directory = self.diskDirectory;
	if ([directory length] == 0) return;
	dispatch_async(self.ioQueue, ^{
		@autoreleasepool {
			NSFileManager *fm = [NSFileManager defaultManager];
			[fm removeItemAtPath:directory error:NULL];
			[fm createDirectoryAtPath:directory
		  withIntermediateDirectories:YES attributes:nil error:NULL];
		}
	});
}

- (NSUInteger)currentCost {
	@synchronized (self) {
		return self.approxCost;
	}
}

- (NSUInteger)largeCacheCount {
	@synchronized (self) {
		return [self.largeOrder count];
	}
}

@end