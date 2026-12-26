#import "RRArtworkResolver.h"
#import "RRHTTPClient.h"
#import "RRImageCache.h"
#import "RRLogger.h"

NSString *const RRArtworkResolverDidResolveNotification = @"RRArtworkResolverDidResolveNotification";

static const NSTimeInterval kRRArtworkDebounceSeconds = 1.0;

@interface RRArtworkResolver () {
    NSUInteger _generation;
}
@property (nonatomic, readwrite) NSInteger resolveAttempts;
@property (nonatomic, readwrite) NSInteger resolveSuccesses;
@property (nonatomic, readwrite) NSInteger resolveFailures;
@property (nonatomic, readwrite) BOOL lastResolutionSucceeded;
@property (nonatomic, readwrite) BOOL lastResolutionDegraded;
@property (nonatomic, readwrite, copy) NSString *lastResolvedStationUUID;
@property (nonatomic, readwrite, copy) NSString *lastResolvedStreamTitle;
@property (nonatomic, readwrite, copy) NSString *lastResolvedArtworkURL;
@end

@implementation RRArtworkResolver

+ (instancetype)sharedResolver {
    static RRArtworkResolver *sResolver = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sResolver = [[RRArtworkResolver alloc] init];
    });
    return sResolver;
}

+ (BOOL)isNonMusicStreamTitle:(NSString *)streamTitle {
    if ([streamTitle length] == 0) return NO;
    NSArray *keywords = @[
        @"advert", @"advertisement", @"commercial", @"sponsor", @"station id",
        @"www.", @"http://", @"https://", @".com", @".co.uk", @".org", @".net"
    ];
    for (NSString *keyword in keywords) {
        if ([streamTitle rangeOfString:keyword options:NSCaseInsensitiveSearch].location != NSNotFound) {
            return YES;
        }
    }
    return NO;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _resolveAttempts = 0;
        _resolveSuccesses = 0;
        _resolveFailures = 0;
        _lastResolutionSucceeded = NO;
        _lastResolutionDegraded = NO;
    }
    return self;
}

- (void)cancelPending {
    _generation++;
}

- (NSString *)urlEncode:(NSString *)str {
    if (!str) return @"";
    CFStringRef enc = CFURLCreateStringByAddingPercentEscapes(kCFAllocatorDefault,
                                                              (__bridge CFStringRef)str,
                                                              NULL,
                                                              CFSTR("!*'();:@&=+$,/?%#[] "),
                                                              kCFStringEncodingUTF8);
    return CFBridgingRelease(enc) ?: @"";
}

- (void)resolveArtworkForStreamTitle:(NSString *)streamTitle
                         stationUUID:(NSString *)stationUUID
                          completion:(void (^)(UIImage *image, NSString *artworkURL, NSError *error))completion {
    NSString *title = [(streamTitle ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([title length] == 0 || [title rangeOfString:@" - "].location == NSNotFound) {
        return; // only "Artist - Title" style ICY titles are eligible
    }
    if ([RRArtworkResolver isNonMusicStreamTitle:title]) {
        _generation++; // also invalidate any in-flight ad-era debounce/request
        [[RRLogger sharedLogger] logFormat:@"ARTWORK skip non-music ICY title=\"%@\" (keep station cover)", title];
        return;
    }
    _generation++;
    NSUInteger gen = _generation;
    // Record latest request so callers can verify anti-cross-station guards
    self.lastResolvedStationUUID = stationUUID;
    self.lastResolvedStreamTitle = title;

    __weak RRArtworkResolver *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRRArtworkDebounceSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        RRArtworkResolver *ss = weakSelf;
        if (!ss || gen != ss->_generation) return; // superseded by a newer ICY title
        ss.resolveAttempts++;
        ss.lastResolutionSucceeded = NO;
        ss.lastResolutionDegraded = NO;
        ss.lastResolvedArtworkURL = nil;

        NSString *term = [ss urlEncode:title];
        NSString *searchURL = [NSString stringWithFormat:@"https://itunes.apple.com/search?term=%@&entity=song&limit=1", term];
        [[RRLogger sharedLogger] logFormat:@"ARTWORK query iTunes for \"%@\" (station=%@)", title, stationUUID ?: @"-"];

        [[RRHTTPClient sharedClient] GETJSON:searchURL timeout:6.0 completion:^(id json, NSInteger statusCode, NSError *error) {
            if (gen != ss->_generation) return;
            NSDictionary *item = nil;
            if (!error && statusCode >= 200 && statusCode < 300 && [json isKindOfClass:[NSDictionary class]]) {
                id results = ((NSDictionary *)json)[@"results"];
                if ([results isKindOfClass:[NSArray class]] && [results count] > 0 &&
                    [results[0] isKindOfClass:[NSDictionary class]]) {
                    item = results[0];
                }
            }
            NSString *art100 = [item[@"artworkUrl100"] isKindOfClass:[NSString class]] ? item[@"artworkUrl100"] : nil;
            if ([art100 length] == 0) {
                ss.resolveFailures++;
                ss.lastResolutionDegraded = YES;
                [[RRLogger sharedLogger] logFormat:@"ARTWORK degrade (no iTunes match) title=%@ status=%ld err=%@",
                    title, (long)statusCode, error.localizedDescription ?: @"no-result"];
                if (completion) completion(nil, nil, error ?: [NSError errorWithDomain:@"RRArtworkResolver" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"no artwork in iTunes response"}]);
                return;
            }
            NSString *art300 = [art100 stringByReplacingOccurrencesOfString:@"100x100bb" withString:@"300x300bb"];
            if ([art300 isEqualToString:art100]) art300 = art100;
            [[RRLogger sharedLogger] logFormat:@"ARTWORK hit iTunes artwork=%@", art300];
            [[RRImageCache sharedCache] loadArtworkForURL:art300 pixelSize:240.0 completion:^(UIImage *image, NSString *urlString) {
                if (gen != ss->_generation) return;
                if (!image) {
                    ss.resolveFailures++;
                    ss.lastResolutionDegraded = YES;
                    [[RRLogger sharedLogger] logFormat:@"ARTWORK degrade (image download failed) url=%@", art300];
                    if (completion) completion(nil, art300, [NSError errorWithDomain:@"RRArtworkResolver" code:-3 userInfo:@{NSLocalizedDescriptionKey: @"artwork download failed"}]);
                    return;
                }
                ss.resolveSuccesses++;
                ss.lastResolutionSucceeded = YES;
                ss.lastResolvedArtworkURL = art300;
                [[RRLogger sharedLogger] logFormat:@"ARTWORK resolved title=\"%@\" px=240 via static TLS", title];
                [[NSNotificationCenter defaultCenter] postNotificationName:RRArtworkResolverDidResolveNotification object:ss];
                if (completion) completion(image, art300, nil);
            }];
        }];
    });
}

@end
