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

- (UIImage *)bakeSource:(UIImage *)source side:(CGFloat)side radius:(CGFloat)radius {
	if (source == nil || side < 2.0) {
		return nil;
	}
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 1.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		[LMColorBase() setFill];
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

- (UIImage *)prebakedImageFromData:(NSData *)data large:(BOOL)large {
	if ([data length] == 0) {
		return nil;
	}
	UIImage *source = [UIImage imageWithData:data];
	if (source == nil) {
		return nil;
	}
	return [self bakeSource:source
		side:(large ? kLMLargeSide : kLMThumbSide)
		radius:(large ? 10.0 : 6.0)];
}

- (UIImage *)prebakedArtwork:(UIImage *)source cacheKey:(NSString *)key
	side:(CGFloat)side radius:(CGFloat)radius {
	if (source == nil || [key length] == 0) return source;
	UIImage *cached = [self.thumbCache objectForKey:key];
	if (cached != nil) return cached;
	UIImage *baked = [self bakeSource:source side:side radius:radius];
	if (baked != nil) {
		NSUInteger cost = (NSUInteger)(side * side * 4.0);
		[self.thumbCache setObject:baked forKey:key cost:cost];
	}
	return baked ?: source;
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

- (UIImage *)cachedImageForURL:(NSURL *)url {
	NSString *key = [url absoluteString];
	if ([key length] == 0) {
		return nil;
	}
	UIImage *thumb = [self.thumbCache objectForKey:key];
	if (thumb != nil) {
		return thumb;
	}
	return [self.largeCache objectForKey:key];
}

- (LMImageRequest *)loadImageWithURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
	return [self loadImageWithURL:url large:NO completion:completion];
}

- (LMImageRequest *)loadLargeImageWithURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
	return [self loadImageWithURL:url large:YES completion:completion];
}

- (LMImageRequest *)loadImageWithURL:(NSURL *)url
                               large:(BOOL)large
                          completion:(void (^)(UIImage *))completion {
	NSString *key = [url absoluteString];
	if ([key length] == 0) {
		if (completion) completion(nil);
		return nil;
	}
	UIImage *memory = [self cachedImageForURL:url];
	if (memory != nil) {
		if (completion) completion(memory);
		return nil;
	}

	LMImageRequest *request = [[LMImageRequest alloc] init];
	dispatch_async(self.ioQueue, ^{
		NSData *disk = [NSData dataWithContentsOfFile:[self diskPathForKey:key]];
		if ([disk length] > 0) {
			UIImage *image = [self prebakedImageFromData:disk large:large];
			if (image != nil) {
				[self storeImage:image key:key large:large];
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
			request.task = [[LMNetworkClient mediaClient] GET:key headers:nil
				completion:^(LNKResponse *resp, NSData *data, NSError *error) {
					if (request.cancelled || [data length] == 0) {
						if (!request.cancelled && completion) completion(nil);
						return;
					}
					dispatch_async(self.ioQueue, ^{
						UIImage *image = [self prebakedImageFromData:data large:large];
						if (image != nil) {
							[data writeToFile:[self diskPathForKey:key] atomically:YES];
							[self storeImage:image key:key large:large];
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
