#import "PPPreferences.h"

static NSString * const PPLayoutDoubleKey = @"PPLayoutDoubleColumn";
static NSString * const PPCDNModeKey = @"PPVideoCDNMode";
static NSString * const PPDefaultQualityKey = @"PPVideoDefaultQuality";
static NSString * const PPAutoPlayNextKey = @"PPVideoAutoPlayNext";
static NSString * const PPAutoResumeKey = @"PPVideoAutoResume";
static NSString * const PPRoutePreferenceKey = @"PPVideoRoutePreference";
static NSString * const PPDefaultSpeedKey = @"PPVideoDefaultSpeed";
static NSString * const PPDoubleTapSeekKey = @"PPVideoDoubleTapSeek";
static NSString * const PPImageCacheLimitKey = @"PPImageCacheLimitMB";
static NSString * const PPVideoCacheLimitKey = @"PPVideoAccelCacheLimitMB";

static BOOL PPCaseContains(NSString *value, NSString *needle) {
    return [value rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound;
}

@implementation PPPreferences

+ (instancetype)sharedPreferences {
    static PPPreferences *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPPreferences alloc] init];
    }
    return shared;
}

- (BOOL)doubleColumn {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PPLayoutDoubleKey];
}

- (void)setDoubleColumn:(BOOL)doubleColumn {
    [[NSUserDefaults standardUserDefaults] setBool:doubleColumn forKey:PPLayoutDoubleKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (PPCDNMode)cdnMode {
    NSInteger value = [[NSUserDefaults standardUserDefaults] integerForKey:PPCDNModeKey];
    if (value < PPCDNModeAuto || value > PPCDNModeAkamai) return PPCDNModeAuto;
    return (PPCDNMode)value;
}

- (void)setCdnMode:(PPCDNMode)cdnMode {
    if (cdnMode < PPCDNModeAuto || cdnMode > PPCDNModeAkamai) cdnMode = PPCDNModeAuto;
    [[NSUserDefaults standardUserDefaults] setInteger:(NSInteger)cdnMode forKey:PPCDNModeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (NSArray *)orderedCDNModes {
    return @[@(PPCDNModeAuto), @(PPCDNModeAli), @(PPCDNModeTencent), @(PPCDNModeHuawei),
             @(PPCDNModeOverseas), @(PPCDNModeAkamai)];
}

+ (NSString *)displayNameForCDNMode:(PPCDNMode)mode {
    switch (mode) {
        case PPCDNModeAuto: return @"自动（推荐）";
        case PPCDNModeAli: return @"阿里云镜像";
        case PPCDNModeTencent: return @"腾讯云镜像";
        case PPCDNModeHuawei: return @"华为云镜像";
        case PPCDNModeOverseas: return @"海外（香港）";
        case PPCDNModeAkamai: return @"Akamai（保持原 Host）";
        default: return @"自动（推荐）";
    }
}

+ (NSString *)rewriteHostForCDNMode:(PPCDNMode)mode {
    switch (mode) {
        case PPCDNModeAli: return @"upos-sz-mirrorali.bilivideo.com";
        case PPCDNModeTencent: return @"upos-sz-mirrorcos.bilivideo.com";
        case PPCDNModeHuawei: return @"upos-sz-mirrorhw.bilivideo.com";
        case PPCDNModeOverseas: return @"cn-hk-eq-bcache-01.bilivideo.com";
        default: return nil;
    }
}

+ (NSString *)applyCDNPreferenceToURLString:(NSString *)urlString mode:(PPCDNMode)mode {
    if (![urlString isKindOfClass:[NSString class]] || [urlString length] == 0) return urlString;
    NSString *newHost = [self rewriteHostForCDNMode:mode];
    if ([newHost length] == 0) return urlString; // Auto and Akamai never rewrite.

    NSRange schemeRange = [urlString rangeOfString:@"://"];
    if (schemeRange.location == NSNotFound) return urlString;
    NSUInteger authorityStart = NSMaxRange(schemeRange);
    NSCharacterSet *endSet = [NSCharacterSet characterSetWithCharactersInString:@"/?#"];
    NSRange tailRange = [urlString rangeOfCharacterFromSet:endSet
                                                  options:0
                                                    range:NSMakeRange(authorityStart, [urlString length] - authorityStart)];
    NSUInteger authorityEnd = (tailRange.location == NSNotFound) ? [urlString length] : tailRange.location;
    NSString *authority = [urlString substringWithRange:NSMakeRange(authorityStart, authorityEnd - authorityStart)];
    NSString *host = authority;
    NSRange colon = [authority rangeOfString:@":"];
    if (colon.location != NSNotFound) host = [authority substringToIndex:colon.location];
    NSString *lowerHost = [host lowercaseString];
    if (![lowerHost hasPrefix:@"upos-"]) return urlString;
    if (PPCaseContains(lowerHost, @"akamaized") || PPCaseContains(lowerHost, @"mcdn")) return urlString;

    NSString *suffix = colon.location != NSNotFound ? [authority substringFromIndex:colon.location] : @"";
    NSString *replacement = [newHost stringByAppendingString:suffix];
    return [NSString stringWithFormat:@"%@%@%@",
            [urlString substringToIndex:authorityStart], replacement,
            [urlString substringFromIndex:authorityEnd]];
}

+ (NSArray *)applyCDNPreferenceToCandidates:(NSArray *)candidates mode:(PPCDNMode)mode {
    NSMutableArray *result = [NSMutableArray array];
    NSMutableArray *akamai = [NSMutableArray array];
    if ([candidates isKindOfClass:[NSArray class]]) {
        for (id item in candidates) {
            if (![item isKindOfClass:[NSString class]] || [item length] == 0) continue;
            if (mode == PPCDNModeAkamai) {
                if (PPCaseContains(item, @"akamaized.net")) {
                    if (![akamai containsObject:item]) [akamai addObject:item];
                } else if (![result containsObject:item]) {
                    [result addObject:item];
                }
            } else {
                NSString *rewritten = [self applyCDNPreferenceToURLString:item mode:mode];
                if (![result containsObject:rewritten]) [result addObject:rewritten];
            }
        }
    }
    [result addObjectsFromArray:akamai];
    return [result copy];
}


- (NSInteger)defaultQuality {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPDefaultQualityKey] == nil) return 64;
    NSInteger v = [d integerForKey:PPDefaultQualityKey];
    return (v == 16) ? 16 : 64;
}
- (void)setDefaultQuality:(NSInteger)defaultQuality {
    [[NSUserDefaults standardUserDefaults] setInteger:(defaultQuality == 16 ? 16 : 64) forKey:PPDefaultQualityKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (BOOL)autoPlayNext {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPAutoPlayNextKey] == nil) return YES;
    return [d boolForKey:PPAutoPlayNextKey];
}
- (void)setAutoPlayNext:(BOOL)autoPlayNext {
    [[NSUserDefaults standardUserDefaults] setBool:autoPlayNext forKey:PPAutoPlayNextKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (BOOL)autoResume {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPAutoResumeKey] == nil) return YES;
    return [d boolForKey:PPAutoResumeKey];
}
- (void)setAutoResume:(BOOL)autoResume {
    [[NSUserDefaults standardUserDefaults] setBool:autoResume forKey:PPAutoResumeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)routePreference {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPRoutePreferenceKey] == nil) return 0;
    NSInteger v = [d integerForKey:PPRoutePreferenceKey];
    return (v >= 0 && v <= 2) ? v : 0;
}
- (void)setRoutePreference:(NSInteger)routePreference {
    if (routePreference < 0 || routePreference > 2) routePreference = 0;
    [[NSUserDefaults standardUserDefaults] setInteger:routePreference forKey:PPRoutePreferenceKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (float)defaultSpeed {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPDefaultSpeedKey] == nil) return 1.0f;
    float v = [d floatForKey:PPDefaultSpeedKey];
    return (v >= 0.75f && v <= 1.5f) ? v : 1.0f;
}
- (void)setDefaultSpeed:(float)defaultSpeed {
    if (defaultSpeed < 0.75f || defaultSpeed > 1.5f) defaultSpeed = 1.0f;
    [[NSUserDefaults standardUserDefaults] setFloat:defaultSpeed forKey:PPDefaultSpeedKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)doubleTapSeekSeconds {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPDoubleTapSeekKey] == nil) return 10;
    NSInteger v = [d integerForKey:PPDoubleTapSeekKey];
    return (v == 5 || v == 10 || v == 15 || v == 20) ? v : 10;
}
- (void)setDoubleTapSeekSeconds:(NSInteger)doubleTapSeekSeconds {
    if (!(doubleTapSeekSeconds == 5 || doubleTapSeekSeconds == 10 || doubleTapSeekSeconds == 15 || doubleTapSeekSeconds == 20)) doubleTapSeekSeconds = 10;
    [[NSUserDefaults standardUserDefaults] setInteger:doubleTapSeekSeconds forKey:PPDoubleTapSeekKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)imageCacheLimitMB {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPImageCacheLimitKey] == nil) return 64;
    return [d integerForKey:PPImageCacheLimitKey];
}
- (void)setImageCacheLimitMB:(NSInteger)imageCacheLimitMB {
    [[NSUserDefaults standardUserDefaults] setInteger:imageCacheLimitMB forKey:PPImageCacheLimitKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)videoCacheLimitMB {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPVideoCacheLimitKey] == nil) return 128;
    return [d integerForKey:PPVideoCacheLimitKey];
}
- (void)setVideoCacheLimitMB:(NSInteger)videoCacheLimitMB {
    [[NSUserDefaults standardUserDefaults] setInteger:videoCacheLimitMB forKey:PPVideoCacheLimitKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

@end
