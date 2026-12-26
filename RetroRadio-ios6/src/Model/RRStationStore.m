#import "RRStationStore.h"
#import "RRStation.h"
#import "RRPreferences.h"
#import "RRM3UParser.h"
#import "RRLogger.h"

NSString *const RRStationStoreDidChangeNotification = @"RRStationStoreDidChangeNotification";
static NSString *const kRRStoreFilename = @"store.plist";
static const NSUInteger kRRMaxRecents = 50;

@interface RRStationStore () {
    NSMutableArray *_favorites;
    NSMutableArray *_recents;
    NSMutableArray *_customStations;
    NSArray *_seedStations;
    NSArray *_chineseCatalog;
    NSArray *_chineseCategories;
    NSArray *_nationalStations;
    NSArray *_allProvinces;
    NSArray *_allRegions;
    NSDictionary *_stationsByProvince;
    NSDictionary *_stationsByRegion;
    NSDictionary *_provinceToRegion;
    NSArray *_importedM3UStations;
    BOOL _worldLoaded;
    NSArray *_worldFeatured;
    NSDictionary *_worldByCountry;
}
@end

@implementation RRStationStore

+ (instancetype)sharedStore {
    static RRStationStore *sStore = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sStore = [[RRStationStore alloc] init];
        [sStore loadSeeds];
        [sStore loadChineseCatalog];
        [sStore loadFromDisk];
        [sStore refreshCustomM3UImport];
    });
    return sStore;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _favorites = [NSMutableArray array];
        _recents = [NSMutableArray array];
        _customStations = [NSMutableArray array];
        _seedStations = @[];
    }
    return self;
}

- (NSArray *)seedStations { return _seedStations; }
- (NSArray *)chineseCatalog { return _chineseCatalog; }
- (NSArray *)chineseCategories { return _chineseCategories; }
- (NSArray *)nationalStations { return _nationalStations; }
- (NSArray *)allProvinces { return _allProvinces; }
- (NSArray *)allRegions { return _allRegions; }
- (NSArray *)importedM3UStations { return _importedM3UStations; }
- (BOOL)worldStationsLoaded { return _worldLoaded; }

+ (BOOL)isMainlandPinyinName:(NSString *)name province:(NSString *)province {
    if ([province length] == 0) return NO;
    if ([province isEqualToString:@"全国"] || [province isEqualToString:@"香港"] ||
        [province isEqualToString:@"台湾"] || [province isEqualToString:@"澳门"]) {
        return NO;
    }
    NSString *n = [name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([n length] == 0) return NO;
    for (NSUInteger i = 0; i < [n length]; i++) {
        unichar ch = [n characterAtIndex:i];
        if (ch >= 0x4E00 && ch <= 0x9FFF) return NO;
    }
    return YES;
}

static RRStation *RRStationFromCompactCNDict(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *url = [dict[@"u"] isKindOfClass:[NSString class]] ? dict[@"u"] : @"";
    if ([url length] == 0) return nil;
    RRStation *s = [[RRStation alloc] init];
    s.stationUUID = [dict[@"id"] isKindOfClass:[NSString class]] ? dict[@"id"] : @"";
    s.name = [dict[@"n"] isKindOfClass:[NSString class]] ? dict[@"n"] : @"未命名电台";
    s.streamURL = url;
    s.faviconURL = [dict[@"f"] isKindOfClass:[NSString class]] ? dict[@"f"] : @"";
    s.province = [dict[@"p"] isKindOfClass:[NSString class]] ? dict[@"p"] : @"全国";
    if ([s.province isEqualToString:@"香港"]) {
        s.country = @"中国香港";
        s.countryCode = @"HK";
    } else if ([s.province isEqualToString:@"台湾"]) {
        s.country = @"中国台湾";
        s.countryCode = @"TW";
    } else if ([s.province isEqualToString:@"澳门"]) {
        s.country = @"中国澳门";
        s.countryCode = @"MO";
    } else {
        s.country = @"中国";
        s.countryCode = @"CN";
    }
    s.language = @"chinese";
    s.hls = (dict[@"h"] && [dict[@"h"] respondsToSelector:@selector(boolValue)]) ? [dict[@"h"] boolValue] : NO;
    NSString *codec = [dict[@"k"] isKindOfClass:[NSString class]] ? dict[@"k"] : @"";
    if ([codec length] == 0) codec = s.hls ? @"HLS" : @"MP3";
    s.codec = [codec uppercaseString];
    s.bitrate = [dict[@"b"] respondsToSelector:@selector(integerValue)] ? [dict[@"b"] integerValue] : 0;
    s.tags = [dict[@"t"] isKindOfClass:[NSString class]] ? dict[@"t"] : @"";
    s.category = [dict[@"c"] isKindOfClass:[NSString class]] ? dict[@"c"] : @"综合";
    s.isSeed = (dict[@"s"] && [dict[@"s"] respondsToSelector:@selector(boolValue)]) ? [dict[@"s"] boolValue] : NO;
    s.lastCheckOK = YES;
    id alts = dict[@"a"];
    if ([alts isKindOfClass:[NSArray class]]) s.altURLs = [alts copy];
    if ([s.stationUUID length] == 0) s.stationUUID = [s normalizedURLKey];
    return s;
}

static RRStation *RRStationFromWorldDict(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSString *url = [dict[@"url"] isKindOfClass:[NSString class]] ? dict[@"url"] : @"";
    if ([url length] == 0) return nil;
    RRStation *s = [[RRStation alloc] init];
    s.stationUUID = [dict[@"id"] isKindOfClass:[NSString class]] ? dict[@"id"] : @"";
    s.name = [dict[@"name"] isKindOfClass:[NSString class]] ? dict[@"name"] : @"Unnamed";
    s.streamURL = url;
    s.faviconURL = [dict[@"favicon"] isKindOfClass:[NSString class]] ? dict[@"favicon"] : @"";
    s.country = [dict[@"country"] isKindOfClass:[NSString class]] ? dict[@"country"] : @"";
    s.countryCode = [dict[@"countryCode"] isKindOfClass:[NSString class]] ? [dict[@"countryCode"] uppercaseString] : @"";
    s.language = [dict[@"language"] isKindOfClass:[NSString class]] ? dict[@"language"] : @"";
    s.hls = [dict[@"hls"] respondsToSelector:@selector(boolValue)] ? [dict[@"hls"] boolValue] : NO;
    NSString *codec = [dict[@"codec"] isKindOfClass:[NSString class]] ? dict[@"codec"] : @"";
    if ([codec length] == 0) codec = s.hls ? @"HLS" : @"MP3";
    s.codec = [codec uppercaseString];
    s.bitrate = [dict[@"bitrate"] respondsToSelector:@selector(integerValue)] ? [dict[@"bitrate"] integerValue] : 0;
    s.tags = [dict[@"tags"] isKindOfClass:[NSString class]] ? dict[@"tags"] : @"";
    s.category = [dict[@"category"] isKindOfClass:[NSString class]] ? dict[@"category"] : @"";
    s.lastCheckOK = YES;
    if ([s.stationUUID length] == 0) s.stationUUID = [s normalizedURLKey];
    return s;
}

- (void)loadChineseCatalog {
    _allRegions = @[@"华北", @"东北", @"华东", @"华中", @"华南", @"西南", @"西北"];
    NSMutableArray *allList = [NSMutableArray array];
    NSMutableArray *natList = [NSMutableArray array];
    NSMutableDictionary *byProv = [NSMutableDictionary dictionary];
    NSMutableDictionary *byReg = [NSMutableDictionary dictionary];
    NSMutableDictionary *p2r = [NSMutableDictionary dictionary];
    NSMutableSet *cats = [NSMutableSet set];

    NSString *unifiedPath = [[NSBundle mainBundle] pathForResource:@"catalog_cn" ofType:@"json"];
    NSData *ud = unifiedPath ? [NSData dataWithContentsOfFile:unifiedPath] : nil;
    id uobj = ud ? [NSJSONSerialization JSONObjectWithData:ud options:0 error:NULL] : nil;

    if ([uobj isKindOfClass:[NSDictionary class]]) {
        NSDictionary *root = (NSDictionary *)uobj;
        NSArray *rawNat = [root[@"national"] isKindOfClass:[NSArray class]] ? root[@"national"] : @[];
        NSArray *rawProv = [root[@"provinces"] isKindOfClass:[NSArray class]] ? root[@"provinces"] : @[];
        for (id item in rawNat) {
            RRStation *s = RRStationFromCompactCNDict(item);
            if (!s) continue;
            [natList addObject:s];
            [allList addObject:s];
            if ([s.category length] > 0 && ![s.category isEqualToString:@"国家台"]) [cats addObject:s.category];
        }
        for (id item in rawProv) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            RRStation *s = RRStationFromCompactCNDict(item);
            if (!s) continue;
            NSString *prov = s.province ?: @"";
            NSString *reg = [item[@"r"] isKindOfClass:[NSString class]] ? item[@"r"] : @"";
            [allList addObject:s];
            if ([prov length] > 0) {
                NSMutableArray *pa = byProv[prov];
                if (!pa) { pa = [NSMutableArray array]; byProv[prov] = pa; }
                [pa addObject:s];
                if ([reg length] > 0) p2r[prov] = reg;
            }
            if ([reg length] > 0) {
                NSMutableArray *ra = byReg[reg];
                if (!ra) { ra = [NSMutableArray array]; byReg[reg] = ra; }
                [ra addObject:s];
            }
            if ([s.category length] > 0) [cats addObject:s.category];
        }
    }

    _nationalStations = [natList copy];
    _chineseCatalog = [RRStationStore deduplicateStations:allList];
    NSMutableDictionary *frozenProv = [NSMutableDictionary dictionaryWithCapacity:[byProv count]];
    for (NSString *k in byProv) frozenProv[k] = [byProv[k] copy];
    _stationsByProvince = [frozenProv copy];
    NSMutableDictionary *frozenReg = [NSMutableDictionary dictionaryWithCapacity:[byReg count]];
    for (NSString *k in byReg) frozenReg[k] = [byReg[k] copy];
    _stationsByRegion = [frozenReg copy];
    _provinceToRegion = [p2r copy];
    _allProvinces = [[byProv allKeys] sortedArrayUsingSelector:@selector(compare:)];

    NSArray *order = @[@"音乐", @"新闻", @"交通", @"经济", @"文艺", @"生活", @"外语", @"民族", @"农村", @"体育", @"综合"];
    NSMutableArray *ordered = [NSMutableArray array];
    for (NSString *c in order) {
        if ([cats containsObject:c]) [ordered addObject:c];
    }
    for (NSString *c in [[cats allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![ordered containsObject:c]) [ordered addObject:c];
    }
    _chineseCategories = [ordered copy];
    [[RRLogger sharedLogger] logFormat:@"catalog_cn loaded total=%lu nat=%lu provs=%lu",
        (unsigned long)[_chineseCatalog count], (unsigned long)[_nationalStations count], (unsigned long)[_allProvinces count]];
}

- (NSArray *)stationsForProvince:(NSString *)province {
    if ([province length] == 0) return @[];
    if ([province isEqualToString:@"全国"]) return _nationalStations ?: @[];
    return _stationsByProvince[province] ?: @[];
}

- (NSArray *)stationsForRegion:(NSString *)region {
    if ([region length] == 0) return @[];
    if ([region isEqualToString:@"全国"]) return _nationalStations ?: @[];
    return _stationsByRegion[region] ?: @[];
}

- (NSString *)regionForProvince:(NSString *)province {
    if ([province length] == 0) return @"";
    if ([province isEqualToString:@"全国"]) return @"全国";
    return _provinceToRegion[province] ?: @"";
}

- (void)ensureWorldStationsLoaded {
    if (_worldLoaded) return;
    @autoreleasepool {
        NSString *path = [[NSBundle mainBundle] pathForResource:@"world_stations" ofType:@"json"];
        NSData *d = path ? [NSData dataWithContentsOfFile:path] : nil;
        id obj = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
        if (![obj isKindOfClass:[NSDictionary class]]) {
            _worldFeatured = @[];
            _worldByCountry = @{};
            _worldLoaded = YES;
            return;
        }
        NSDictionary *root = (NSDictionary *)obj;
        NSMutableArray *feat = [NSMutableArray array];
        NSArray *rawFeat = [root[@"featured"] isKindOfClass:[NSArray class]] ? root[@"featured"] : @[];
        for (id item in rawFeat) {
            RRStation *s = RRStationFromWorldDict(item);
            if (s) [feat addObject:s];
        }
        NSMutableDictionary *byC = [NSMutableDictionary dictionary];
        NSDictionary *rawCountries = [root[@"countries"] isKindOfClass:[NSDictionary class]] ? root[@"countries"] : @{};
        for (NSString *cc in rawCountries) {
            NSArray *arr = [rawCountries[cc] isKindOfClass:[NSArray class]] ? rawCountries[cc] : @[];
            NSMutableArray *list = [NSMutableArray arrayWithCapacity:[arr count]];
            for (id item in arr) {
                RRStation *s = RRStationFromWorldDict(item);
                if (s) [list addObject:s];
            }
            byC[[cc uppercaseString]] = [list copy];
        }
        _worldFeatured = [feat copy];
        _worldByCountry = [byC copy];
        _worldLoaded = YES;
        [[RRLogger sharedLogger] logFormat:@"world_stations lazy-loaded featured=%lu countries=%lu",
            (unsigned long)[_worldFeatured count], (unsigned long)[_worldByCountry count]];
    }
}

- (NSArray *)worldFeaturedStations {
    [self ensureWorldStationsLoaded];
    return _worldFeatured ?: @[];
}

- (NSDictionary *)worldCountries {
    [self ensureWorldStationsLoaded];
    return _worldByCountry ?: @{};
}

- (NSArray *)worldStationsForCountryCode:(NSString *)countryCode {
    if ([countryCode length] == 0) return @[];
    [self ensureWorldStationsLoaded];
    return _worldByCountry[[countryCode uppercaseString]] ?: @[];
}

- (void)unloadWorldStations {
    _worldFeatured = nil;
    _worldByCountry = nil;
    _worldLoaded = NO;
}

- (NSArray *)chineseStationsForCategory:(NSString *)category {
    if ([category length] == 0 || [category isEqualToString:@"全部"]) return _chineseCatalog;
    NSMutableArray *out = [NSMutableArray array];
    for (RRStation *s in _chineseCatalog) {
        if ([s.category isEqualToString:category]) [out addObject:s];
    }
    return out;
}

- (NSInteger)refreshCustomM3UImport {
    NSString *urlStr = [RRPreferences sharedPreferences].customM3UURL;
    _importedM3UStations = @[];
    if ([urlStr length] == 0) return 0;
    NSURL *u = [NSURL URLWithString:urlStr];
    if (!u) return 0;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8.0];
    NSURLResponse *resp = nil;
    NSError *err = nil;
    NSData *data = [NSURLConnection sendSynchronousRequest:req returningResponse:&resp error:&err];
    if (!data || err) {
        [[RRLogger sharedLogger] logFormat:@"custom M3U import failed: %@", err.localizedDescription ?: @"no data"];
        return 0;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
    NSArray *list = [RRM3UParser parseStationsFromPlaylist:text baseURL:urlStr];
    _importedM3UStations = [RRStationStore deduplicateStations:list];
    return (NSInteger)[_importedM3UStations count];
}
- (NSArray *)favorites { return [_favorites copy]; }
- (NSArray *)recents { return [_recents copy]; }
- (NSArray *)customStations { return [_customStations copy]; }

- (NSString *)storePath {
    return [RRAppSupportDir stringByAppendingPathComponent:kRRStoreFilename];
}

- (void)loadSeeds {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"seed_stations" ofType:@"json"];
    if (!path) return;
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return;
    id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
    if (![obj isKindOfClass:[NSArray class]]) return;
    NSMutableArray *list = [NSMutableArray array];
    for (id item in (NSArray *)obj) {
        if ([item isKindOfClass:[NSDictionary class]]) {
            RRStation *s = [RRStation stationWithDictionary:item];
            if (s) [list addObject:s];
        }
    }
    _seedStations = [RRStationStore deduplicateStations:list];
}

- (void)notifyChanged {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:RRStationStoreDidChangeNotification object:self];
    });
}

- (NSArray *)deserializeList:(id)raw {
    if (![raw isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (id item in (NSArray *)raw) {
        if ([item isKindOfClass:[NSDictionary class]]) {
            RRStation *s = [RRStation stationWithDictionary:item];
            if (s) [out addObject:s];
        }
    }
    return [RRStationStore deduplicateStations:out];
}

- (NSArray *)serializeList:(NSArray *)list {
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:[list count]];
    for (RRStation *s in list) {
        [out addObject:[s dictionaryRepresentation]];
    }
    return out;
}

- (void)loadFromDisk {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:RRAppSupportDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self storePath]];
    if ([dict isKindOfClass:[NSDictionary class]]) {
        _favorites = [[self deserializeList:dict[@"favorites"]] mutableCopy];
        _recents = [[self deserializeList:dict[@"recents"]] mutableCopy];
        _customStations = [[self deserializeList:dict[@"customStations"]] mutableCopy];
    }
    [self notifyChanged];
}

- (void)saveToDisk {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:RRAppSupportDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *dict = @{
        @"favorites": [self serializeList:_favorites],
        @"recents": [self serializeList:_recents],
        @"customStations": [self serializeList:_customStations]
    };
    [dict writeToFile:[self storePath] atomically:YES];
}

- (NSInteger)indexOfStation:(RRStation *)station inArray:(NSArray *)arr {
    if (!station) return NSNotFound;
    NSString *key = [station normalizedURLKey];
    if ([key length] == 0) return NSNotFound;
    for (NSUInteger i = 0; i < [arr count]; i++) {
        RRStation *cand = arr[i];
        if ([[cand normalizedURLKey] isEqualToString:key]) {
            return (NSInteger)i;
        }
    }
    return NSNotFound;
}

- (BOOL)isFavorite:(RRStation *)station {
    return ([self indexOfStation:station inArray:_favorites] != NSNotFound);
}

- (BOOL)addFavorite:(RRStation *)station {
    if (!station || [station.streamURL length] == 0) return NO;
    if ([self isFavorite:station]) return NO;
    [_favorites insertObject:[station copy] atIndex:0];
    [self saveToDisk];
    [self notifyChanged];
    return YES;
}

- (void)removeFavorite:(RRStation *)station {
    NSInteger idx = [self indexOfStation:station inArray:_favorites];
    if (idx != NSNotFound) {
        [_favorites removeObjectAtIndex:(NSUInteger)idx];
        [self saveToDisk];
        [self notifyChanged];
    }
}

- (void)toggleFavorite:(RRStation *)station {
    if ([self isFavorite:station]) {
        [self removeFavorite:station];
    } else {
        [self addFavorite:station];
    }
}

- (void)moveFavoriteFromIndex:(NSUInteger)fromIdx toIndex:(NSUInteger)toIdx {
    if (fromIdx >= [_favorites count] || toIdx >= [_favorites count] || fromIdx == toIdx) return;
    RRStation *item = _favorites[fromIdx];
    [_favorites removeObjectAtIndex:fromIdx];
    [_favorites insertObject:item atIndex:toIdx];
    [self saveToDisk];
    [self notifyChanged];
}

- (void)recordRecent:(RRStation *)station {
    if (!station || [station.streamURL length] == 0) return;
    NSInteger idx = [self indexOfStation:station inArray:_recents];
    if (idx != NSNotFound) {
        [_recents removeObjectAtIndex:(NSUInteger)idx];
    }
    [_recents insertObject:[station copy] atIndex:0];
    while ([_recents count] > kRRMaxRecents) {
        [_recents removeLastObject];
    }
    [self saveToDisk];
    [self notifyChanged];
}

- (void)removeRecentAtIndex:(NSUInteger)index {
    if (index >= [_recents count]) return;
    [_recents removeObjectAtIndex:index];
    [self saveToDisk];
    [self notifyChanged];
}

- (NSInteger)importStations:(NSArray *)stations intoFavorites:(BOOL)intoFav {
    NSInteger added = 0;
    for (RRStation *s in stations) {
        if (![s isKindOfClass:[RRStation class]] || [s.streamURL length] == 0) continue;
        if ([self indexOfStation:s inArray:_customStations] == NSNotFound) {
            [_customStations addObject:[s copy]];
        }
        if (intoFav && [self indexOfStation:s inArray:_favorites] == NSNotFound) {
            [_favorites addObject:[s copy]];
            added++;
        }
    }
    if (added > 0 || [stations count] > 0) {
        [self saveToDisk];
        [self notifyChanged];
    }
    return added;
}

- (void)clearAllUserData {
    [_favorites removeAllObjects];
    [_recents removeAllObjects];
    [_customStations removeAllObjects];
    [self saveToDisk];
    [self notifyChanged];
}

+ (NSArray *)deduplicateStations:(NSArray *)stations {
    NSMutableSet *seen = [NSMutableSet set];
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:[stations count]];
    for (RRStation *s in stations) {
        if (![s isKindOfClass:[RRStation class]]) continue;
        NSString *key = [s normalizedURLKey];
        if ([key length] == 0 || [seen containsObject:key]) continue;
        [seen addObject:key];
        [out addObject:s];
    }
    return out;
}

@end
