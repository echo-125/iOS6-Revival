#import "KMImageLoader.h"
#import <MediaPlayer/MediaPlayer.h>
#import "KMDiagnostics.h"

static const NSUInteger kKMImageCacheLimit = 8 * 1024 * 1024; // 8 MB for 88x88 thumbnails
static const NSUInteger kKMImageCountLimit = 240;
static const NSUInteger kKMLargeCoverLRUCapacity = 6;           // Recent 6 400x400 player covers
static const NSInteger kKMCacheMaxThumbnailPx = 160;

// A cold cover means the gateway fetches the full-size source from the CDN,
// resizes it and only then answers; measured up to 25 s on a slow WiFi link,
// which is exactly where the original 25 s budget started failing. A timeout
// only costs a blank cover, so a generous one is the right trade.
static const NSTimeInterval kKMImageTimeout = 45.0;

#pragma mark - Request token

@interface KMImageRequest ()
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, weak) NSOperation *operation;
@property (nonatomic, strong) NSMutableData *data;
@property (nonatomic, assign) BOOL cancelled;
@property (nonatomic, copy) void (^completion)(UIImage *image);
@end

@implementation KMImageRequest

- (void)cancel {
	if (self.cancelled) {
		return;
	}
	self.cancelled = YES;
	[self.connection cancel];
	self.connection = nil;
	[self.operation cancel];
	self.operation = nil;
	// Release the block so the caller's captured objects are not kept alive by
	// a request nobody will read.
	self.completion = nil;
	self.data = nil;
}

@end

#pragma mark - Loader

@interface KMImageLoader () <NSURLConnectionDataDelegate>
@property (nonatomic, strong) NSCache *cache;
// Keys currently in the cache, so currentCost can be reported honestly.
@property (nonatomic, strong) NSMutableSet *keys;
// Requests in flight, so a memory warning can cancel them too.
//
// The delegate callbacks run on decodeQueue, which allows two concurrent
// operations, and each one adds to or removes from these collections. Mutating
// an NSMutableSet while another callback enumerates it raises
// "Collection was mutated while being enumerated", which killed the app as soon
// as a scrolling list had more than one cover in flight. Every access below is
// therefore serialised on `stateQueue`, and enumeration always walks a snapshot.
@property (nonatomic, strong) NSMutableSet *pending;
@property (nonatomic, strong) NSMutableSet *missingLocalKeys;
@property (nonatomic, strong) NSMutableDictionary *largeCoverCache;
@property (nonatomic, strong) NSMutableArray *largeCoverLRU;
@property (nonatomic, strong) dispatch_queue_t stateQueue;
@property (nonatomic, strong) NSOperationQueue *decodeQueue;
@end

@implementation KMImageLoader

+ (instancetype)shared {
	static KMImageLoader *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMImageLoader alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_cache = [[NSCache alloc] init];
		[_cache setTotalCostLimit:kKMImageCacheLimit];
		[_cache setCountLimit:kKMImageCountLimit];
		_keys = [NSMutableSet set];
		_pending = [NSMutableSet set];
		_missingLocalKeys = [NSMutableSet set];
		_largeCoverCache = [NSMutableDictionary dictionaryWithCapacity:kKMLargeCoverLRUCapacity];
		_largeCoverLRU = [NSMutableArray arrayWithCapacity:kKMLargeCoverLRUCapacity];
		_stateQueue = dispatch_queue_create("com.kumone.ios6.imageloader.state", NULL);
		_decodeQueue = [[NSOperationQueue alloc] init];
		[_decodeQueue setMaxConcurrentOperationCount:2];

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

- (void)handleMemoryWarning:(NSNotification *)notification {
	[[KMDiagnostics shared] log:@"image loader: memory warning, clearing cache"];
	[self clearMemoryCache];
}

// Runs `block` with exclusive access to the loader's mutable collections. The
// queue is serial, so it is a lock in all but name, and it cannot deadlock the
// way a recursive lock misuse would.
- (void)withState:(void (^)(void))block {
	dispatch_sync(self.stateQueue, block);
}

- (void)clearMemoryCache {
	[self.cache removeAllObjects];
	__block NSArray *requests = nil;
	[self withState:^{
		[self.keys removeAllObjects];
		[self.missingLocalKeys removeAllObjects];
		[self.largeCoverCache removeAllObjects];
		[self.largeCoverLRU removeAllObjects];
		requests = [self.pending copy];
		[self.pending removeAllObjects];
	}];
	// Cancelling outside the queue: -cancel touches the connection, and a
	// connection callback would otherwise re-enter the queue and wait on it.
	for (KMImageRequest *request in requests) {
		[request cancel];
	}
}

- (NSUInteger)largeCacheCount {
	__block NSUInteger count = 0;
	[self withState:^{
		count = [self.largeCoverLRU count];
	}];
	return count;
}

- (void)storeLargeCover:(UIImage *)image forKey:(NSString *)key {
	if (image == nil || [key length] == 0) {
		return;
	}
	[self withState:^{
		[self.largeCoverCache setObject:image forKey:key];
		[self.largeCoverLRU removeObject:key];
		[self.largeCoverLRU addObject:key];
		while ([self.largeCoverLRU count] > kKMLargeCoverLRUCapacity) {
			NSString *evictKey = [self.largeCoverLRU objectAtIndex:0];
			[self.largeCoverLRU removeObjectAtIndex:0];
			[self.largeCoverCache removeObjectForKey:evictKey];
		}
	}];
}

- (UIImage *)cachedLargeCoverForKey:(NSString *)key {
	if ([key length] == 0) {
		return nil;
	}
	__block UIImage *found = nil;
	[self withState:^{
		found = [self.largeCoverCache objectForKey:key];
		if (found != nil) {
			[self.largeCoverLRU removeObject:key];
			[self.largeCoverLRU addObject:key];
		}
	}];
	return found;
}

- (NSUInteger)currentCost {
	// NSCache exposes neither its keys nor a total-cost getter, so the loader
	// keeps its own key list to make this number real.
	__block NSArray *keys = nil;
	[self withState:^{
		keys = [self.keys copy];
	}];
	NSUInteger total = 0;
	for (NSString *key in keys) {
		UIImage *image = [self.cache objectForKey:key];
		if (image != nil) {
			total += [self costForImage:image];
		} else {
			[self withState:^{
				[self.keys removeObject:key];
			}];
		}
	}
	return total;
}

- (NSUInteger)costForImage:(UIImage *)image {
	CGImageRef cgImg = [image CGImage];
	if (cgImg != NULL) {
		return (NSUInteger)(CGImageGetWidth(cgImg) * CGImageGetHeight(cgImg) * 4);
	}
	CGSize size = [image size];
	CGFloat scale = [image scale];
	return (NSUInteger)(size.width * scale * size.height * scale * 4.0);
}

// Decodes into an opaque 1x-pixel bitmap off the main thread using pure
// CoreGraphics (thread-safe on decodeQueue, zero UIKit graphics-stack state).
- (UIImage *)decodedOpaqueImageFromImage:(UIImage *)source pixelSize:(NSInteger)pixelSize {
	if (source == nil) {
		return nil;
	}
	CGSize targetSize = (pixelSize > 0)
		? CGSizeMake((CGFloat)pixelSize, (CGFloat)pixelSize)
		: [source size];
	size_t w = (size_t)llround(targetSize.width);
	size_t h = (size_t)llround(targetSize.height);
	if (w == 0 || h == 0) {
		return nil;
	}
	CGImageRef srcCG = [source CGImage];
	if (srcCG == NULL) {
		return source;
	}
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	if (cs == NULL) {
		return source;
	}
	CGBitmapInfo bitmapInfo = kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst;
	CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs, bitmapInfo);
	CGColorSpaceRelease(cs);
	if (ctx == NULL) {
		return source;
	}
	// White backdrop guarantees opacity even if the source carried alpha.
	CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 1.0);
	CGContextFillRect(ctx, CGRectMake(0.0, 0.0, (CGFloat)w, (CGFloat)h));
	CGContextDrawImage(ctx, CGRectMake(0.0, 0.0, (CGFloat)w, (CGFloat)h), srcCG);
	CGImageRef outCG = CGBitmapContextCreateImage(ctx);
	CGContextRelease(ctx);
	if (outCG == NULL) {
		return source;
	}
	UIImage *decoded = [UIImage imageWithCGImage:outCG scale:1.0 orientation:UIImageOrientationUp];
	CGImageRelease(outCG);
	return decoded ?: source;
}

- (UIImage *)decodedImageFromData:(NSData *)data {
	UIImage *source = [UIImage imageWithData:data];
	if (source == nil) {
		return nil;
	}
	return [self decodedOpaqueImageFromImage:source pixelSize:0];
}

- (KMImageRequest *)loadImageWithURL:(NSURL *)url
						  completion:(void (^)(UIImage *image))completion {
	if (url == nil) {
		if (completion) {
			completion(nil);
		}
		return nil;
	}

	NSString *key = [url absoluteString];
	UIImage *cached = [self.cache objectForKey:key] ?: [self cachedLargeCoverForKey:key];
	if (cached != nil) {
		if (completion) {
			// Already on the main queue when called from the UI; keep the
			// contract uniform by dispatching anyway.
			dispatch_async(dispatch_get_main_queue(), ^{
				completion(cached);
			});
		}
		return nil;
	}

	KMImageRequest *request = [[KMImageRequest alloc] init];
	request.data = [NSMutableData data];
	request.completion = completion;

	NSURLRequest *urlRequest = [NSURLRequest requestWithURL:url
												cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
											timeoutInterval:kKMImageTimeout];
	NSURLConnection *connection = [[NSURLConnection alloc] initWithRequest:urlRequest
																delegate:self
														startImmediately:NO];
	[connection setDelegateQueue:self.decodeQueue];
	request.connection = connection;
	// The connection needs to find its request again in the delegate callbacks.
	[self withState:^{
		[self.pending addObject:request];
	}];
	[connection start];
	return request;
}

- (UIImage *)cachedImageForURL:(NSURL *)url {
	if (url == nil) {
		return nil;
	}
	NSString *key = [url absoluteString];
	return [self.cache objectForKey:key] ?: [self cachedLargeCoverForKey:key];
}

#pragma mark - Local MPMediaItem artwork

- (NSString *)localArtworkKeyForPersistentID:(NSNumber *)persistentID pixelSize:(NSInteger)pixelSize {
	if (persistentID == nil || pixelSize <= 0) {
		return nil;
	}
	return [NSString stringWithFormat:@"local-artwork://%llu/%ld",
		[persistentID unsignedLongLongValue], (long)pixelSize];
}

- (UIImage *)cachedLocalArtworkForPersistentID:(NSNumber *)persistentID
									 pixelSize:(NSInteger)pixelSize {
	NSString *key = [self localArtworkKeyForPersistentID:persistentID pixelSize:pixelSize];
	if (key == nil) {
		return nil;
	}
	return [self.cache objectForKey:key] ?: [self cachedLargeCoverForKey:key];
}

- (KMImageRequest *)loadLocalArtworkForPersistentID:(NSNumber *)persistentID
										  pixelSize:(NSInteger)pixelSize
										 completion:(void (^)(UIImage *image))completion {
	NSString *key = [self localArtworkKeyForPersistentID:persistentID pixelSize:pixelSize];
	if (key == nil) {
		if (completion) {
			dispatch_async(dispatch_get_main_queue(), ^{
				completion(nil);
			});
		}
		return nil;
	}

	UIImage *cached = [self.cache objectForKey:key] ?: [self cachedLargeCoverForKey:key];
	if (cached != nil) {
		if (completion) {
			dispatch_async(dispatch_get_main_queue(), ^{
				completion(cached);
			});
		}
		return nil;
	}

	__block BOOL knownMissing = NO;
	[self withState:^{
		knownMissing = [self.missingLocalKeys containsObject:key];
	}];
	if (knownMissing) {
		if (completion) {
			dispatch_async(dispatch_get_main_queue(), ^{
				completion(nil);
			});
		}
		return nil;
	}

	KMImageRequest *request = [[KMImageRequest alloc] init];
	request.completion = completion;
	[self withState:^{
		[self.pending addObject:request];
	}];

	__weak KMImageLoader *weakSelf = self;
	__weak KMImageRequest *weakReq = request;
	NSBlockOperation *op = [[NSBlockOperation alloc] init];
	__weak NSBlockOperation *weakOp = op;
	[op addExecutionBlock:^{
		KMImageLoader *strongSelf = weakSelf;
		KMImageRequest *strongReq = weakReq;
		NSBlockOperation *strongOp = weakOp;
		if (strongSelf == nil || strongReq == nil || strongReq.cancelled ||
			(strongOp != nil && [strongOp isCancelled])) {
			if (strongSelf != nil && strongReq != nil) {
				[strongSelf withState:^{
					[strongSelf.pending removeObject:strongReq];
				}];
			}
			return;
		}

		UIImage *decoded = nil;
		BOOL hasArtworkObj = NO;
		@autoreleasepool {
			MPMediaPropertyPredicate *predicate =
				[MPMediaPropertyPredicate predicateWithValue:persistentID
												 forProperty:MPMediaItemPropertyPersistentID];
			MPMediaQuery *query = [[MPMediaQuery alloc] initWithFilterPredicates:
				[NSSet setWithObject:predicate]];
			NSArray *items = [query items];
			MPMediaItem *item = ([items count] > 0) ? [items objectAtIndex:0] : nil;
			MPMediaItemArtwork *artwork = [item valueForProperty:MPMediaItemPropertyArtwork];
			if (artwork != nil) {
				hasArtworkObj = YES;
				UIImage *rawImage = [artwork imageWithSize:CGSizeMake((CGFloat)pixelSize, (CGFloat)pixelSize)];
				decoded = [strongSelf decodedOpaqueImageFromImage:rawImage pixelSize:pixelSize];
			}
		}

		[strongSelf withState:^{
			[strongSelf.pending removeObject:strongReq];
			if (!hasArtworkObj) {
				[strongSelf.missingLocalKeys addObject:key];
			}
		}];

		void (^cb)(UIImage *) = strongReq.completion;
		strongReq.completion = nil;
		if (strongReq.cancelled || cb == nil) {
			return;
		}
		if (decoded != nil) {
			if (pixelSize <= kKMCacheMaxThumbnailPx) {
				[strongSelf.cache setObject:decoded forKey:key cost:[strongSelf costForImage:decoded]];
				[strongSelf withState:^{
					[strongSelf.keys addObject:key];
				}];
			} else {
				[strongSelf storeLargeCover:decoded forKey:key];
			}
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			cb(decoded);
		});
	}];
	request.operation = op;
	[self.decodeQueue addOperation:op];
	return request;
}

#pragma mark - NSURLConnectionDataDelegate

// The connection carries no back-reference, so the request is looked up by
// identity. The enumeration runs on the state queue, which is what makes it safe
// against the other connection's callback mutating the set at the same moment.
- (KMImageRequest *)requestForConnection:(NSURLConnection *)connection {
	__block KMImageRequest *found = nil;
	[self withState:^{
		for (KMImageRequest *request in self.pending) {
			if (request.connection == connection) {
				found = request;
				break;
			}
		}
	}];
	return found;
}

// Removes a request from the pending set and hands back what the callback needs.
// Doing the removal inside the same critical section as the lookup means a
// finished request can never be found twice.
- (KMImageRequest *)takeRequestForConnection:(NSURLConnection *)connection {
	__block KMImageRequest *found = nil;
	[self withState:^{
		for (KMImageRequest *request in self.pending) {
			if (request.connection == connection) {
				found = request;
				break;
			}
		}
		if (found != nil) {
			[self.pending removeObject:found];
		}
	}];
	return found;
}

- (NSCachedURLResponse *)connection:(NSURLConnection *)connection
				  willCacheResponse:(NSCachedURLResponse *)cachedResponse {
	return nil;
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
	KMImageRequest *request = [self requestForConnection:connection];
	[request.data appendData:data];
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
	KMImageRequest *request = [self takeRequestForConnection:connection];
	if (request == nil) {
		return;
	}
	request.connection = nil;
	request.data = nil;
	void (^completion)(UIImage *) = request.completion;
	request.completion = nil;
	if (request.cancelled || completion == nil) {
		return;
	}
	[[KMDiagnostics shared] log:@"image loader: %@ failed: %@",
		[[connection originalRequest] URL], [error localizedDescription]];
	dispatch_async(dispatch_get_main_queue(), ^{
		completion(nil);
	});
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
	KMImageRequest *request = [self takeRequestForConnection:connection];
	if (request == nil) {
		return;
	}
	request.connection = nil;

	NSData *data = request.data;
	request.data = nil;
	void (^completion)(UIImage *) = request.completion;
	request.completion = nil;

	if (request.cancelled || completion == nil) {
		return;
	}

	// Decode on the background queue we are already on, inside an autoreleasepool
	// so the compressed NSData and temporary source UIImage free immediately.
	UIImage *decoded = nil;
	@autoreleasepool {
		decoded = [self decodedImageFromData:data];
	}
	if (decoded != nil) {
		CGImageRef cgImg = [decoded CGImage];
		NSUInteger pxW = cgImg ? CGImageGetWidth(cgImg) : (NSUInteger)(decoded.size.width * decoded.scale);
		NSUInteger pxH = cgImg ? CGImageGetHeight(cgImg) : (NSUInteger)(decoded.size.height * decoded.scale);
		NSString *key = [[[connection originalRequest] URL] absoluteString];
		if (pxW <= (NSUInteger)kKMCacheMaxThumbnailPx && pxH <= (NSUInteger)kKMCacheMaxThumbnailPx) {
			[self.cache setObject:decoded forKey:key cost:[self costForImage:decoded]];
			[self withState:^{
				[self.keys addObject:key];
			}];
		} else {
			[self storeLargeCover:decoded forKey:key];
		}
	}
	dispatch_async(dispatch_get_main_queue(), ^{
		completion(decoded);
	});
}

@end
