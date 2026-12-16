#import "PPCookieStore.h"

NSString * const PPCookieKeyBuvid3 = @"buvid3";
NSString * const PPCookieKeyBuvid4 = @"buvid4";
NSString * const PPCookieKeyBNut = @"b_nut";
NSString * const PPCookieKeySESSDATA = @"SESSDATA";
NSString * const PPCookieKeyBiliJct = @"bili_jct";
NSString * const PPCookieKeyAccessKey = @"access_key";
NSString * const PPCookieKeyRefreshToken = @"refresh_token";

static NSString * const PPPoCAuthPath = @"/var/mobile/piliplus_poc_auth.plist";

static BOOL PPHostHasSuffix(NSString *host, NSString *suffix) {
    return [host isEqualToString:suffix] || [host hasSuffix:[@"." stringByAppendingString:suffix]];
}

@interface PPCookieStore () {
    NSMutableDictionary *_values;
    BOOL _pocAuthLoaded;
}
@end

@implementation PPCookieStore

+ (instancetype)sharedStore {
    static PPCookieStore *sharedStore = nil;
    if (sharedStore == nil) {
        sharedStore = [[PPCookieStore alloc] init];
    }
    return sharedStore;
}

- (id)init {
    self = [super init];
    if (self) {
        _pocAuthLoaded = NO;
        [self reload];
        [self loadPocAuthIfAvailable];
    }
    return self;
}

- (NSString *)plistPath {
    NSArray *directories = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    if ([directories count] == 0) {
        return nil;
    }
    NSString *directory = [[directories objectAtIndex:0] stringByAppendingPathComponent:@"PiliPlusIOS6"];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    return [directory stringByAppendingPathComponent:@"PPCookieStore.plist"];
}

- (NSString *)pocAuthPath {
    return PPPoCAuthPath;
}

- (NSString *)accessKey {
    return [_values objectForKey:PPCookieKeyAccessKey];
}

- (NSString *)refreshToken {
    return [_values objectForKey:PPCookieKeyRefreshToken];
}

- (void)reload {
    NSMutableDictionary *loaded = [[NSMutableDictionary alloc] init];
    NSString *path = [self plistPath];
    if ([path length] > 0) {
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:path];
        if ([disk isKindOfClass:[NSDictionary class]]) {
            [loaded addEntriesFromDictionary:disk];
        }
    }
    _values = loaded;
}

- (void)save {
    NSString *path = [self plistPath];
    if ([path length] == 0) {
        return;
    }
    [[_values copy] writeToFile:path atomically:YES];
}

- (NSString *)valueForKey:(NSString *)key {
    if ([key length] == 0) {
        return nil;
    }
    id value = [_values objectForKey:key];
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

- (void)setValue:(NSString *)value forKey:(NSString *)key {
    if ([key length] == 0) {
        return;
    }
    if (value == nil) {
        [_values removeObjectForKey:key];
    } else {
        [_values setObject:value forKey:key];
    }
    [self save];
}

- (void)removeValueForKey:(NSString *)key {
    if ([key length] > 0) {
        [_values removeObjectForKey:key];
        [self save];
    }
}

- (NSDictionary *)snapshot {
    return [_values copy];
}

- (void)removeAllValues {
    [_values removeAllObjects];
    [self save];
}

- (void)parseCookieHeaderString:(NSString *)cookieHeader {
    if ([cookieHeader length] == 0) {
        return;
    }
    NSArray *parts = [cookieHeader componentsSeparatedByString:@";"];
    for (NSString *part in parts) {
        NSString *trimmed = [part stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSRange equals = [trimmed rangeOfString:@"="];
        if (equals.location == NSNotFound || equals.location == 0) {
            continue;
        }
        NSString *name = [trimmed substringToIndex:equals.location];
        NSString *value = [trimmed substringFromIndex:equals.location + 1];
        if ([name length] > 0 && [value length] > 0) {
            [_values setObject:value forKey:name];
        }
    }
}

- (BOOL)loadPocAuthIfAvailable {
    if (_pocAuthLoaded) {
        return NO;
    }
    _pocAuthLoaded = YES;
    NSString *path = [self pocAuthPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        return NO;
    }
    NSDictionary *injected = [NSDictionary dictionaryWithContentsOfFile:path];
    if (![injected isKindOfClass:[NSDictionary class]]) {
        return NO;
    }
    BOOL loaded = NO;
    id cookieHeader = [injected objectForKey:@"cookie"];
    if ([cookieHeader isKindOfClass:[NSString class]]) {
        [self parseCookieHeaderString:cookieHeader];
        loaded = YES;
    }
    id accessKey = [injected objectForKey:PPCookieKeyAccessKey];
    if ([accessKey isKindOfClass:[NSString class]] && [accessKey length] > 0) {
        [_values setObject:accessKey forKey:PPCookieKeyAccessKey];
        loaded = YES;
    }
    id refreshToken = [injected objectForKey:PPCookieKeyRefreshToken];
    if ([refreshToken isKindOfClass:[NSString class]] && [refreshToken length] > 0) {
        [_values setObject:refreshToken forKey:PPCookieKeyRefreshToken];
        loaded = YES;
    }
    if (loaded) {
        [self save];
    }
    return loaded;
}

- (BOOL)reloadPocAuthInjection {
    _pocAuthLoaded = NO;
    return [self loadPocAuthIfAvailable];
}

- (NSString *)cookieHeaderForURL:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    NSString *host = [[url host] lowercaseString];
    if ([host length] == 0) {
        return nil;
    }
    if (PPHostHasSuffix(host, @"hdslb.com") || PPHostHasSuffix(host, @"biliimg.com")) {
        return nil;
    }
    BOOL bilibiliHost = PPHostHasSuffix(host, @"bilibili.com") ||
                        PPHostHasSuffix(host, @"biliapi.com") ||
                        PPHostHasSuffix(host, @"biliapi.net") ||
                        PPHostHasSuffix(host, @"bilibili.tv");
    if (!bilibiliHost || [_values count] == 0) {
        return nil;
    }
    NSArray *keys = [[_values allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *key in keys) {
        if ([key isEqualToString:PPCookieKeyAccessKey] ||
            [key isEqualToString:PPCookieKeyRefreshToken]) {
            continue;
        }
        NSString *value = [_values objectForKey:key];
        if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
            [pairs addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
        }
    }
    return [pairs count] > 0 ? [pairs componentsJoinedByString:@"; "] : nil;
}

- (void)applySetCookieHeaders:(NSArray *)setCookieHeaders forURL:(NSString *)urlString {
    (void)urlString;
    if (![setCookieHeaders isKindOfClass:[NSArray class]] || [setCookieHeaders count] == 0) {
        return;
    }
    BOOL changed = NO;
    for (id header in setCookieHeaders) {
        if (![header isKindOfClass:[NSString class]]) {
            continue;
        }
        NSString *firstPart = [[header componentsSeparatedByString:@";"] objectAtIndex:0];
        NSRange equals = [firstPart rangeOfString:@"="];
        if (equals.location == NSNotFound || equals.location == 0) {
            continue;
        }
        NSString *name = [firstPart substringToIndex:equals.location];
        NSString *value = [firstPart substringFromIndex:equals.location + 1];
        if ([name length] > 0 && [value length] > 0) {
            [_values setObject:value forKey:name];
            changed = YES;
        }
    }
    if (changed) {
        [self save];
    }
}

@end
