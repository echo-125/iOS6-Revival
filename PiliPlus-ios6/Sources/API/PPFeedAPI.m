#import "PPFeedAPI.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"
#import "PPWbiSigner.h"
#import "PPQueryCodec.h"

static NSString *PPFeedString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static NSInteger PPFeedInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}
static long long PPFeedLongLong(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}
static NSTimeInterval PPFeedDurationSeconds(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value doubleValue];
    if (![value isKindOfClass:[NSString class]]) return 0.0;
    NSArray *parts = [value componentsSeparatedByString:@":"];
    if ([parts count] == 2) return [[parts objectAtIndex:0] integerValue] * 60.0 + [[parts objectAtIndex:1] integerValue];
    if ([parts count] == 3) return [[parts objectAtIndex:0] integerValue] * 3600.0 + [[parts objectAtIndex:1] integerValue] * 60.0 + [[parts objectAtIndex:2] integerValue];
    return [value doubleValue];
}
static BOOL PPFeedHasVVoucher(NSDictionary *root) {
    id top = [root objectForKey:@"v_voucher"];
    if ([top isKindOfClass:[NSString class]] && [top length] > 0) return YES;
    id data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        id inner = [data objectForKey:@"v_voucher"];
        if ([inner isKindOfClass:[NSString class]] && [inner length] > 0) return YES;
    }
    return NO;
}

static NSString *PPFeedCleanTitle(NSString *rawTitle) {
    if (![rawTitle isKindOfClass:[NSString class]] || [rawTitle length] == 0) return @"";
    NSMutableString *title = [rawTitle mutableCopy];
    // Search results highlight matched terms with literal <em class="keyword">
    // markup; strip the tags and common entities before showing titles.
    while (YES) {
        NSRange open = [title rangeOfString:@"<em"];
        if (open.location == NSNotFound) break;
        NSRange close = [title rangeOfString:@">" options:0 range:NSMakeRange(open.location, [title length] - open.location)];
        if (close.location == NSNotFound) break;
        [title deleteCharactersInRange:NSMakeRange(open.location, close.location - open.location + 1)];
    }
    [title replaceOccurrencesOfString:@"</em>" withString:@"" options:0 range:NSMakeRange(0, [title length])];
    [title replaceOccurrencesOfString:@"&amp;" withString:@"&" options:0 range:NSMakeRange(0, [title length])];
    [title replaceOccurrencesOfString:@"&quot;" withString:@"\"" options:0 range:NSMakeRange(0, [title length])];
    [title replaceOccurrencesOfString:@"&#39;" withString:@"'" options:0 range:NSMakeRange(0, [title length])];
    [title replaceOccurrencesOfString:@"&lt;" withString:@"<" options:0 range:NSMakeRange(0, [title length])];
    [title replaceOccurrencesOfString:@"&gt;" withString:@">" options:0 range:NSMakeRange(0, [title length])];
    return [title copy];
}

@interface PPFeedVideoItem ()
@property (nonatomic, copy, readwrite) NSString *bvid;
@property (nonatomic, assign, readwrite) long long aid;
@property (nonatomic, assign, readwrite) long long cid;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, copy, readwrite) NSString *pic;
@property (nonatomic, copy, readwrite) NSString *ownerName;
@property (nonatomic, copy, readwrite) NSString *ownerFace;
@property (nonatomic, assign, readwrite) NSTimeInterval duration;
@property (nonatomic, assign, readwrite) long long viewCount;
- (instancetype)initWithDictionary:(NSDictionary *)raw searchShape:(BOOL)searchShape;
@end

@implementation PPFeedVideoItem
- (instancetype)initWithDictionary:(NSDictionary *)raw searchShape:(BOOL)searchShape {
    self = [super init];
    if (self) {
        self.bvid = PPFeedString([raw objectForKey:@"bvid"]) ?: @"";
        self.aid = PPFeedLongLong([raw objectForKey:@"aid"]);
        if (self.aid == 0) self.aid = PPFeedLongLong([raw objectForKey:@"id"]);
        self.cid = PPFeedLongLong([raw objectForKey:@"cid"]);
        self.title = PPFeedCleanTitle(PPFeedString([raw objectForKey:@"title"]) ?: @"");
        self.pic = PPFeedString([raw objectForKey:@"pic"]) ?: @"";
        NSDictionary *owner = [raw objectForKey:@"owner"];
        if ([owner isKindOfClass:[NSDictionary class]]) {
            self.ownerName = PPFeedString([owner objectForKey:@"name"]) ?: @"";
            self.ownerFace = PPFeedString([owner objectForKey:@"face"]) ?: @"";
        } else {
            self.ownerName = searchShape ? (PPFeedString([raw objectForKey:@"author"]) ?: @"") : @"";
            self.ownerFace = @"";
        }
        self.duration = searchShape ? PPFeedDurationSeconds([raw objectForKey:@"duration"]) : PPFeedLongLong([raw objectForKey:@"duration"]);
        NSDictionary *stat = [raw objectForKey:@"stat"];
        if ([stat isKindOfClass:[NSDictionary class]]) self.viewCount = PPFeedLongLong([stat objectForKey:@"view"]);
        else if (searchShape) self.viewCount = PPFeedLongLong([raw objectForKey:@"play"]);
    }
    return self;
}
@end

@interface PPFeedPageResult ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, copy, readwrite) NSArray *items;
@property (nonatomic, assign, readwrite) BOOL vVoucherPresent;
@end
@implementation PPFeedPageResult
- (NSInteger)itemCount { return (NSInteger)[self.items count]; }
- (BOOL)riskBlocked { return self.apiCode == -352; }
@end

@interface PPSearchResult ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, copy, readwrite) NSArray *items;
@property (nonatomic, assign, readwrite) NSInteger videoItemCount;
@property (nonatomic, assign, readwrite) BOOL vVoucherPresent;
@property (nonatomic, copy, readwrite) NSString *groupSummary;
@end
@implementation PPSearchResult
- (NSInteger)itemCount { return (NSInteger)[self.items count]; }
- (BOOL)riskBlocked { return self.apiCode == -352; }
@end

@implementation PPSearchUserItem
- (instancetype)initWithDictionary:(NSDictionary *)raw {
    self = [super init];
    if (self) {
        _mid = PPFeedLongLong([raw objectForKey:@"mid"]);
        _name = [PPFeedString([raw objectForKey:@"uname"]) ?: @"" copy];
        _face = [PPFeedString([raw objectForKey:@"upic"]) ?: @"" copy];
        _sign = [PPFeedString([raw objectForKey:@"usign"]) ?: @"" copy];
        _fans = PPFeedLongLong([raw objectForKey:@"fans"]);
        _videoCount = PPFeedLongLong([raw objectForKey:@"videos"]);
        _level = PPFeedInteger([raw objectForKey:@"level"]);
    }
    return self;
}
@end

@implementation PPFeedAPI
+ (instancetype)sharedAPI {
    static PPFeedAPI *sharedAPI = nil;
    if (sharedAPI == nil) sharedAPI = [[PPFeedAPI alloc] init];
    return sharedAPI;
}

- (PPFeedPageResult *)pageResultWithJSON:(id)json status:(NSInteger)status rawItems:(NSArray *)rawItems searchShape:(BOOL)searchShape {
    PPFeedPageResult *result = [[PPFeedPageResult alloc] init];
    result.httpStatus = status;
    result.items = @[];
    if (![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPFeedInteger([root objectForKey:@"code"]);
    result.message = PPFeedString([root objectForKey:@"message"]) ?: @"";
    result.vVoucherPresent = PPFeedHasVVoucher(root);
    NSMutableArray *items = [NSMutableArray array];
    if ([rawItems isKindOfClass:[NSArray class]]) {
        for (id raw in rawItems) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            PPFeedVideoItem *item = [[PPFeedVideoItem alloc] initWithDictionary:raw searchShape:searchShape];
            if ([item.bvid length] > 0 || item.aid > 0) [items addObject:item];
        }
    }
    result.items = items;
    return result;
}

- (PPFeedPageResult *)recommendPageWithFreshIdx:(NSInteger)freshIdx brush:(NSInteger)brush error:(NSError **)error {
    PPFeedPageResult *result = [[PPFeedPageResult alloc] init];
    result.items = @[];
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{
        @"version": @1, @"feed_version": @"V8", @"homepage_ver": @1, @"ps": @12,
        @"fresh_idx": @(freshIdx), @"brush": @(brush), @"fresh_type": @4
    } error:&signError];
    if (params == nil) {
        result.apiCode = -1;
        result.message = @"WBI signing failed";
        if (error != NULL) *error = signError;
        return result;
    }
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/wbi/index/top/feed/rcmd"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindWeb timeout:20.0 statusCode:&status error:&requestError];
    result.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPFeedInteger([root objectForKey:@"code"]);
    result.message = PPFeedString([root objectForKey:@"message"]) ?: @"";
    result.vVoucherPresent = PPFeedHasVVoucher(root);
    NSDictionary *data = [root objectForKey:@"data"];
    NSArray *rawItems = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"item"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    if ([rawItems isKindOfClass:[NSArray class]]) {
        for (id raw in rawItems) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            PPFeedVideoItem *item = [[PPFeedVideoItem alloc] initWithDictionary:raw searchShape:NO];
            if ([item.bvid length] > 0 || item.aid > 0) [items addObject:item];
        }
    }
    result.items = items;
    return result;
}

- (PPSearchResult *)searchVideosWithKeyword:(NSString *)keyword page:(NSInteger)page error:(NSError **)error {
    return [self searchVideosWithKeyword:keyword page:page order:@"" duration:0 error:error];
}

- (PPSearchResult *)searchVideosWithKeyword:(NSString *)keyword
                                       page:(NSInteger)page
                                      order:(NSString *)order
                                   duration:(NSInteger)duration
                                      error:(NSError **)error {
    PPSearchResult *result = [[PPSearchResult alloc] init];
    result.items = @[];
    result.groupSummary = @"video";
    NSError *signError = nil;
    NSMutableDictionary *searchParams = [@{
        @"search_type": @"video", @"keyword": keyword ?: @"", @"page": @(page),
        @"page_size": @20, @"platform": @"pc", @"web_location": @1430654
    } mutableCopy];
    if ([order length] > 0) [searchParams setObject:order forKey:@"order"];
    if (duration > 0) [searchParams setObject:@(duration) forKey:@"duration"];
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:searchParams error:&signError];
    if (params == nil) {
        result.apiCode = -1;
        result.message = @"WBI signing failed";
        if (error != NULL) *error = signError;
        return result;
    }
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/wbi/search/type"];
    NSDictionary *extra = @{@"Origin": @"https://search.bilibili.com", @"Referer": PPAPIReferer};
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindWeb extraHeaders:extra timeout:20.0 statusCode:&status error:&requestError];
    result.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPFeedInteger([root objectForKey:@"code"]);
    result.message = PPFeedString([root objectForKey:@"message"]) ?: @"";
    result.vVoucherPresent = PPFeedHasVVoucher(root);
    NSDictionary *data = [root objectForKey:@"data"];
    NSArray *rawItems = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"result"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    if ([rawItems isKindOfClass:[NSArray class]]) {
        for (id raw in rawItems) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            PPFeedVideoItem *item = [[PPFeedVideoItem alloc] initWithDictionary:raw searchShape:YES];
            if ([item.bvid length] > 0) [items addObject:item];
        }
    }
    result.items = items;
    result.videoItemCount = (NSInteger)[items count];
    return result;
}

- (PPSearchResult *)searchAllWithKeyword:(NSString *)keyword page:(NSInteger)page error:(NSError **)error {
    PPSearchResult *result = [[PPSearchResult alloc] init];
    result.items = @[];
    result.groupSummary = @"";
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{
        @"search_type": @"all", @"keyword": keyword ?: @"", @"page": @(page),
        @"page_size": @20, @"platform": @"pc", @"web_location": @1430654
    } error:&signError];
    if (params == nil) {
        result.apiCode = -1;
        result.message = @"WBI signing failed";
        if (error != NULL) *error = signError;
        return result;
    }
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/wbi/search/all/v2"];
    NSDictionary *extra = @{@"Origin": @"https://search.bilibili.com", @"Referer": PPAPIReferer};
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindWeb extraHeaders:extra timeout:20.0 statusCode:&status error:&requestError];
    result.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPFeedInteger([root objectForKey:@"code"]);
    result.message = PPFeedString([root objectForKey:@"message"]) ?: @"";
    result.vVoucherPresent = PPFeedHasVVoucher(root);
    NSDictionary *data = [root objectForKey:@"data"];
    NSArray *groups = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"result"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    NSMutableArray *groupTexts = [NSMutableArray array];
    if ([groups isKindOfClass:[NSArray class]]) {
        for (id rawGroup in groups) {
            if (![rawGroup isKindOfClass:[NSDictionary class]]) continue;
            NSString *type = PPFeedString([rawGroup objectForKey:@"result_type"]) ?: @"unknown";
            NSArray *groupItems = [rawGroup objectForKey:@"data"];
            NSInteger count = [groupItems isKindOfClass:[NSArray class]] ? (NSInteger)[groupItems count] : 0;
            [groupTexts addObject:[NSString stringWithFormat:@"%@:%ld", type, (long)count]];
            if ([groupItems isKindOfClass:[NSArray class]]) {
                for (id raw in groupItems) {
                    if (![raw isKindOfClass:[NSDictionary class]]) continue;
                    PPFeedVideoItem *item = [[PPFeedVideoItem alloc] initWithDictionary:raw searchShape:YES];
                    if ([item.bvid length] > 0) [items addObject:item];
                }
            }
        }
    }
    result.items = items;
    result.videoItemCount = (NSInteger)[items count];
    result.groupSummary = [groupTexts componentsJoinedByString:@","];
    return result;
}

- (PPSearchResult *)searchUsersWithKeyword:(NSString *)keyword page:(NSInteger)page error:(NSError **)error {
    PPSearchResult *result = [[PPSearchResult alloc] init];
    result.items = @[];
    result.groupSummary = @"bili_user";
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{
        @"search_type": @"bili_user", @"keyword": keyword ?: @"", @"page": @(page),
        @"page_size": @20, @"platform": @"pc", @"web_location": @1430654
    } error:&signError];
    if (params == nil) {
        result.apiCode = -1;
        result.message = @"WBI signing failed";
        if (error != NULL) *error = signError;
        return result;
    }
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/wbi/search/type"];
    NSDictionary *extra = @{@"Origin": @"https://search.bilibili.com", @"Referer": PPAPIReferer};
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindWeb extraHeaders:extra timeout:20.0 statusCode:&status error:&requestError];
    result.httpStatus = status;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        result.apiCode = -1;
        result.message = @"transport or JSON failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    NSDictionary *root = json;
    result.apiCode = PPFeedInteger([root objectForKey:@"code"]);
    result.message = PPFeedString([root objectForKey:@"message"]) ?: @"";
    result.vVoucherPresent = PPFeedHasVVoucher(root);
    NSDictionary *data = [root objectForKey:@"data"];
    NSArray *rawItems = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"result"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    if ([rawItems isKindOfClass:[NSArray class]]) {
        for (id raw in rawItems) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            PPSearchUserItem *user = [[PPSearchUserItem alloc] initWithDictionary:raw];
            if (user.mid > 0) [items addObject:user];
        }
    }
    result.items = items;
    result.videoItemCount = 0;
    return result;
}

- (PPFeedPageResult *)hotPageWithIndex:(NSInteger)index error:(NSError **)error {
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/popular"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                       parameters:@{@"pn": @(index), @"ps": @20}
                                                             kind:PPNetworkRequestKindWeb
                                                          timeout:20.0
                                                       statusCode:&status
                                                            error:&requestError];
    NSArray *rawItems = ([json isKindOfClass:[NSDictionary class]] && [[json objectForKey:@"data"] isKindOfClass:[NSDictionary class]])
        ? [[json objectForKey:@"data"] objectForKey:@"list"] : nil;
    PPFeedPageResult *result = [self pageResultWithJSON:json status:status rawItems:rawItems searchShape:NO];
    if (requestError != nil) result.apiCode = -1;
    if (error != NULL) *error = requestError;
    return result;
}

- (PPFeedPageResult *)rankingWithError:(NSError **)error {
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/ranking/v2"];
    NSInteger status = -1;
    NSError *requestError = nil;
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{@"rid": @0, @"type": @"all"} error:&signError];
    id json = nil;
    if (params != nil) {
        json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:@{@"Origin": @"https://www.bilibili.com", @"Referer": @"https://www.bilibili.com/"}
                                                           timeout:20.0
                                                        statusCode:&status
                                                             error:&requestError];
    } else {
        requestError = signError;
    }
    NSArray *rawItems = ([json isKindOfClass:[NSDictionary class]] && [[json objectForKey:@"data"] isKindOfClass:[NSDictionary class]])
        ? [[json objectForKey:@"data"] objectForKey:@"list"] : nil;
    PPFeedPageResult *result = [self pageResultWithJSON:json status:status rawItems:rawItems searchShape:NO];
    if (requestError != nil) result.apiCode = -1;
    if (error != NULL) *error = requestError;
    return result;
}

- (PPFeedPageResult *)weeklyWithError:(NSError **)error {
    NSDictionary *extra = @{@"Origin": @"https://www.bilibili.com", @"Referer": @"https://www.bilibili.com/v/popular/weekly"};
    NSError *signError = nil;
    NSDictionary *listParams = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{@"web_location": @333.934} error:&signError];
    NSInteger status = -1;
    NSError *requestError = nil;
    id listJSON = listParams != nil ? [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/web-interface/popular/series/list"]
                                                                                  parameters:listParams
                                                                                        kind:PPNetworkRequestKindWeb
                                                                                extraHeaders:extra
                                                                                     timeout:20.0
                                                                                  statusCode:&status
                                                                                       error:&requestError] : nil;
    NSDictionary *data = ([listJSON isKindOfClass:[NSDictionary class]]) ? [listJSON objectForKey:@"data"] : nil;
    NSArray *series = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"list"] : nil;
    NSNumber *number = nil;
    if ([series isKindOfClass:[NSArray class]]) {
        for (id item in series) {
            if (![item isKindOfClass:[NSDictionary class]]) continue;
            id rawNumber = [item objectForKey:@"number"];
            if (rawNumber != nil) {
                number = @(PPFeedLongLong(rawNumber));
                break;
            }
        }
    }
    if (number == nil || [number integerValue] <= 0) {
        PPFeedPageResult *failed = [[PPFeedPageResult alloc] init];
        failed.httpStatus = status;
        failed.apiCode = -1;
        failed.message = @"每周必看期号不可用";
        failed.items = @[];
        if (error != NULL) *error = requestError ?: signError;
        return failed;
    }
    NSDictionary *oneParams = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{@"number": number, @"web_location": @333.934} error:&signError];
    NSInteger oneStatus = -1;
    NSError *oneError = nil;
    id oneJSON = oneParams != nil ? [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/web-interface/popular/series/one"]
                                                                              parameters:oneParams
                                                                                    kind:PPNetworkRequestKindWeb
                                                                            extraHeaders:@{@"Origin": @"https://www.bilibili.com", @"Referer": @"https://www.bilibili.com/v/popular/weekly"}
                                                                                 timeout:20.0
                                                                              statusCode:&oneStatus
                                                                                   error:&oneError] : nil;
    NSDictionary *oneData = ([oneJSON isKindOfClass:[NSDictionary class]]) ? [oneJSON objectForKey:@"data"] : nil;
    NSArray *rawItems = ([oneData isKindOfClass:[NSDictionary class]]) ? [oneData objectForKey:@"list"] : nil;
    PPFeedPageResult *result = [self pageResultWithJSON:oneJSON status:oneStatus rawItems:rawItems searchShape:NO];
    if (oneError != nil) result.apiCode = -1;
    if (error != NULL) *error = oneError;
    return result;
}

- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page error:(NSError **)error {
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{
        @"mid": @(mid), @"ps": @30, @"tid": @0, @"pn": @(page), @"keyword": @"",
        @"order": @"pubdate", @"platform": @"web", @"web_location": @333.1387,
        @"order_avoided": @"true", @"dm_img_list": @"[]",
        @"dm_img_str": PPRandomBase64String(16, 64),
        @"dm_cover_img_str": PPRandomBase64String(32, 128),
        @"dm_img_inter": @"{\"ds\":[],\"wh\":[0,0,0],\"of\":[0,0,0]}"
    } error:&signError];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = nil;
    if (params != nil) {
        NSString *referer = [NSString stringWithFormat:@"https://space.bilibili.com/%lld", mid];
        json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/space/wbi/arc/search"]
                                                          parameters:params
                                                                kind:PPNetworkRequestKindWeb
                                                        extraHeaders:@{@"Origin": @"https://space.bilibili.com", @"Referer": referer}
                                                             timeout:20.0
                                                          statusCode:&status
                                                               error:&requestError];
    } else {
        requestError = signError;
    }
    NSDictionary *data = ([json isKindOfClass:[NSDictionary class]]) ? [json objectForKey:@"data"] : nil;
    NSDictionary *list = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"list"] : nil;
    NSArray *rawItems = ([list isKindOfClass:[NSDictionary class]]) ? [list objectForKey:@"vlist"] : nil;
    PPFeedPageResult *result = [self pageResultWithJSON:json status:status rawItems:rawItems searchShape:YES];
    if (requestError != nil) result.apiCode = -1;
    if (error != NULL) *error = requestError;
    return result;
}

- (NSDictionary *)cardDictionaryForMid:(long long)mid error:(NSError **)error {
    if (mid <= 0) return nil;
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/card"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                       parameters:@{@"mid": @(mid), @"photo": @"false"}
                                                             kind:PPNetworkRequestKindWeb
                                                          timeout:20.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = requestError;
        return nil;
    }
    if (PPFeedInteger([json objectForKey:@"code"]) != 0) return nil;
    NSDictionary *data = [json objectForKey:@"data"];
    id card = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"card"] : nil;
    if (![card isKindOfClass:[NSDictionary class]]) return nil;
    NSMutableDictionary *result = [card mutableCopy];
    if ([data isKindOfClass:[NSDictionary class]]) {
        for (NSString *key in @[@"archive_count", @"follower", @"like_num"]) {
            id value = [data objectForKey:key];
            if (value != nil) [result setObject:value forKey:key];
        }
    }
    return [result copy];
}

- (NSArray *)suggestionsForKeyword:(NSString *)keyword error:(NSError **)error {
    if ([keyword length] == 0) return @[];
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{
        @"term": keyword, @"highlight": @0, @"spmid": @"333.1365", @"web_location": @"333.1365"
    } error:&signError];
    if (params == nil) {
        if (error != NULL) *error = signError;
        return @[];
    }
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/web-interface/suggest"]
                                                       parameters:params
                                                             kind:PPNetworkRequestKindWeb
                                                          timeout:12.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = requestError;
        return @[];
    }
    NSDictionary *data = [json objectForKey:@"data"];
    id result = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"result"] : nil;
    NSArray *tags = nil;
    if ([result isKindOfClass:[NSDictionary class]]) tags = [result objectForKey:@"tag"];
    else if ([result isKindOfClass:[NSArray class]]) tags = result;
    NSMutableArray *suggestions = [NSMutableArray array];
    for (id item in tags) {
        NSString *term = nil;
        if ([item isKindOfClass:[NSString class]]) term = item;
        else if ([item isKindOfClass:[NSDictionary class]]) term = PPFeedString([item objectForKey:@"term"]) ?: PPFeedString([item objectForKey:@"name"]);
        if ([term length] > 0 && ![suggestions containsObject:term]) [suggestions addObject:term];
    }
    return [suggestions copy];
}

- (NSArray *)hotWordsWithError:(NSError **)error {
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:@"https://s.search.bilibili.com/main/hotword"
                                                       parameters:nil
                                                             kind:PPNetworkRequestKindWeb
                                                          timeout:12.0
                                                       statusCode:&status
                                                            error:&requestError];
    NSArray *raw = nil;
    if ([json isKindOfClass:[NSDictionary class]]) {
        id list = [json objectForKey:@"list"];
        if (![list isKindOfClass:[NSArray class]]) {
            id data = [json objectForKey:@"data"];
            if ([data isKindOfClass:[NSDictionary class]]) list = [data objectForKey:@"list"];
            else if ([data isKindOfClass:[NSArray class]]) list = data;
        }
        if ([list isKindOfClass:[NSArray class]]) raw = list;
    } else if ([json isKindOfClass:[NSArray class]]) {
        raw = json;
    }
    NSMutableArray *words = [NSMutableArray array];
    for (id item in raw) {
        NSString *word = nil;
        if ([item isKindOfClass:[NSString class]]) word = item;
        else if ([item isKindOfClass:[NSDictionary class]]) {
            word = PPFeedString([item objectForKey:@"show_name"]) ?: PPFeedString([item objectForKey:@"keyword"]) ?: PPFeedString([item objectForKey:@"word"]);
        }
        if ([word length] > 0 && ![words containsObject:word]) [words addObject:word];
    }
    if (error != NULL) *error = requestError;
    return [words copy];
}

- (NSString *)defaultSearchKeywordWithError:(NSError **)error {
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{} error:&signError];
    if (params == nil) {
        if (error != NULL) *error = signError;
        return nil;
    }
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/web-interface/wbi/search/default"]
                                                       parameters:params
                                                             kind:PPNetworkRequestKindWeb
                                                          timeout:12.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = requestError;
        return nil;
    }
    NSDictionary *data = [json objectForKey:@"data"];
    if (![data isKindOfClass:[NSDictionary class]]) return nil;
    for (NSString *key in @[@"show_name", @"name", @"word", @"keyword"]) {
        NSString *value = PPFeedString([data objectForKey:key]);
        if ([value length] > 0) return value;
    }
    return nil;
}
@end
