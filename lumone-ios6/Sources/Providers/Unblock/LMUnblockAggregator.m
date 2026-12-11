#import "LMUnblockAggregator.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

static NSString *LMNorm(NSString *s) {
	if (![s isKindOfClass:[NSString class]]) return @"";
	NSString *lower = [s lowercaseString];
	NSMutableString *out = [NSMutableString string];
	NSCharacterSet *keep = [NSCharacterSet alphanumericCharacterSet];
	for (NSUInteger i = 0; i < [lower length]; i++) {
		unichar c = [lower characterAtIndex:i];
		if ([keep characterIsMember:c]) [out appendFormat:@"%C", c];
	}
	return out;
}

static NSString *LMVersionStripped(NSString *s) {
	if (![s isKindOfClass:[NSString class]]) return @"";
	NSRange open = [s rangeOfString:@"("];
	if (open.location != NSNotFound) s = [s substringToIndex:open.location];
	NSRange open2 = [s rangeOfString:@"（"];
	if (open2.location != NSNotFound) s = [s substringToIndex:open2.location];
	return LMNorm(s);
}

@implementation LMUnblockAggregator {
	NSMutableArray *_sources;
}

+ (instancetype)shared {
	static LMUnblockAggregator *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ shared = [[LMUnblockAggregator alloc] init]; });
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) _sources = [NSMutableArray array];
	return self;
}

- (void)registerSource:(id<LMResourceSource>)source {
	if (source == nil) return;
	for (id<LMResourceSource> s in _sources) {
		if ([[s sourceID] isEqualToString:[source sourceID]]) return;
	}
	[_sources addObject:source];
}

- (NSArray *)allSources { return [_sources copy]; }

- (NSArray *)enabledSources {
	NSMutableArray *out = [NSMutableArray array];
	for (id<LMResourceSource> s in _sources) if (s.isEnabled) [out addObject:s];
	[out sortUsingComparator:^NSComparisonResult(id<LMResourceSource> a, id<LMResourceSource> b) {
		if (a.priority < b.priority) return NSOrderedAscending;
		if (a.priority > b.priority) return NSOrderedDescending;
		return NSOrderedSame;
	}];
	return out;
}

+ (BOOL)isAcceptableCandidate:(NSString *)title artist:(NSString *)artist
                     duration:(NSInteger)durationMs expected:(LMTrack *)expected {
	if (expected == nil) return NO;
	if (LMVersionStripped(title).length == 0) return NO;
	if (![LMVersionStripped(title) isEqualToString:LMVersionStripped(expected.name)]) return NO;
	if ([artist length] > 0 && [expected.artist length] > 0) {
		if ([LMNorm(artist) rangeOfString:LMNorm(expected.artist)].location == NSNotFound) return NO;
	}
	if (durationMs > 0 && expected.durationMs > 0) {
		NSInteger diff = durationMs - expected.durationMs;
		if (diff < 0) diff = -diff;
		if (diff > 5000) return NO;
	}
	return YES;
}

- (void)resolveTrack:(LMTrack *)track
          completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSArray *sources = [self enabledSources];
	if ([sources count] == 0) {
		if (completion) completion(nil, [NSError errorWithDomain:@"lumone.unblock" code:1
			userInfo:@{NSLocalizedDescriptionKey: @"无启用的解锁源"}]);
		return;
	}
	__block BOOL finished = NO;
	NSMutableArray *tasks = [NSMutableArray array];
	NSObject *lock = [[NSObject alloc] init];

	void (^finish)(LMPlaybackResource *, NSError *) = ^(LMPlaybackResource *res, NSError *err) {
		@synchronized (lock) {
			if (finished) return;
			finished = YES;
		}
		if (completion) completion(res, err);
	};

	for (id<LMResourceSource> source in sources) {
		[source resolveTrack:track completion:^(LMPlaybackResource *resource, NSError *error) {
			@synchronized (lock) {
				if (finished) return;
			}
			if (resource == nil) return;
			NSString *u = resource.urlString ?: @"";
			NSString *lu = [u lowercaseString];
			if ([lu rangeOfString:@".flac"].location != NSNotFound ||
				[lu rangeOfString:@".ogg"].location != NSNotFound ||
				[lu rangeOfString:@".ape"].location != NSNotFound) {
				return; // reject lossless
			}
			finish(resource, nil);
		}];
	}
	(void)tasks;

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			finish(nil, [NSError errorWithDomain:@"lumone.unblock" code:2
				userInfo:@{NSLocalizedDescriptionKey: @"解锁源超时"}]);
		});
}

@end
