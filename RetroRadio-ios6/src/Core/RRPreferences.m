#import "RRPreferences.h"

NSString *const RRAppSupportDir = @"/var/mobile/Library/Application Support/RetroRadio";
NSString *const RRCachesDir = @"/var/mobile/Library/Caches/RetroRadio";

static NSString *const kRRPrefsFilename = @"preferences.plist";

@implementation RRPreferences

+ (instancetype)sharedPreferences {
    static RRPreferences *sInstance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sInstance = [[RRPreferences alloc] init];
        [sInstance loadFromDisk];
    });
    return sInstance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _verifiedOnly = YES;
        _activeAPINode = @"https://de1.api.radio-browser.info";
        _customM3UURL = @"";
        _chineseCategory = @"全部";
        _autoSelectFastestNode = NO;
        _sleepTimerMinutes = 0;
        _landscapeSkinStyle = 0;
        _lastMapScope = 0;
        _lastMapRegion = @"";
        _lastMapArea = @"";
        _hometownProvince = @"北京";
    }
    return self;
}

- (NSString *)prefsPath {
    return [RRAppSupportDir stringByAppendingPathComponent:kRRPrefsFilename];
}

- (void)loadFromDisk {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:RRAppSupportDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self prefsPath]];
    if (![dict isKindOfClass:[NSDictionary class]]) return;
    if (dict[@"verifiedOnly"] != nil) self.verifiedOnly = [dict[@"verifiedOnly"] boolValue];
    if ([dict[@"activeAPINode"] isKindOfClass:[NSString class]] && [dict[@"activeAPINode"] length] > 0) {
        self.activeAPINode = dict[@"activeAPINode"];
    }
    if ([dict[@"customM3UURL"] isKindOfClass:[NSString class]]) {
        self.customM3UURL = dict[@"customM3UURL"];
    }
    if (dict[@"sleepTimerMinutes"] != nil) self.sleepTimerMinutes = [dict[@"sleepTimerMinutes"] integerValue];
    if ([dict[@"chineseCategory"] isKindOfClass:[NSString class]] && [dict[@"chineseCategory"] length] > 0) {
        self.chineseCategory = dict[@"chineseCategory"];
    }
    if (dict[@"autoSelectFastestNode"] != nil) self.autoSelectFastestNode = [dict[@"autoSelectFastestNode"] boolValue];
    if (dict[@"landscapeSkinStyle"] != nil) {
        NSInteger st = [dict[@"landscapeSkinStyle"] integerValue];
        self.landscapeSkinStyle = MAX(0, MIN(3, st));
    }
    if (dict[@"lastMapScope"] != nil) {
        NSInteger sc = [dict[@"lastMapScope"] integerValue];
        self.lastMapScope = (sc == 1) ? 1 : 0;
    }
    if ([dict[@"lastMapRegion"] isKindOfClass:[NSString class]]) {
        self.lastMapRegion = dict[@"lastMapRegion"];
    }
    if ([dict[@"lastMapArea"] isKindOfClass:[NSString class]]) {
        self.lastMapArea = dict[@"lastMapArea"];
    }
    if ([dict[@"hometownProvince"] isKindOfClass:[NSString class]] && [dict[@"hometownProvince"] length] > 0) {
        self.hometownProvince = dict[@"hometownProvince"];
    }
}

- (void)saveToDisk {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:RRAppSupportDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *dict = @{
        @"verifiedOnly": @(self.verifiedOnly),
        @"activeAPINode": self.activeAPINode ?: @"https://de1.api.radio-browser.info",
        @"customM3UURL": self.customM3UURL ?: @"",
        @"sleepTimerMinutes": @(self.sleepTimerMinutes),
        @"chineseCategory": self.chineseCategory ?: @"全部",
        @"autoSelectFastestNode": @(self.autoSelectFastestNode),
        @"landscapeSkinStyle": @(self.landscapeSkinStyle),
        @"lastMapScope": @(self.lastMapScope),
        @"lastMapRegion": self.lastMapRegion ?: @"",
        @"lastMapArea": self.lastMapArea ?: @"",
        @"hometownProvince": self.hometownProvince ?: @"北京"
    };
    [dict writeToFile:[self prefsPath] atomically:YES];
}

@end
