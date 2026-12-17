#import "PPCookieStore.h"

NSString * const PPCookieKeyBuvid3 = @"buvid3";
NSString * const PPCookieKeyBuvid4 = @"buvid4";
NSString * const PPCookieKeyBNut = @"b_nut";
NSString * const PPCookieKeySESSDATA = @"SESSDATA";
NSString * const PPCookieKeyBiliJct = @"bili_jct";
NSString * const PPCookieKeyAccessKey = @"access_key";
NSString * const PPCookieKeyRefreshToken = @"refresh_token";
NSString * const PPAccountChangedNotification = @"PPAccountChangedNotification";

static NSString * const PPPoCAuthPath = @"/var/mobile/piliplus_poc_auth.plist";
static NSString * const PPDirectoryName = @"PiliPlusIOS6";
static NSString * const PPAccountsFileName = @"PPAccounts.plist";
static NSString * const PPLegacyCookieFileName = @"PPCookieStore.plist";

static BOOL PPHostHasSuffix(NSString *host, NSString *suffix) {
    return [host isEqualToString:suffix] || [host hasSuffix:[@"." stringByAppendingString:suffix]];
}

static NSString *PPTrim(NSString *value) {
    return [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

@interface PPCookieStore () {
    NSMutableDictionary *_anonymousValues;
    NSMutableArray *_accounts;
    NSString *_activeUID;
    NSString *_plistPath;
    BOOL _pocAuthLoaded;
}
- (void)loadFromDiskLocked;
- (BOOL)saveLocked;
- (void)migrateLegacyIfNeededLocked;
- (NSMutableDictionary *)findAccountLocked:(NSString *)uid;
- (NSMutableDictionary *)activeAccountLocked;
- (NSMutableDictionary *)activeValuesLocked;
- (BOOL)storeAccountLocked:(NSDictionary *)account active:(BOOL)makeActive;
- (void)pp_postAccountChanged;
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
    return [self initWithStorePath:nil];
}

- (instancetype)initWithStorePath:(NSString *)path {
    self = [super init];
    if (self) {
        _anonymousValues = [[NSMutableDictionary alloc] init];
        _accounts = [[NSMutableArray alloc] init];
        _activeUID = nil;
        _pocAuthLoaded = NO;
        if ([path length] > 0) {
            _plistPath = [path copy];
            [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                                      withIntermediateDirectories:YES attributes:nil error:NULL];
            @synchronized (self) { [self loadFromDiskLocked]; }
        } else {
            NSString *directory = nil;
            NSArray *directories = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
            if ([directories count] > 0) {
                directory = [[directories objectAtIndex:0] stringByAppendingPathComponent:PPDirectoryName];
                [[NSFileManager defaultManager] createDirectoryAtPath:directory
                                          withIntermediateDirectories:YES
                                                           attributes:nil error:NULL];
            }
            _plistPath = [[directory stringByAppendingPathComponent:PPAccountsFileName] copy];
            @synchronized (self) {
                [self migrateLegacyIfNeededLocked];
                [self loadFromDiskLocked];
            }
            [self loadPocAuthIfAvailable];
        }
    }
    return self;
}

- (NSString *)plistPath { return _plistPath; }
- (NSString *)pocAuthPath { return PPPoCAuthPath; }

- (void)loadFromDiskLocked {
    [_anonymousValues removeAllObjects];
    [_accounts removeAllObjects];
    _activeUID = nil;
    NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:_plistPath];
    if (![disk isKindOfClass:[NSDictionary class]]) return;
    id anonymous = [disk objectForKey:@"anonymous"];
    if ([anonymous isKindOfClass:[NSDictionary class]]) {
        for (id key in anonymous) {
            id value = [anonymous objectForKey:key];
            if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) {
                [_anonymousValues setObject:value forKey:key];
            }
        }
    }
    id accounts = [disk objectForKey:@"accounts"];
    if ([accounts isKindOfClass:[NSArray class]]) {
        for (id raw in accounts) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *rawAccount = raw;
            NSString *uid = [rawAccount objectForKey:@"uid"];
            if (![uid isKindOfClass:[NSString class]] || [uid length] == 0) continue;
            NSMutableDictionary *values = [NSMutableDictionary dictionary];
            id rawValues = [rawAccount objectForKey:@"values"];
            if ([rawValues isKindOfClass:[NSDictionary class]]) {
                for (id key in rawValues) {
                    id value = [rawValues objectForKey:key];
                    if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]]) {
                        [values setObject:value forKey:key];
                    }
                }
            }
            // Accept independent token fields from older/injected formats.
            for (NSString *tokenKey in @[PPCookieKeyAccessKey, PPCookieKeyRefreshToken]) {
                id token = [rawAccount objectForKey:tokenKey];
                if ([token isKindOfClass:[NSString class]] && [token length] > 0) [values setObject:token forKey:tokenKey];
            }
            if ([values count] == 0) continue;
            NSMutableDictionary *account = [NSMutableDictionary dictionary];
            [account setObject:uid forKey:@"uid"];
            id name = [rawAccount objectForKey:@"name"];
            id face = [rawAccount objectForKey:@"face"];
            [account setObject:([name isKindOfClass:[NSString class]] ? name : @"") forKey:@"name"];
            [account setObject:([face isKindOfClass:[NSString class]] ? face : @"") forKey:@"face"];
            [account setObject:values forKey:@"values"];
            [_accounts addObject:account];
        }
    }
    id activeUID = [disk objectForKey:@"activeUID"];
    if ([activeUID isKindOfClass:[NSString class]] && [self findAccountLocked:activeUID] != nil) {
        _activeUID = [activeUID copy];
    }
}

- (BOOL)saveLocked {
    NSString *path = _plistPath;
    if ([path length] == 0) return NO;
    NSMutableArray *safeAccounts = [NSMutableArray array];
    for (NSDictionary *account in _accounts) {
        NSMutableDictionary *copy = [NSMutableDictionary dictionary];
        [copy setObject:[account objectForKey:@"uid"] ?: @"" forKey:@"uid"];
        [copy setObject:[account objectForKey:@"name"] ?: @"" forKey:@"name"];
        [copy setObject:[account objectForKey:@"face"] ?: @"" forKey:@"face"];
        [copy setObject:[[account objectForKey:@"values"] copy] ?: @{} forKey:@"values"];
        [safeAccounts addObject:copy];
    }
    NSMutableDictionary *root = [NSMutableDictionary dictionary];
    [root setObject:[_anonymousValues copy] forKey:@"anonymous"];
    [root setObject:[safeAccounts copy] forKey:@"accounts"];
    if ([_activeUID length] > 0) [root setObject:_activeUID forKey:@"activeUID"];
    [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    return [[root copy] writeToFile:path atomically:YES];
}

- (void)migrateLegacyIfNeededLocked {
    NSFileManager *fm = [NSFileManager defaultManager];
    if ([fm fileExistsAtPath:_plistPath]) return;
    NSString *legacyPath = [[_plistPath stringByDeletingLastPathComponent] stringByAppendingPathComponent:PPLegacyCookieFileName];
    NSDictionary *legacy = [NSDictionary dictionaryWithContentsOfFile:legacyPath];
    if (![legacy isKindOfClass:[NSDictionary class]] || [legacy count] == 0) return;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (id key in legacy) {
        id value = [legacy objectForKey:key];
        if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]] && [value length] > 0) {
            [values setObject:value forKey:key];
        }
    }
    if ([values count] == 0) return;
    BOOL hasAccount = ([values objectForKey:PPCookieKeySESSDATA] != nil ||
                       [values objectForKey:PPCookieKeyBiliJct] != nil ||
                       [values objectForKey:PPCookieKeyAccessKey] != nil);
    if (hasAccount) {
        NSMutableDictionary *anonymous = [NSMutableDictionary dictionary];
        for (NSString *guestKey in @[PPCookieKeyBuvid3, PPCookieKeyBuvid4, PPCookieKeyBNut]) {
            id value = [values objectForKey:guestKey];
            if (value != nil) [anonymous setObject:value forKey:guestKey];
        }
        [_anonymousValues addEntriesFromDictionary:anonymous];
        NSMutableDictionary *account = [NSMutableDictionary dictionary];
        [account setObject:@"legacy" forKey:@"uid"];
        [account setObject:@"已迁移账号" forKey:@"name"];
        [account setObject:@"" forKey:@"face"];
        [account setObject:values forKey:@"values"];
        [_accounts addObject:account];
        _activeUID = [@"legacy" copy];
    } else {
        [_anonymousValues addEntriesFromDictionary:values];
    }
    if ([self saveLocked]) (void)[fm removeItemAtPath:legacyPath error:NULL];
}

- (NSMutableDictionary *)findAccountLocked:(NSString *)uid {
    if ([uid length] == 0) return nil;
    for (NSMutableDictionary *account in _accounts) {
        if ([[account objectForKey:@"uid"] isEqualToString:uid]) return account;
    }
    return nil;
}

- (NSMutableDictionary *)activeAccountLocked {
    return [self findAccountLocked:_activeUID];
}

- (NSMutableDictionary *)activeValuesLocked {
    NSMutableDictionary *account = [self activeAccountLocked];
    if (account != nil) {
        NSMutableDictionary *values = [account objectForKey:@"values"];
        if ([values isKindOfClass:[NSMutableDictionary class]]) return values;
    }
    return _anonymousValues;
}

- (BOOL)storeAccountLocked:(NSDictionary *)account active:(BOOL)makeActive {
    NSString *uid = [account objectForKey:@"uid"];
    if ([uid length] == 0) return NO;
    NSMutableDictionary *existing = [self findAccountLocked:uid];
    if (existing != nil) {
        [existing setObject:[account objectForKey:@"name"] ?: @"" forKey:@"name"];
        [existing setObject:[account objectForKey:@"face"] ?: @"" forKey:@"face"];
        [existing setObject:[NSMutableDictionary dictionaryWithDictionary:([account objectForKey:@"values"] ?: @{})] forKey:@"values"];
    } else {
        NSMutableDictionary *copy = [NSMutableDictionary dictionary];
        [copy setObject:uid forKey:@"uid"];
        [copy setObject:[account objectForKey:@"name"] ?: @"" forKey:@"name"];
        [copy setObject:[account objectForKey:@"face"] ?: @"" forKey:@"face"];
        [copy setObject:[NSMutableDictionary dictionaryWithDictionary:([account objectForKey:@"values"] ?: @{})] forKey:@"values"];
        [_accounts addObject:copy];
    }
    if (makeActive || [_activeUID length] == 0) _activeUID = [uid copy];
    return [self saveLocked];
}

- (void)reload {
    @synchronized (self) { [self loadFromDiskLocked]; }
}

- (NSString *)accessKey {
    NSString *value = nil;
    @synchronized (self) { value = [[self activeValuesLocked] objectForKey:PPCookieKeyAccessKey]; }
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

- (NSString *)refreshToken {
    NSString *value = nil;
    @synchronized (self) { value = [[self activeValuesLocked] objectForKey:PPCookieKeyRefreshToken]; }
    return [value isKindOfClass:[NSString class]] ? value : nil;
}

- (NSString *)activeUID {
    @synchronized (self) { return [_activeUID copy]; }
}

- (NSString *)activeAccountKey {
    @synchronized (self) {
        NSString *uid = _activeUID;
        return (uid != nil && [uid length] > 0) ? [uid copy] : @"@anonymous";
    }
}

- (void)pp_postAccountChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:PPAccountChangedNotification object:nil];
    });
}

- (NSString *)activeName {
    NSString *name = nil;
    @synchronized (self) {
        NSMutableDictionary *account = [self activeAccountLocked];
        name = [account objectForKey:@"name"];
    }
    return [name isKindOfClass:[NSString class]] ? name : @"";
}

- (NSString *)activeFace {
    NSString *face = nil;
    @synchronized (self) {
        NSMutableDictionary *account = [self activeAccountLocked];
        face = [account objectForKey:@"face"];
    }
    return [face isKindOfClass:[NSString class]] ? face : @"";
}

- (BOOL)isLoggedIn {
    @synchronized (self) { return ([self activeAccountLocked] != nil); }
}

- (NSUInteger)accountCount {
    @synchronized (self) { return [_accounts count]; }
}

- (NSString *)valueForKey:(NSString *)key {
    if ([key length] == 0) return nil;
    NSString *result = nil;
    @synchronized (self) {
        id value = [[self activeValuesLocked] objectForKey:key];
        if (value == nil) value = [_anonymousValues objectForKey:key];
        if ([value isKindOfClass:[NSString class]]) result = value;
    }
    return result;
}

- (void)setValue:(NSString *)value forKey:(NSString *)key {
    if ([key length] == 0) return;
    @synchronized (self) {
        NSMutableDictionary *values = [self activeValuesLocked];
        if (value == nil) [values removeObjectForKey:key];
        else [values setObject:value forKey:key];
        [self saveLocked];
    }
}

- (void)removeValueForKey:(NSString *)key {
    if ([key length] == 0) return;
    @synchronized (self) {
        [[self activeValuesLocked] removeObjectForKey:key];
        [self saveLocked];
    }
}

- (void)save {
    @synchronized (self) { [self saveLocked]; }
}

- (NSDictionary *)snapshot {
    NSDictionary *copy = nil;
    @synchronized (self) { copy = [[self activeValuesLocked] copy]; }
    return copy;
}

- (void)removeAllValues {
    @synchronized (self) {
        [[self activeValuesLocked] removeAllObjects];
        [self saveLocked];
    }
}

+ (NSDictionary *)parseCookieHeaderString:(NSString *)cookieHeader {
    if (![cookieHeader isKindOfClass:[NSString class]] || [cookieHeader length] == 0) return @{};
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *part in [cookieHeader componentsSeparatedByString:@";"]) {
        NSString *trimmed = PPTrim(part);
        NSRange equals = [trimmed rangeOfString:@"="];
        if (equals.location == NSNotFound || equals.location == 0) continue;
        NSString *name = PPTrim([trimmed substringToIndex:equals.location]);
        NSString *value = PPTrim([trimmed substringFromIndex:equals.location + 1]);
        if ([name length] > 0 && [value length] > 0) [values setObject:value forKey:name];
    }
    return [values copy];
}

- (NSString *)cookieHeaderForURL:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    NSString *host = [[url host] lowercaseString];
    if ([host length] == 0) return nil;
    if (PPHostHasSuffix(host, @"hdslb.com") || PPHostHasSuffix(host, @"biliimg.com")) return nil;
    BOOL bilibiliHost = PPHostHasSuffix(host, @"bilibili.com") ||
                        PPHostHasSuffix(host, @"biliapi.com") ||
                        PPHostHasSuffix(host, @"biliapi.net") ||
                        PPHostHasSuffix(host, @"bilibili.tv");
    if (!bilibiliHost) return nil;
    NSMutableDictionary *merged = [NSMutableDictionary dictionary];
    @synchronized (self) {
        NSMutableDictionary *values = [self activeValuesLocked];
        [merged addEntriesFromDictionary:values];
        if ([self activeAccountLocked] != nil) {
            for (NSString *guestKey in @[PPCookieKeyBuvid3, PPCookieKeyBuvid4, PPCookieKeyBNut]) {
                if ([merged objectForKey:guestKey] == nil) {
                    id guestValue = [_anonymousValues objectForKey:guestKey];
                    if ([guestValue isKindOfClass:[NSString class]]) [merged setObject:guestValue forKey:guestKey];
                }
            }
        }
    }
    if ([merged count] == 0) return nil;
    NSArray *keys = [[merged allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *key in keys) {
        if ([key isEqualToString:PPCookieKeyAccessKey] || [key isEqualToString:PPCookieKeyRefreshToken]) continue;
        NSString *value = [merged objectForKey:key];
        if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
            [pairs addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
        }
    }
    return [pairs count] > 0 ? [pairs componentsJoinedByString:@"; "] : nil;
}

- (void)applySetCookieHeaders:(NSArray *)setCookieHeaders forURL:(NSString *)urlString {
    (void)urlString;
    if (![setCookieHeaders isKindOfClass:[NSArray class]] || [setCookieHeaders count] == 0) return;
    @synchronized (self) {
        BOOL changed = NO;
        NSMutableDictionary *values = [self activeValuesLocked];
        for (id header in setCookieHeaders) {
            if (![header isKindOfClass:[NSString class]]) continue;
            NSString *firstPart = [[header componentsSeparatedByString:@";"] objectAtIndex:0];
            NSRange equals = [firstPart rangeOfString:@"="];
            if (equals.location == NSNotFound || equals.location == 0) continue;
            NSString *name = PPTrim([firstPart substringToIndex:equals.location]);
            NSString *value = PPTrim([firstPart substringFromIndex:equals.location + 1]);
            if ([name length] > 0 && [value length] > 0) {
                [values setObject:value forKey:name];
                changed = YES;
            }
        }
        if (changed) [self saveLocked];
    }
}

- (BOOL)loadPocAuthIfAvailable {
    if (_pocAuthLoaded) return NO;
    _pocAuthLoaded = YES;
    if (![[NSFileManager defaultManager] fileExistsAtPath:PPPoCAuthPath]) return NO;
    NSDictionary *injected = [NSDictionary dictionaryWithContentsOfFile:PPPoCAuthPath];
    if (![injected isKindOfClass:[NSDictionary class]]) return NO;
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    id cookieHeader = [injected objectForKey:@"cookie"];
    if ([cookieHeader isKindOfClass:[NSString class]]) {
        [values addEntriesFromDictionary:[[self class] parseCookieHeaderString:cookieHeader]];
    }
    for (NSString *tokenKey in @[PPCookieKeyAccessKey, PPCookieKeyRefreshToken]) {
        id token = [injected objectForKey:tokenKey];
        if ([token isKindOfClass:[NSString class]] && [token length] > 0) [values setObject:token forKey:tokenKey];
    }
    if ([values count] == 0) return NO;
    NSString *uid = [injected objectForKey:@"mid"];
    if (![uid isKindOfClass:[NSString class]] || [uid length] == 0) uid = [injected objectForKey:@"uid"];
    if (![uid isKindOfClass:[NSString class]] || [uid length] == 0) uid = @"poc_injected";
    NSString *name = [injected objectForKey:@"uname"];
    if (![name isKindOfClass:[NSString class]]) name = [injected objectForKey:@"name"];
    if (![name isKindOfClass:[NSString class]]) name = @"PoC 注入账号";
    NSString *face = [injected objectForKey:@"face"];
    if (![face isKindOfClass:[NSString class]]) face = @"";
    NSDictionary *account = @{@"uid": uid, @"name": name, @"face": face, @"values": values};
    @synchronized (self) {
        // Never switch away from an explicitly active account; the injected
        // file is only used for login-state tests when no login exists yet.
        [self storeAccountLocked:account active:NO];
    }
    return YES;
}

- (BOOL)reloadPocAuthInjection {
    _pocAuthLoaded = NO;
    return [self loadPocAuthIfAvailable];
}

- (NSArray *)accountSummaries {
    NSMutableArray *result = [NSMutableArray array];
    @synchronized (self) {
        for (NSDictionary *account in _accounts) {
            [result addObject:@{@"uid": [account objectForKey:@"uid"] ?: @"",
                                @"name": [account objectForKey:@"name"] ?: @"",
                                @"face": [account objectForKey:@"face"] ?: @""}];
        }
    }
    return [result copy];
}

- (BOOL)switchToAccountWithUID:(NSString *)uid {
    BOOL ok = NO;
    BOOL changed = NO;
    @synchronized (self) {
        if ([self findAccountLocked:uid] == nil) return NO;
        changed = ![_activeUID isEqualToString:uid];
        _activeUID = [uid copy];
        ok = [self saveLocked];
    }
    if (changed) [self pp_postAccountChanged];
    return ok;
}

- (void)switchToAnonymous {
    BOOL wasLogged = NO;
    @synchronized (self) {
        wasLogged = (_activeUID != nil);
        _activeUID = nil;
        [self saveLocked];
    }
    if (wasLogged) [self pp_postAccountChanged];
}

- (BOOL)removeAccountWithUID:(NSString *)uid {
    BOOL ok = NO;
    BOOL wasActive = NO;
    @synchronized (self) {
        NSMutableDictionary *account = [self findAccountLocked:uid];
        if (account == nil) return NO;
        wasActive = [_activeUID isEqualToString:uid];
        if (wasActive) _activeUID = nil;
        [_accounts removeObject:account];
        ok = [self saveLocked];
    }
    if (wasActive) [self pp_postAccountChanged];
    return ok;
}

- (BOOL)addAccountWithUID:(NSString *)uid
                     name:(NSString *)name
                     face:(NSString *)face
              cookieHeader:(NSString *)cookieHeader
               accessKey:(NSString *)accessKey
            refreshToken:(NSString *)refreshToken {
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithDictionary:[[self class] parseCookieHeaderString:cookieHeader]];
    return [self addAccountWithUID:uid name:name face:face values:values accessKey:accessKey refreshToken:refreshToken];
}

- (BOOL)addAccountWithUID:(NSString *)uid
                     name:(NSString *)name
                     face:(NSString *)face
                   values:(NSDictionary *)values
                accessKey:(NSString *)accessKey
             refreshToken:(NSString *)refreshToken {
    if ([uid length] == 0) return NO;
    NSMutableDictionary *clean = [NSMutableDictionary dictionary];
    if ([values isKindOfClass:[NSDictionary class]]) {
        for (id key in values) {
            id value = [values objectForKey:key];
            if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]] && [value length] > 0) {
                [clean setObject:value forKey:key];
            }
        }
    }
    if ([clean objectForKey:PPCookieKeyAccessKey] != nil) [clean removeObjectForKey:PPCookieKeyAccessKey];
    if ([clean objectForKey:PPCookieKeyRefreshToken] != nil) [clean removeObjectForKey:PPCookieKeyRefreshToken];
    if ([accessKey length] > 0) [clean setObject:accessKey forKey:PPCookieKeyAccessKey];
    if ([refreshToken length] > 0) [clean setObject:refreshToken forKey:PPCookieKeyRefreshToken];
    if ([clean count] == 0) return NO;
    NSDictionary *account = @{@"uid": uid,
                              @"name": [name length] > 0 ? name : @"",
                              @"face": [face length] > 0 ? face : @"",
                              @"values": clean};
    BOOL ok = NO;
    @synchronized (self) {
        ok = [self storeAccountLocked:account active:YES];
    }
    if (ok) [self pp_postAccountChanged];
    return ok;
}

- (void)updateActiveIdentityName:(NSString *)name face:(NSString *)face {
    @synchronized (self) {
        NSMutableDictionary *account = [self activeAccountLocked];
        if (account == nil) return;
        if ([name length] > 0) [account setObject:name forKey:@"name"];
        if ([face length] > 0) [account setObject:face forKey:@"face"];
        [self saveLocked];
    }
}

@end
