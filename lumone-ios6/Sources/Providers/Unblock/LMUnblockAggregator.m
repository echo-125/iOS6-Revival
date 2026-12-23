#import "LMUnblockAggregator.h"
#import "LMPlaybackResource.h"
#import "LMTrack.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import "LegacyNetworkKit.h"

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
	// Strip a *trailing* version/parenthetical group only. Cutting at the first
	// "(" anywhere (the old behaviour) turned a title that legitimately starts
	// with one, e.g. "(Intro)", into an empty string, and the empty result then
	// failed every candidate comparison.
	NSRange open = [s rangeOfString:@"(" options:NSBackwardsSearch];
	if (open.location != NSNotFound && open.location > 0) {
		NSRange close = [s rangeOfString:@")" options:0
			range:NSMakeRange(open.location, [s length] - open.location)];
		if (close.location != NSNotFound) {
			s = [s substringToIndex:open.location];
		}
	}
	NSRange open2 = [s rangeOfString:@"（" options:NSBackwardsSearch];
	if (open2.location != NSNotFound && open2.location > 0) {
		NSRange close2 = [s rangeOfString:@"）" options:0
			range:NSMakeRange(open2.location, [s length] - open2.location)];
		if (close2.location != NSNotFound) {
			s = [s substringToIndex:open2.location];
		}
	}
	return LMNorm(s);
}

// Splits a combined artist string into comparable tokens. Providers variously
// join with " / ", "/", "、", "&" and "feat."; comparing the whole joined string
// against the whole joined string fails whenever the two sources list the
// collaborators in a different order or drop one of them.
static NSArray *LMArtistTokens(NSString *raw) {
	if (![raw isKindOfClass:[NSString class]] || [raw length] == 0) return @[];
	NSString *working = raw;
	static NSArray *separators = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		separators = @[@" / ", @"/", @"、", @"&", @"feat.", @"ft.", @"×"];
	});
	for (NSString *sep in separators) {
		working = [working stringByReplacingOccurrencesOfString:sep withString:@"|"];
	}
	NSMutableArray *tokens = [NSMutableArray array];
	for (NSString *piece in [working componentsSeparatedByString:@"|"]) {
		NSString *norm = LMNorm(piece);
		if ([norm length] > 0) [tokens addObject:norm];
	}
	return tokens;
}

// True when the two artist strings share at least one normalised token, in
// either direction (candidate may be a subset or a superset of the expected).
static BOOL LMArtistsMatch(NSString *candidate, NSString *expected) {
	if ([candidate length] == 0 || [expected length] == 0) return YES;
	NSArray *ca = LMArtistTokens(candidate);
	NSArray *ea = LMArtistTokens(expected);
	if ([ca count] == 0 || [ea count] == 0) return YES;
	for (NSString *a in ca) {
		for (NSString *b in ea) {
			if ([a isEqualToString:b]) return YES;
			// Also accept a containment match for stylised names such as
			// "周杰伦" vs "周杰倫" (different scripts normalise differently).
			if ([a length] >= 2 && [b length] >= 2 &&
				([a rangeOfString:b].location != NSNotFound ||
				 [b rangeOfString:a].location != NSNotFound)) {
				return YES;
			}
		}
	}
	return NO;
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
	if (!LMArtistsMatch(artist, expected.artist)) return NO;
	if (durationMs > 0 && expected.durationMs > 0) {
		NSInteger diff = durationMs - expected.durationMs;
		if (diff < 0) diff = -diff;
		if (diff > 5000) return NO;
	}
	return YES;
}

- (LNKTask *)resolveTrack:(LMTrack *)track
               completion:(void (^)(LMPlaybackResource *, NSError *))completion {
	NSArray *sources = [self enabledSources];
	if ([sources count] == 0) {
		if (completion) completion(nil, [NSError errorWithDomain:@"lumone.unblock" code:1
			userInfo:@{NSLocalizedDescriptionKey: @"无启用的解锁源"}]);
		return nil;
	}
	NSUInteger total = [sources count];
	__block NSUInteger remaining = total;
	__block BOOL finished = NO;
	NSMutableArray *tasks = [NSMutableArray array];
	NSObject *lock = [[NSObject alloc] init];

	void (^finish)(LMPlaybackResource *, NSError *) = ^(LMPlaybackResource *res, NSError *err) {
		NSArray *toCancel = nil;
		@synchronized (lock) {
			if (finished) return;
			finished = YES;
			// First acceptable answer wins: cancel the losers so their sockets
			// stop competing for the control plane's bandwidth.
			toCancel = [tasks copy];
		}
		for (id task in toCancel) {
			if ([task respondsToSelector:@selector(cancel)]) [task cancel];
		}
		if (completion) completion(res, err);
	};

	for (id<LMResourceSource> source in sources) {
		LNKTask *task = [source resolveTrack:track
			completion:^(LMPlaybackResource *resource, NSError *error) {
				@synchronized (lock) {
					if (finished) return;
					if (remaining > 0) remaining -= 1;
				}
				BOOL acceptable = NO;
				if (resource != nil) {
					NSString *u = resource.urlString ?: @"";
					NSString *lu = [u lowercaseString];
					// Lossless formats and Kuwo's 11 s placeholder clip are rejected:
					// AVFoundation on iOS 6 cannot decode FLAC/OGG/APE, and
					// /nf/resource/ is a spoken "please use Kuwo Music" clip.
					if ([lu rangeOfString:@".flac"].location == NSNotFound &&
						[lu rangeOfString:@".ogg"].location == NSNotFound &&
						[lu rangeOfString:@".ape"].location == NSNotFound &&
						[lu rangeOfString:@"/nf/resource/"].location == NSNotFound) {
						acceptable = YES;
					}
				}
				if (acceptable) {
					finish(resource, nil);
					return;
				}
				BOOL allFailed = NO;
				@synchronized (lock) {
					allFailed = (remaining == 0);
				}
				if (allFailed) {
					// Every source has now answered. Waiting for the 8 s fallback
					// timer here is what made a naturally failing track sit in
					// "loading" for the full 8 seconds before skipping.
					finish(nil, [NSError errorWithDomain:@"lumone.unblock" code:3
						userInfo:@{NSLocalizedDescriptionKey: @"所有解锁源均无可用地址"}]);
				}
			}];
		if (task != nil) {
			@synchronized (lock) {
				[tasks addObject:task];
			}
		}
	}

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			finish(nil, [NSError errorWithDomain:@"lumone.unblock" code:2
				userInfo:@{NSLocalizedDescriptionKey: @"解锁源超时"}]);
		});
	return nil;
}

@end
