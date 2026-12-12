#import "LMImageLoader.h"
#import "LMNetworkClient.h"
#import "LMStoragePaths.h"
#import "LMCrypto.h"
#import "LMTheme.h"
#import "LegacyNetworkKit.h"

static const NSUInteger kLMThumbBytesLimit = 8 * 1024 * 1024;
static const NSUInteger kLMThumbCountLimit = 240;
static const NSUInteger kLMLargeCountLimit = 6;
static const CGFloat kLMThumbSide = 88.0;
static const CGFloat kLMLargeSide = 400.0;

@interface LMImageRequest ()
@property (nonatomic, strong) LNKTask *task;
@property (nonatomic, assign) BOOL cancelled;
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
	radius:(CGFloat)radius canvas:(UIColor *)canvas {
	return [NSString stringWithFormat:@"%@|%.1f|%.1f|%@", urlString, side, radius,
		LMColorCacheKey(canvas ?: LMColorBase())];
}

- (UIImage *)bakeSource:(UIImage *)source side:(CGFloat)side radius:(CGFloat)radius
	canvas:(UIColor *)canvas {
	if (source == nil || side < 2.0) {
		return nil;
	}
	UIColor *canvasColor = canvas ?: LMColorBase();
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 1.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		[canvasColor setFill];
		CGContextFillRect(ctx, CGRectMake(0.0, 0.0, side, side));
	}
	UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0.0, 0.0, side, side)
		cornerRadius:radius];
	[clip addClip];
	CGFloat sw = source.size.width;
	CGFloat sh = source.size.height;
	if (sw > 0.0 && sh > 0.0) {
		CGFloat scale = MAX(side / sw, side / sh);
		CGFloat w = sw * scale;
		CGFloat h = sh * scale;
		[source drawInRect:CGRectMake((side - w) / 2.0, (side - h) / 2.0, w, h)];
	}
	// A hairline outline keeps very dark covers from dissolving into the page.
	UIBezierPath *border = [UIBezierPath bezierPathWithRoundedRect:
		CGRectMake(0.5, 0.5, side - 1.0, side - 1.0) cornerRadius:radius];
	[LMColorLineStrong() setStroke];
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
	NSUInteger cost = (NSUInteger)(image.size.width * image.size.height * 4.0);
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
		[self.thumbCache setObject:image forKey:key cost:cost];
		self.approxCost += cost;
	}
}

- (UIImage *)memoryImageForKey:(NSString *)key large:(BOOL)large {
	if ([key length] == 0) return nil;
	if (large) return [self.largeCache objectForKey:key];
	return [self.thumbCache objectForKey:key];
}

- (UIImage *)cachedImageForURL:(NSURL *)url {
	NSString *urlString = [url absoluteString];
	if ([urlString length] == 0) {
		return nil;
	}
	NSString *thumbKey = [self cacheKeyForURL:urlString side:kLMThumbSide
		radius:6.0 canvas:LMColorBase()];
	UIImage *thumb = [self memoryImageForKey:thumbKey large:NO];
	if (thumb != nil) return thumb;
	NSString *largeKey = [self cacheKeyForURL:urlString side:kLMLargeSide
		radius:10.0 canvas:LMColorBase()];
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
	NSString *urlString = [url absoluteString];
	if ([urlString length] == 0) {
		if (completion) completion(nil);
		return nil;
	}
	side = side > 2.0 ? side : kLMThumbSide;
	radius = radius > 0.0 ? radius : 6.0;
	UIColor *canvasColor = canvas ?: LMColorBase();
	BOOL large = (side >= 200.0);
	NSString *cacheKey = [self cacheKeyForURL:urlString side:side radius:radius
		canvas:canvasColor];
	UIImage *memory = [self memoryImageForKey:cacheKey large:large];
	if (memory != nil) {
		if (completion) completion(memory);
		return nil;
	}

	LMImageRequest *request = [[LMImageRequest alloc] init];
	dispatch_async(self.ioQueue, ^{
		NSData *disk = [NSData dataWithContentsOfFile:[self diskPathForKey:urlString]];
		if ([disk length] > 0) {
			UIImage *source = [UIImage imageWithData:disk];
			UIImage *image = [self bakeSource:source side:side radius:radius canvas:canvasColor];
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
					if (request.cancelled || [data length] == 0) {
						if (!request.cancelled && completion) completion(nil);
						return;
					}
					dispatch_async(self.ioQueue, ^{
						UIImage *source = [UIImage imageWithData:data];
						UIImage *image = [self bakeSource:source side:side radius:radius
							canvas:canvasColor];
						if (image != nil) {
							[data writeToFile:[self diskPathForKey:urlString] atomically:YES];
							[self storeImage:image key:cacheKey large:large];
						}
						dispatch_async(dispatch_get_main_queue(), ^{
							if (!request.cancelled && completion) completion(image);
						});
					});
				}];
		});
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
	NSString *fullKey = [NSString stringWithFormat:@"%@|%@", key, LMColorCacheKey(canvasColor)];
	UIImage *cached = [self.thumbCache objectForKey:fullKey];
	if (cached != nil) return cached;
	UIImage *baked = [self bakeSource:source side:side radius:radius canvas:canvasColor];
	if (baked != nil) {
		NSUInteger cost = (NSUInteger)(side * side * 4.0);
		[self.thumbCache setObject:baked forKey:fullKey cost:cost];
	}
	return baked ?: source;
}

- (void)clearMemoryCache {
	[self.thumbCache removeAllObjects];
	[self.largeCache removeAllObjects];
	[self.largeOrder removeAllObjects];
	self.approxCost = 0;
}

- (NSUInteger)currentCost {
	return self.approxCost;
}

- (NSUInteger)largeCacheCount {
	return [self.largeOrder count];
}

@end