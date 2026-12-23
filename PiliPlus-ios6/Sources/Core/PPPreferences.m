#import "PPPreferences.h"

// Legacy global layout key (pre-v1.2.0). Read once as a migration fallback for
// channels that have no explicit per-channel value yet; never written again.
static NSString * const PPLegacyLayoutDoubleKey = @"PPLayoutDoubleColumn";
static NSString * const PPLayoutChannelKeyPrefix = @"PPLayoutDoubleColumn.";
static NSString * const PPCDNModeKey = @"PPVideoCDNMode";
static NSString * const PPDefaultQualityKey = @"PPVideoDefaultQuality";
static NSString * const PPAutoPlayNextKey = @"PPVideoAutoPlayNext";
static NSString * const PPAutoResumeKey = @"PPVideoAutoResume";
static NSString * const PPRoutePreferenceKey = @"PPVideoRoutePreference";
// Retired keys (variable-speed playback removed in v1.2.0). Only cleaned up.
static NSString * const PPLegacyDefaultSpeedKey = @"PPVideoDefaultSpeed";
static NSString * const PPDoubleTapSeekKey = @"PPVideoDoubleTapSeek";
static NSString * const PPImageCacheLimitKey = @"PPImageCacheLimitMB";
static NSString * const PPVideoCacheLimitKey = @"PPVideoAccelCacheLimitMB";
static NSString * const PPLiveDoubleColumnKey = @"PPLiveDoubleColumn";
static NSString * const PPLiveDefaultQualityKey = @"PPLiveDefaultQuality";
static NSString * const PPDefaultStartupTabKey = @"PPDefaultStartupTab";
static NSString * const PPRememberLastHomeChannelKey = @"PPRememberLastHomeChannel";
static NSString * const PPLastHomeChannelKey = @"PPLastHomeChannel";
static NSString * const PPIncognitoModeKey = @"PPIncognitoMode";
static NSString * const PPBackgroundAudioOnEnterKey = @"PPBackgroundAudioOnEnter";

// v1.2.0 factory defaults.
static const NSInteger PPDefaultQualityValue = 16;          // 360P
static const NSInteger PPDefaultImageCacheLimitMB = 128;
static const NSInteger PPDefaultVideoCacheLimitMB = 256;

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

#pragma mark - Per-channel layout (v1.2.0)

+ (NSString *)displayNameForLayoutChannel:(PPLayoutChannel)channel {
    switch (channel) {
        case PPLayoutChannelRecommend: return @"推荐";
        case PPLayoutChannelHot: return @"热门";
        case PPLayoutChannelRanking: return @"排行";
        case PPLayoutChannelWeekly: return @"每周必看";
        case PPLayoutChannelSearch: return @"搜索结果";
        default: return @"";
    }
}

- (BOOL)isDoubleColumnForChannel:(PPLayoutChannel)channel {
    if (channel < PPLayoutChannelRecommend || channel >= PPLayoutChannelCount) return NO;
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    NSString *key = [PPLayoutChannelKeyPrefix stringByAppendingFormat:@"%ld", (long)channel];
    id explicitValue = [d objectForKey:key];
    if (explicitValue != nil) return [d boolForKey:key];
    // Migration: an old install that only had the global switch keeps its choice.
    id legacy = [d objectForKey:PPLegacyLayoutDoubleKey];
    if (legacy != nil) return [d boolForKey:PPLegacyLayoutDoubleKey];
    return NO;
}

- (void)setDoubleColumn:(BOOL)doubleColumn forChannel:(PPLayoutChannel)channel {
    if (channel < PPLayoutChannelRecommend || channel >= PPLayoutChannelCount) return;
    NSString *key = [PPLayoutChannelKeyPrefix stringByAppendingFormat:@"%ld", (long)channel];
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setBool:doubleColumn forKey:key];
    [d synchronize];
}

#pragma mark - CDN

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

#pragma mark - Playback

- (NSInteger)defaultQuality {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPDefaultQualityKey] == nil) return PPDefaultQualityValue;
    NSInteger v = [d integerForKey:PPDefaultQualityKey];
    return (v == 64) ? 64 : PPDefaultQualityValue;
}
- (void)setDefaultQuality:(NSInteger)defaultQuality {
    [[NSUserDefaults standardUserDefaults] setInteger:(defaultQuality == 64 ? 64 : PPDefaultQualityValue) forKey:PPDefaultQualityKey];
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

#pragma mark - Cache limits (v1.2.0 defaults: image 128 MB, video 256 MB)

- (NSInteger)imageCacheLimitMB {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPImageCacheLimitKey] == nil) return PPDefaultImageCacheLimitMB;
    NSInteger v = [d integerForKey:PPImageCacheLimitKey];
    return (v == 32 || v == 64 || v == 128 || v == 256) ? v : PPDefaultImageCacheLimitMB;
}
- (void)setImageCacheLimitMB:(NSInteger)imageCacheLimitMB {
    if (!(imageCacheLimitMB == 32 || imageCacheLimitMB == 64 || imageCacheLimitMB == 128 || imageCacheLimitMB == 256)) imageCacheLimitMB = PPDefaultImageCacheLimitMB;
    [[NSUserDefaults standardUserDefaults] setInteger:imageCacheLimitMB forKey:PPImageCacheLimitKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (NSInteger)videoCacheLimitMB {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPVideoCacheLimitKey] == nil) return PPDefaultVideoCacheLimitMB;
    NSInteger v = [d integerForKey:PPVideoCacheLimitKey];
    return (v == 64 || v == 128 || v == 256 || v == 512) ? v : PPDefaultVideoCacheLimitMB;
}
- (void)setVideoCacheLimitMB:(NSInteger)videoCacheLimitMB {
    if (!(videoCacheLimitMB == 64 || videoCacheLimitMB == 128 || videoCacheLimitMB == 256 || videoCacheLimitMB == 512)) videoCacheLimitMB = PPDefaultVideoCacheLimitMB;
    [[NSUserDefaults standardUserDefaults] setInteger:videoCacheLimitMB forKey:PPVideoCacheLimitKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Live layout (v1.4.0)

- (BOOL)liveDoubleColumn {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPLiveDoubleColumnKey] == nil) return YES;
    return [d boolForKey:PPLiveDoubleColumnKey];
}

- (void)setLiveDoubleColumn:(BOOL)liveDoubleColumn {
    [[NSUserDefaults standardUserDefaults] setBool:liveDoubleColumn forKey:PPLiveDoubleColumnKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

+ (NSArray *)liveQualityOptions {
    return @[@0, @250, @400, @10000];
}

+ (NSString *)displayNameForLiveQuality:(NSInteger)qn {
    switch (qn) {
        case 0: return @"最低画质（推荐）";
        case 250: return @"超清";
        case 400: return @"蓝光";
        case 10000: return @"原画";
        default: return [NSString stringWithFormat:@"qn=%ld", (long)qn];
    }
}

- (NSInteger)liveDefaultQuality {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    // Migration: an install from the v1.4.0 preview (no key yet) starts at the
    // recommended lowest-quality default instead of inheriting 250.
    if ([d objectForKey:PPLiveDefaultQualityKey] == nil) return 0;
    NSInteger value = [d integerForKey:PPLiveDefaultQualityKey];
    if (value == 0 || value == 250 || value == 400 || value == 10000) return value;
    return 0;
}

- (void)setLiveDefaultQuality:(NSInteger)liveDefaultQuality {
    if (!(liveDefaultQuality == 0 || liveDefaultQuality == 250 || liveDefaultQuality == 400 || liveDefaultQuality == 10000)) {
        liveDefaultQuality = 0;
    }
    [[NSUserDefaults standardUserDefaults] setInteger:liveDefaultQuality forKey:PPLiveDefaultQualityKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Lightweight general & privacy preferences

+ (NSString *)displayNameForStartupTab:(NSInteger)tabIndex {
    switch (tabIndex) {
        case 0: return @"首页";
        case 1: return @"搜索";
        case 2: return @"动态";
        case 3: return @"我的";
        default: return @"首页";
    }
}

- (NSInteger)defaultStartupTab {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPDefaultStartupTabKey] == nil) return 0;
    NSInteger v = [d integerForKey:PPDefaultStartupTabKey];
    return (v >= 0 && v <= 3) ? v : 0;
}

- (void)setDefaultStartupTab:(NSInteger)defaultStartupTab {
    if (defaultStartupTab < 0 || defaultStartupTab > 3) defaultStartupTab = 0;
    [[NSUserDefaults standardUserDefaults] setInteger:defaultStartupTab forKey:PPDefaultStartupTabKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)rememberLastHomeChannel {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PPRememberLastHomeChannelKey];
}

- (void)setRememberLastHomeChannel:(BOOL)rememberLastHomeChannel {
    [[NSUserDefaults standardUserDefaults] setBool:rememberLastHomeChannel forKey:PPRememberLastHomeChannelKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (NSInteger)lastHomeChannel {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if ([d objectForKey:PPLastHomeChannelKey] == nil) return 0;
    NSInteger v = [d integerForKey:PPLastHomeChannelKey];
    return (v >= 0 && v <= 4) ? v : 0;
}

- (void)setLastHomeChannel:(NSInteger)lastHomeChannel {
    if (lastHomeChannel < 0 || lastHomeChannel > 4) lastHomeChannel = 0;
    [[NSUserDefaults standardUserDefaults] setInteger:lastHomeChannel forKey:PPLastHomeChannelKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)incognitoMode {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PPIncognitoModeKey];
}

- (void)setIncognitoMode:(BOOL)incognitoMode {
    [[NSUserDefaults standardUserDefaults] setBool:incognitoMode forKey:PPIncognitoModeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (BOOL)backgroundAudioOnEnter {
    return [[NSUserDefaults standardUserDefaults] boolForKey:PPBackgroundAudioOnEnterKey];
}

- (void)setBackgroundAudioOnEnter:(BOOL)backgroundAudioOnEnter {
    [[NSUserDefaults standardUserDefaults] setBool:backgroundAudioOnEnter forKey:PPBackgroundAudioOnEnterKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

@end
