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

@interface PPUnreadSummary ()
@property (nonatomic, assign, readwrite) NSInteger replyCount;
@property (nonatomic, assign, readwrite) NSInteger mentionCount;
@property (nonatomic, assign, readwrite) NSInteger likeCount;
@property (nonatomic, assign, readwrite) NSInteger systemCount;
@end

@implementation PPUnreadSummary
- (instancetype)initWithData:(NSDictionary *)data {
    self = [super init];
    if (self) {
        _replyCount = PPPersonalInteger([data objectForKey:@"reply"]);
        _mentionCount = PPPersonalInteger([data objectForKey:@"at"]);
        _likeCount = PPPersonalInteger([data objectForKey:@"like"]);
        _systemCount = PPPersonalInteger([data objectForKey:@"sys_msg"]);
    }
    return self;
}
- (NSString *)summaryText {
    return [NSString stringWithFormat:@"回复: %ld条 · @我: %ld条 · 收到的赞: %ld条 · 系统通知: %ld条",
            (long)_replyCount, (long)_mentionCount, (long)_likeCount, (long)_systemCount];
}
@end

@implementation PPPersonalAPI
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
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) return nil;
    if (PPPersonalInteger([json objectForKey:@"code"]) != 0) return nil;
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
    id json = [self getJSONPath:@"/x/v2/history/toview/web" params:nil wbi:YES extraHeaders:nil error:error];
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

- (PPUnreadSummary *)unreadSummaryWithError:(NSError **)error {
    id json = [self getJSONPath:@"/x/msgfeed/unread" params:nil wbi:NO extraHeaders:nil error:error];
    NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [json objectForKey:@"data"] : nil;
    if (![data isKindOfClass:[NSDictionary class]]) return nil;
    return [[PPUnreadSummary alloc] initWithData:data];
}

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
