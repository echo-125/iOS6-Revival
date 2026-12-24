#import "RRImageCache.h"
#import "RRHTTPClient.h"
#import "RRPreferences.h"
#import "RRTheme.h"
#include <CommonCrypto/CommonDigest.h>

@interface RRImageCache () {
	NSCache *_memCache;
	NSString *_diskDir;
	dispatch_queue_t _workQueue;
	NSMutableDictionary *_inFlight;
}
@end

@implementation RRImageCache

+ (instancetype)sharedCache {
	static RRImageCache *sCache = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sCache = [[RRImageCache alloc] init];
	});
	return sCache;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_memCache = [[NSCache alloc] init];
		_memCache.countLimit = 64;
		_memCache.totalCostLimit = 6 * 1024 * 1024; // 6 MB cap
		_diskDir = [RRCachesDir stringByAppendingPathComponent:@"favicons"];
		[[NSFileManager defaultManager] createDirectoryAtPath:_diskDir withIntermediateDirectories:YES attributes:nil error:NULL];
		_workQueue = dispatch_queue_create("com.example.retroradio.imgcache", DISPATCH_QUEUE_CONCURRENT);
		_inFlight = [NSMutableDictionary dictionary];
	}
	return self;
}

- (NSString *)md5ForString:(NSString *)str {
	const char *c = [str UTF8String];
	unsigned char digest[CC_MD5_DIGEST_LENGTH];
	CC_MD5(c, (CC_LONG)strlen(c), digest);
	NSMutableString *out = [NSMutableString stringWithCapacity:32];
	for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", digest[i]];
	return out;
}

- (NSUInteger)bitmapCostForImage:(UIImage *)img {
	CGImageRef cg = img.CGImage;
	if (!cg) return 4096;
	return CGImageGetWidth(cg) * CGImageGetHeight(cg) * 4;
}

- (void)loadIconForURL:(NSString *)urlString size:(CGFloat)size completion:(void (^)(UIImage *, NSString *))completion {
	if (!urlString || [urlString length] == 0 || (![urlString hasPrefix:@"http://"] && ![urlString hasPrefix:@"https://"])) {
		if (completion) completion(nil, urlString);
		return;
	}
	NSString *hash = [self md5ForString:urlString];
	NSString *memKey = [NSString stringWithFormat:@"%@|%.0f", hash, size];
	UIImage *cached = [_memCache objectForKey:memKey];
	if (cached) {
		if (completion) completion(cached, urlString);
		return;
	}

	NSString *diskPath = [_diskDir stringByAppendingPathComponent:[hash stringByAppendingString:@".img"]];
	dispatch_async(_workQueue, ^{
		NSData *diskData = [NSData dataWithContentsOfFile:diskPath];
		if (diskData && [diskData length] > 32) {
			UIImage *raw = [UIImage imageWithData:diskData];
			if (raw) {
				UIImage *baked = [RRTheme bakeRoundedArtwork:raw size:size radius:(size > 100 ? 8.0 : 6.0) glossy:YES];
				if (baked) {
					[self->_memCache setObject:baked forKey:memKey cost:[self bitmapCostForImage:baked]];
					dispatch_async(dispatch_get_main_queue(), ^{
						if (completion) completion(baked, urlString);
					});
					return;
				}
			}
		}

		// Deduplicate concurrent network fetches
		BOOL startFetch = NO;
		@synchronized (self->_inFlight) {
			NSMutableArray *cbs = self->_inFlight[memKey];
			if (!cbs) {
				cbs = [NSMutableArray array];
				self->_inFlight[memKey] = cbs;
				startFetch = YES;
			}
			if (completion) [cbs addObject:[completion copy]];
		}
		if (!startFetch) return;

		[[RRHTTPClient sharedClient] GETData:urlString timeout:8.0 completion:^(NSData *data, NSInteger statusCode, NSError *error) {
			if (error || statusCode < 200 || statusCode >= 300 || !data || [data length] < 32 || [data length] > 1024 * 1024) {
				[self finishKey:memKey image:nil url:urlString];
				return;
			}
			dispatch_async(self->_workQueue, ^{
				UIImage *raw = [UIImage imageWithData:data];
				UIImage *baked = nil;
				if (raw && raw.size.width >= 16 && raw.size.height >= 16) {
					[data writeToFile:diskPath atomically:YES];
					baked = [RRTheme bakeRoundedArtwork:raw size:size radius:(size > 100 ? 8.0 : 6.0) glossy:YES];
					if (baked) {
						[self->_memCache setObject:baked forKey:memKey cost:[self bitmapCostForImage:baked]];
					}
				}
				[self finishKey:memKey image:baked url:urlString];
			});
		}];
	});
}

- (void)finishKey:(NSString *)memKey image:(UIImage *)img url:(NSString *)url {
	NSArray *cbs = nil;
	@synchronized (_inFlight) {
		cbs = [_inFlight[memKey] copy];
		[_inFlight removeObjectForKey:memKey];
	}
	dispatch_async(dispatch_get_main_queue(), ^{
		for (void (^cb)(UIImage *, NSString *) in cbs) {
			cb(img, url);
		}
	});
}

- (void)clearMemoryCache {
	[_memCache removeAllObjects];
}

- (void)clearDiskCache {
	NSFileManager *fm = [NSFileManager defaultManager];
	[fm removeItemAtPath:_diskDir error:NULL];
	// Always recreate directory immediately so subsequent writes never fail silently!
	[fm createDirectoryAtPath:_diskDir withIntermediateDirectories:YES attributes:nil error:NULL];
	[self clearMemoryCache];
}

- (unsigned long long)diskCacheBytes {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *files = [fm contentsOfDirectoryAtPath:_diskDir error:NULL];
	unsigned long long total = 0;
	for (NSString *fn in files) {
		NSDictionary *attr = [fm attributesOfItemAtPath:[_diskDir stringByAppendingPathComponent:fn] error:NULL];
		total += [attr fileSize];
	}
	return total;
}

@end
