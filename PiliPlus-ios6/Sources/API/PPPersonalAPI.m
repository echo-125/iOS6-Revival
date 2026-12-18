#import "PPPersonalAPI.h"
#import "PPAPIConstants.h"
#import "PPCookieStore.h"
#import "PPNetworkClient.h"
#import "PPWbiSigner.h"

static NSString *PPPersonalString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static long long PPPersonalLongLong(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}
static NSInteger PPPersonalInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}
static NSTimeInterval PPPersonalDouble(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value doubleValue];
    if ([value isKindOfClass:[NSString class]]) return [value doubleValue];
    return 0.0;
}

@interface PPUserVideoItem ()
@property (nonatomic, copy, readwrite) NSString *bvid;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, copy, readwrite) NSString *cover;
@property (nonatomic, copy, readwrite) NSString *ownerName;
@property (nonatomic, assign, readwrite) long long aid;
@property (nonatomic, assign, readwrite) long long cid;
@property (nonatomic, assign, readwrite) NSTimeInterval duration;
@property (nonatomic, assign, readwrite) NSTimeInterval progress;
@property (nonatomic, assign, readwrite) long long viewCount;
@end

@implementation PPUserVideoItem
- (instancetype)initWithDictionary:(NSDictionary *)raw {
    self = [super init];
    if (self) {
        NSDictionary *history = [raw objectForKey:@"history"];
        if (![history isKindOfClass:[NSDictionary class]]) history = @{};
        self.bvid = PPPersonalString([raw objectForKey:@"bvid"]) ?: PPPersonalString([history objectForKey:@"bvid"]) ?: @"";
        self.aid = PPPersonalLongLong([raw objectForKey:@"aid"]);
        if (self.aid == 0) self.aid = PPPersonalLongLong([raw objectForKey:@"id"]);
        self.cid = PPPersonalLongLong([raw objectForKey:@"cid"]);
        if (self.cid == 0) self.cid = PPPersonalLongLong([history objectForKey:@"cid"]);
        self.title = PPPersonalString([raw objectForKey:@"title"]) ?: @"";
        NSString *cover = PPPersonalString([raw objectForKey:@"cover"]) ?: PPPersonalString([raw objectForKey:@"pic"]);
        if ([cover length] == 0) {
            NSArray *covers = [raw objectForKey:@"covers"];
            if ([covers isKindOfClass:[NSArray class]] && [covers count] > 0) cover = PPPersonalString([covers objectAtIndex:0]);
        }
        self.cover = cover ?: @"";
        NSString *owner = PPPersonalString([raw objectForKey:@"author_name"]);
        NSDictionary *ownerDict = [raw objectForKey:@"owner"];
        if ([ownerDict isKindOfClass:[NSDictionary class]]) owner = PPPersonalString([ownerDict objectForKey:@"name"]);
        NSDictionary *upper = [raw objectForKey:@"upper"];
        if ([upper isKindOfClass:[NSDictionary class]]) owner = PPPersonalString([upper objectForKey:@"name"]);
        self.ownerName = owner ?: @"";
        self.duration = PPPersonalDouble([raw objectForKey:@"duration"]);
        if (self.duration <= 0.0) self.duration = PPPersonalDouble([history objectForKey:@"duration"]);
        self.progress = PPPersonalDouble([raw objectForKey:@"progress"]);
        if (self.progress <= 0.0) self.progress = PPPersonalDouble([history objectForKey:@"progress"]);
        if (self.progress > 0.0 && self.duration > 0.0 && self.progress > self.duration + 5.0) self.progress /= 1000.0;
        NSDictionary *stat = [raw objectForKey:@"stat"];
        if ([stat isKindOfClass:[NSDictionary class]]) self.viewCount = PPPersonalLongLong([stat objectForKey:@"play"]);
        // v1.2.1: watch-later items carry stat.view (not stat.play).
        if (self.viewCount == 0 && [stat isKindOfClass:[NSDictionary class]]) self.viewCount = PPPersonalLongLong([stat objectForKey:@"view"]);
        if (self.viewCount == 0) self.viewCount = PPPersonalLongLong([raw objectForKey:@"play"]);
    }
    return self;
}
@end

@interface PPFavFolderItem ()
@property (nonatomic, assign, readwrite) long long folderID;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, assign, readwrite) NSInteger mediaCount;
@end

@implementation PPFavFolderItem
- (instancetype)initWithDictionary:(NSDictionary *)raw {
    self = [super init];
    if (self) {
        _folderID = PPPersonalLongLong([raw objectForKey:@"id"]);
        if (_folderID == 0) _folderID = PPPersonalLongLong([raw objectForKey:@"fid"]);
        _title = [PPPersonalString([raw objectForKey:@"title"]) ?: @"" copy];
        _mediaCount = PPPersonalInteger([raw objectForKey:@"media_count"]);
    }
    return self;
}
@end

// v1.2.0: PPUnreadSummary removed (unread notifications cut).

@interface PPPersonalAPI ()
- (id)getJSONPath:(NSString *)path
           params:(NSDictionary *)params
              wbi:(BOOL)wbi
       extraHeaders:(NSDictionary *)extraHeaders
          outCode:(NSInteger *)outCode
            error:(NSError **)error;
@end

@implementation PPPersonalAPI {
    NSInteger _toViewLastAPICode;
}

#ifdef ENABLE_AUTOTEST
static NSInteger gPPToViewRequestCount = 0;
static NSInteger gPPToViewSyntheticFailures = 0;
+ (NSInteger)ppAutotestToViewRequestCount { @synchronized(self) { return gPPToViewRequestCount; } }
+ (void)ppAutotestResetToViewCounters { @synchronized(self) { gPPToViewRequestCount = 0; gPPToViewSyntheticFailures = 0; } }
+ (void)ppAutotestSetToViewSyntheticFailures:(NSInteger)failCount { @synchronized(self) { gPPToViewSyntheticFailures = failCount; } }
#endif

+ (instancetype)sharedAPI {
    static PPPersonalAPI *shared = nil;
    if (shared == nil) shared = [[PPPersonalAPI alloc] init];
    return shared;
}

- (id)getJSONPath:(NSString *)path
          params:(NSDictionary *)params
             wbi:(BOOL)wbi
      extraHeaders:(NSDictionary *)extraHeaders
         error:(NSError **)error {
    return [self getJSONPath:path params:params wbi:wbi extraHeaders:extraHeaders outCode:NULL error:error];
}

- (id)getJSONPath:(NSString *)path
           params:(NSDictionary *)params
              wbi:(BOOL)wbi
       extraHeaders:(NSDictionary *)extraHeaders
          outCode:(NSInteger *)outCode
            error:(NSError **)error {
    if (outCode != NULL) *outCode = -1;
    NSDictionary *signedParams = params;
    if (wbi) {
        NSError *signError = nil;
        signedParams = [[PPWbiSigner sharedSigner] signedParametersForParameters:params error:&signError];
        if (signedParams == nil) {
            if (error != NULL) *error = signError;
            return nil;
        }
    }
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:path]
                                                       parameters:signedParams
                                                             kind:PPNetworkRequestKindWeb
                                                     extraHeaders:extraHeaders
                                                          timeout:20.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (error != NULL) *error = requestError;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL && *error == nil) {
            *error = [NSError errorWithDomain:@"com.piliplus.ios6.personal" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"invalid response"}];
        }
        return nil;
    }
    NSInteger apiCode = PPPersonalInteger([json objectForKey:@"code"]);
    if (outCode != NULL) *outCode = apiCode;
    if (apiCode != 0) {
        // v1.2.1 (bug 4 root cause): a non-zero business code used to be
        // collapsed into "no data, no error". Propagate a real NSError so the
        // list UI can show a retry state instead of a silent empty page.
        if (error != NULL) {
            NSString *msg = PPPersonalString([json objectForKey:@"message"]) ?: PPPersonalString([json objectForKey:@"msg"]) ?: @"request rejected";
            *error = [NSError errorWithDomain:@"com.piliplus.ios6.personal" code:apiCode userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        return nil;
    }
    return json;
}

- (NSArray *)historyItemsWithError:(NSError **)error {
    id json = [self getJSONPath:@"/x/web-interface/history/cursor"
                        params:@{@"mode": @"all", @"type": @"archive", @"ps": @20, @"max": @0, @"business": @"archive"}
                           wbi:NO extraHeaders:nil error:error];
    NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [json objectForKey:@"data"] : nil;
    NSArray *list = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"list"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    for (id raw in list) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        PPUserVideoItem *item = [[PPUserVideoItem alloc] initWithDictionary:raw];
        if ([item.bvid length] > 0) [items addObject:item];
    }
    return [items copy];
}

- (NSArray *)toViewItemsWithError:(NSError **)error {
    return [self toViewItemsWithPage:1 hasMore:NULL error:error];
}

// v1.2.1 (bug 4): watch-later endpoint is WBI-signed and requires the query
// parameters the original PiliPlus sends (UserHttp.seeYouLater): pn, ps,
// viewed, key, asc, need_split, web_location. The previous code passed
// `params:nil` with wbi:YES: a nil parameter dictionary cannot be WBI-signed,
// so the request never left the device and the page was always empty.
- (NSArray *)toViewItemsWithPage:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error {
    if (hasMore != NULL) *hasMore = NO;
    NSInteger pg = page > 0 ? page : 1;
#ifdef ENABLE_AUTOTEST
    {
        BOOL synthetic = NO;
        @synchronized([PPPersonalAPI class]) {
            gPPToViewRequestCount += 1;
            if (gPPToViewSyntheticFailures > 0) { gPPToViewSyntheticFailures -= 1; synthetic = YES; }
        }
        if (synthetic) {
            _toViewLastAPICode = -9999;
            if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.personal" code:-9999 userInfo:@{NSLocalizedDescriptionKey: @"synthetic autotest failure"}];
            return @[];
        }
    }
#endif
    NSDictionary *params = @{
        @"pn": @(pg), @"ps": @20, @"viewed": @0, @"key": @"", @"asc": @"false",
        @"need_split": @"true", @"web_location": @333.881
    };
    NSInteger code = -1;
    NSError *requestError = nil;
    id json = [self getJSONPath:@"/x/v2/history/toview/web"
                         params:params
                            wbi:YES
                  extraHeaders:@{@"Referer": @"https://www.bilibili.com/"}
                       outCode:&code
                         error:&requestError];
    _toViewLastAPICode = code;
    if (error != NULL) *error = requestError;
    if ([[requestError domain] isEqualToString:@"com.piliplus.ios6.personal"] && [requestError code] == -9999) return @[];
    NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [json objectForKey:@"data"] : nil;
    if (![data isKindOfClass:[NSDictionary class]]) {
        if (json != nil && error != NULL && *error == nil) {
            *error = [NSError errorWithDomain:@"com.piliplus.ios6.personal" code:code userInfo:@{NSLocalizedDescriptionKey: @"missing data"}];
        }
        return @[];
    }
    NSArray *list = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"list"] : nil;
    if (list != nil && ![list isKindOfClass:[NSArray class]]) list = nil;
    NSMutableArray *items = [NSMutableArray array];
    for (id raw in list) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        PPUserVideoItem *item = [[PPUserVideoItem alloc] initWithDictionary:raw];
        if ([item.bvid length] > 0) [items addObject:item];
    }
    if (hasMore != NULL) {
        NSInteger total = PPPersonalInteger([data objectForKey:@"count"]);
        *hasMore = ([items count] >= 20) || (total > pg * 20);
    }
    if (json == nil && error != NULL && *error == nil) {
        *error = [NSError errorWithDomain:@"com.piliplus.ios6.personal" code:code userInfo:@{NSLocalizedDescriptionKey: @"request failed"}];
    }
    return [items copy];
}

- (NSInteger)toViewLastAPICode { return _toViewLastAPICode; }

- (NSArray *)favFoldersWithMid:(long long)mid error:(NSError **)error {
    id json = [self getJSONPath:@"/x/v3/fav/folder/created/list-all"
                        params:@{@"up_mid": @(mid), @"web_location": @"333.1387"}
                           wbi:NO extraHeaders:nil error:error];
    NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [json objectForKey:@"data"] : nil;
    NSArray *list = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"list"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    for (id raw in list) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        PPFavFolderItem *folder = [[PPFavFolderItem alloc] initWithDictionary:raw];
        if (folder.folderID > 0) [items addObject:folder];
    }
    return [items copy];
}

- (NSArray *)favResourcesInFolder:(long long)folderID page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error {
    if (hasMore != NULL) *hasMore = NO;
    id json = [self getJSONPath:@"/x/v3/fav/resource/list"
                        params:@{@"media_id": @(folderID), @"pn": @(MAX(1, page)), @"ps": @20, @"platform": @"web"}
                           wbi:NO extraHeaders:nil error:error];
    NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [json objectForKey:@"data"] : nil;
    if (![data isKindOfClass:[NSDictionary class]]) return @[];
    id more = [data objectForKey:@"has_more"];
    if (hasMore != NULL && [more respondsToSelector:@selector(boolValue)]) *hasMore = [more boolValue];
    NSArray *medias = [data objectForKey:@"medias"];
    NSMutableArray *items = [NSMutableArray array];
    for (id raw in medias) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        PPUserVideoItem *item = [[PPUserVideoItem alloc] initWithDictionary:raw];
        if ([item.bvid length] > 0) [items addObject:item];
    }
    return [items copy];
}

// v1.2.0: -unreadSummaryWithError: removed; no /x/msgfeed/unread call remains.

- (NSDictionary *)validateCookieHeader:(NSString *)cookieHeader error:(NSError **)error {
    if ([cookieHeader length] == 0) return nil;
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/member/web/account"]
                                                       parameters:nil
                                                             kind:PPNetworkRequestKindWeb
                                                     extraHeaders:@{@"Cookie": cookieHeader}
                                                          timeout:20.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (error != NULL) *error = requestError;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) return nil;
    if (PPPersonalInteger([json objectForKey:@"code"]) != 0) return nil;
    NSDictionary *data = [json objectForKey:@"data"];
    return [data isKindOfClass:[NSDictionary class]] ? data : nil;
}

- (NSTimeInterval)cloudProgressForBvid:(NSString *)bvid cid:(long long)cid error:(NSError **)error {
    if ([bvid length] == 0) return -1.0;
    NSArray *items = [self historyItemsWithError:error];
    for (PPUserVideoItem *item in items) {
        if (![item.bvid isEqualToString:bvid]) continue;
        if (cid > 0 && item.cid > 0 && item.cid != cid) continue;
        if (item.progress >= 1.0) return item.progress;
    }
    return -1.0;
}
@end
