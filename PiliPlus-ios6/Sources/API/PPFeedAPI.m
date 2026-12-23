#import "PPFeedAPI.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"
#import "PPWbiSigner.h"
#import "PPQueryCodec.h"

#ifdef ENABLE_AUTOTEST
#import "PPAutotestLog.h"
static NSMutableArray *gPPSpaceOrderLog = nil;
static void PPSpaceOrderLog(NSString *entry) {
    @synchronized([PPFeedAPI class]) {
        if (gPPSpaceOrderLog == nil) gPPSpaceOrderLog = [[NSMutableArray alloc] init];
        [gPPSpaceOrderLog addObject:entry];
    }
}
#endif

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

@interface PPFeedHotWord ()
@property (nonatomic, assign, readwrite) NSInteger rank;
@property (nonatomic, copy, readwrite) NSString *keyword;
@property (nonatomic, copy, readwrite) NSString *showName;
@property (nonatomic, copy, readwrite) NSString *tagText;
@property (nonatomic, assign, readwrite) BOOL isTop;
@end
@implementation PPFeedHotWord
@end

@interface PPFeedDiscoverWord ()
@property (nonatomic, copy, readwrite) NSString *keyword;
@property (nonatomic, copy, readwrite) NSString *showName;
@property (nonatomic, copy, readwrite) NSString *reasonText;
@end
@implementation PPFeedDiscoverWord
@end

@interface PPWeeklySeriesItem ()
@property (nonatomic, assign, readwrite) NSInteger number;
@property (nonatomic, copy, readwrite) NSString *name;
@property (nonatomic, copy, readwrite) NSString *subject;
@end
@implementation PPWeeklySeriesItem
@end

@interface PPSpaceSeasonItem ()
@property (nonatomic, assign, readwrite) long long itemId;
@property (nonatomic, assign, readwrite) long long mid;
@property (nonatomic, assign, readwrite) BOOL isSeason;
@property (nonatomic, copy, readwrite) NSString *title;
@property (nonatomic, copy, readwrite) NSString *cover;
@property (nonatomic, assign, readwrite) NSInteger total;
@end
@implementation PPSpaceSeasonItem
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

- (NSArray *)weeklySeriesListWithError:(NSError **)error {
    static NSArray *cachedSeries = nil;
    @synchronized([PPFeedAPI class]) {
        if ([cachedSeries count] > 0) return cachedSeries;
    }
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
    NSArray *rawSeries = ([data isKindOfClass:[NSDictionary class]]) ? [data objectForKey:@"list"] : nil;
    NSMutableArray *items = [NSMutableArray array];
    if ([rawSeries isKindOfClass:[NSArray class]]) {
        for (id raw in rawSeries) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            NSInteger number = (NSInteger)PPFeedLongLong([raw objectForKey:@"number"]);
            if (number <= 0) continue;
            PPWeeklySeriesItem *item = [[PPWeeklySeriesItem alloc] init];
            item.number = number;
            item.name = PPFeedString([raw objectForKey:@"name"]) ?: [NSString stringWithFormat:@"第%ld期", (long)number];
            item.subject = PPFeedString([raw objectForKey:@"subject"]) ?: @"";
            [items addObject:item];
        }
    }
    if ([items count] > 0) {
        NSArray *copy = [items copy];
        @synchronized([PPFeedAPI class]) { cachedSeries = copy; }
        return copy;
    }
    if (error != NULL) *error = requestError ?: signError;
    return @[];
}

- (PPFeedPageResult *)weeklyEpisodeWithNumber:(NSInteger)number error:(NSError **)error {
    if (number <= 0) {
        PPFeedPageResult *failed = [[PPFeedPageResult alloc] init];
        failed.apiCode = -1;
        failed.message = @"每周必看期号不可用";
        failed.items = @[];
        return failed;
    }
    NSError *signError = nil;
    NSDictionary *oneParams = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{@"number": @(number), @"web_location": @333.934} error:&signError];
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
    if (oneError != nil || signError != nil) result.apiCode = -1;
    if (error != NULL) *error = oneError ?: signError;
    return result;
}

- (PPFeedPageResult *)weeklyWithError:(NSError **)error {
    NSArray *series = [self weeklySeriesListWithError:error];
    if ([series count] == 0) {
        PPFeedPageResult *failed = [[PPFeedPageResult alloc] init];
        failed.apiCode = -1;
        failed.message = @"每周必看期号不可用";
        failed.items = @[];
        return failed;
    }
    PPWeeklySeriesItem *latest = [series objectAtIndex:0];
    return [self weeklyEpisodeWithNumber:latest.number error:error];
}

- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page error:(NSError **)error {
    return [self spaceVideosWithMid:mid page:page order:@"pubdate" keyword:@"" error:error];
}

- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page order:(NSString *)order error:(NSError **)error {
    return [self spaceVideosWithMid:mid page:page order:order keyword:@"" error:error];
}

// v1.2.1: bilibili space archive listing with explicit sort order & optional keyword:
// `/x/space/wbi/arc/search` WBI-signed, order=pubdate (最新发布) or click (最多播放).
- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page order:(NSString *)order keyword:(NSString *)keyword error:(NSError **)error {
    NSString *useOrder = ([order isEqualToString:@"click"] || [order isEqualToString:@"stow"]) ? order : @"pubdate";
    NSString *useKeyword = keyword ?: @"";
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{
        @"mid": @(mid), @"ps": @30, @"tid": @0, @"pn": @(page), @"keyword": useKeyword,
        @"order": useOrder, @"platform": @"web", @"web_location": @333.1387,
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
#ifdef ENABLE_AUTOTEST
    {
        NSString *entry = [NSString stringWithFormat:@"%@:%ld:%ld:%ld", useOrder, (long)page, (long)result.apiCode, (long)[result.items count]];
        PPSpaceOrderLog(entry);
        PPATLogAppend([NSString stringWithFormat:@"[%.3f] SPACE_REQUEST mid=%lld order=%@ pn=%ld code=%ld count=%lu http=%ld\n", [[NSDate date] timeIntervalSince1970], mid, useOrder, (long)page, (long)result.apiCode, (unsigned long)[result.items count], (long)status]);
    }
#endif
    return result;
}

- (PPFeedVideoItem *)topVideoForMid:(long long)mid error:(NSError **)error {
    if (mid <= 0) return nil;
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/space/top/arc"];
    NSString *referer = [NSString stringWithFormat:@"https://space.bilibili.com/%lld", mid];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                       parameters:@{@"vmid": @(mid)}
                                                             kind:PPNetworkRequestKindWeb
                                                     extraHeaders:@{@"Referer": referer}
                                                          timeout:12.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = requestError;
        return nil;
    }
    if (PPFeedInteger([json objectForKey:@"code"]) != 0) return nil;
    NSDictionary *data = [json objectForKey:@"data"];
    if (![data isKindOfClass:[NSDictionary class]]) return nil;
    NSString *bvid = PPFeedString([data objectForKey:@"bvid"]);
    if ([bvid length] == 0) return nil;
    return [[PPFeedVideoItem alloc] initWithDictionary:data searchShape:NO];
}

- (NSArray *)spaceSeasonsSeriesWithMid:(long long)mid page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error {
    if (hasMore != NULL) *hasMore = NO;
    if (mid <= 0) return @[];
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/polymer/web-space/seasons_series_list"];
    NSString *referer = [NSString stringWithFormat:@"https://space.bilibili.com/%lld/channel/collectiondetail", mid];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                       parameters:@{@"mid": @(mid), @"page_num": @(MAX(1, page)), @"page_size": @10}
                                                             kind:PPNetworkRequestKindWeb
                                                     extraHeaders:@{@"Referer": referer}
                                                          timeout:15.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = requestError;
        return @[];
    }
    if (PPFeedInteger([json objectForKey:@"code"]) != 0) return @[];
    NSDictionary *data = [json objectForKey:@"data"];
    NSDictionary *itemsLists = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"items_lists"] : nil;
    if (![itemsLists isKindOfClass:[NSDictionary class]]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    NSArray *seasons = [itemsLists objectForKey:@"seasons_list"];
    if ([seasons isKindOfClass:[NSArray class]]) {
        for (id raw in seasons) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *meta = [raw objectForKey:@"meta"];
            if (![meta isKindOfClass:[NSDictionary class]]) continue;
            long long sid = PPFeedLongLong([meta objectForKey:@"season_id"]);
            if (sid <= 0) continue;
            PPSpaceSeasonItem *item = [[PPSpaceSeasonItem alloc] init];
            item.itemId = sid;
            item.mid = PPFeedLongLong([meta objectForKey:@"mid"]) ?: mid;
            item.isSeason = YES;
            item.title = PPFeedString([meta objectForKey:@"name"]) ?: @"";
            item.cover = PPFeedString([meta objectForKey:@"cover"]) ?: @"";
            item.total = (NSInteger)PPFeedLongLong([meta objectForKey:@"total"]);
            [result addObject:item];
        }
    }
    NSArray *series = [itemsLists objectForKey:@"series_list"];
    if ([series isKindOfClass:[NSArray class]]) {
        for (id raw in series) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *meta = [raw objectForKey:@"meta"];
            if (![meta isKindOfClass:[NSDictionary class]]) continue;
            long long sid = PPFeedLongLong([meta objectForKey:@"series_id"]);
            if (sid <= 0) continue;
            PPSpaceSeasonItem *item = [[PPSpaceSeasonItem alloc] init];
            item.itemId = sid;
            item.mid = PPFeedLongLong([meta objectForKey:@"mid"]) ?: mid;
            item.isSeason = NO;
            item.title = PPFeedString([meta objectForKey:@"name"]) ?: @"";
            item.cover = PPFeedString([meta objectForKey:@"cover"]) ?: @"";
            if ([item.cover length] == 0) {
                NSArray *archives = [raw objectForKey:@"archives"];
                if ([archives isKindOfClass:[NSArray class]] && [archives count] > 0 && [[archives objectAtIndex:0] isKindOfClass:[NSDictionary class]]) {
                    item.cover = PPFeedString([[archives objectAtIndex:0] objectForKey:@"pic"]) ?: @"";
                }
            }
            item.total = (NSInteger)PPFeedLongLong([meta objectForKey:@"total"]);
            [result addObject:item];
        }
    }
    NSDictionary *pageInfo = [itemsLists objectForKey:@"page"];
    if (hasMore != NULL && [pageInfo isKindOfClass:[NSDictionary class]]) {
        NSInteger totalCount = (NSInteger)PPFeedLongLong([pageInfo objectForKey:@"total"]);
        NSInteger pageNum = (NSInteger)PPFeedLongLong([pageInfo objectForKey:@"page_num"]);
        NSInteger pageSize = (NSInteger)PPFeedLongLong([pageInfo objectForKey:@"page_size"]);
        *hasMore = (pageNum * pageSize < totalCount && [result count] > 0);
    }
    return result;
}

- (PPFeedPageResult *)spaceCollectionVideosWithMid:(long long)mid itemId:(long long)itemId isSeason:(BOOL)isSeason page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error {
    if (hasMore != NULL) *hasMore = NO;
    NSString *path = isSeason ? @"/x/polymer/web-space/seasons_archives_list" : @"/x/series/archives";
    NSString *url = [PPAPIBaseURL stringByAppendingString:path];
    NSString *referer = [NSString stringWithFormat:@"https://space.bilibili.com/%lld", mid];
    NSDictionary *params = isSeason
        ? @{@"mid": @(mid), @"season_id": @(itemId), @"sort_reverse": @"false", @"page_size": @30, @"page_num": @(MAX(1, page))}
        : @{@"mid": @(mid), @"series_id": @(itemId), @"only_normal": @"true", @"sort": @"desc", @"ps": @30, @"pn": @(MAX(1, page))};
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                       parameters:params
                                                             kind:PPNetworkRequestKindWeb
                                                     extraHeaders:@{@"Referer": referer}
                                                          timeout:20.0
                                                       statusCode:&status
                                                            error:&requestError];
    NSDictionary *data = [json isKindOfClass:[NSDictionary class]] ? [json objectForKey:@"data"] : nil;
    NSArray *rawItems = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"archives"] : nil;
    PPFeedPageResult *result = [self pageResultWithJSON:json status:status rawItems:rawItems searchShape:NO];
    if (requestError != nil) result.apiCode = -1;
    if (error != NULL) *error = requestError;
    NSDictionary *pageInfo = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"page"] : nil;
    if (hasMore != NULL && [pageInfo isKindOfClass:[NSDictionary class]]) {
        NSInteger totalCount = (NSInteger)PPFeedLongLong([pageInfo objectForKey:@"total"]);
        NSInteger size = (NSInteger)PPFeedLongLong([pageInfo objectForKey:@"page_size"]);
        if (size <= 0) size = (NSInteger)PPFeedLongLong([pageInfo objectForKey:@"size"]);
        if (size <= 0) size = 30;
        *hasMore = (MAX(1, page) * size < totalCount && [result.items count] > 0);
    }
    return result;
}

#ifdef ENABLE_AUTOTEST
+ (NSArray *)ppAutotestSpaceOrderLog {
    @synchronized([PPFeedAPI class]) {
        return gPPSpaceOrderLog != nil ? [gPPSpaceOrderLog copy] : @[];
    }
}
+ (void)ppAutotestResetSpaceOrderLog {
    @synchronized([PPFeedAPI class]) {
        [gPPSpaceOrderLog removeAllObjects];
    }
}
#endif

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

static NSDictionary *PPFeedFetchDefaultWordInfo(NSError **error) {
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
    return data;
}

// Display hint ("大家都在搜：<show_name>"): prefers show_name.
- (NSString *)defaultSearchKeywordWithError:(NSError **)error {
    NSDictionary *data = PPFeedFetchDefaultWordInfo(error);
    for (NSString *key in @[@"show_name", @"name", @"word", @"keyword"]) {
        NSString *value = PPFeedString([data objectForKey:key]);
        if ([value length] > 0) return value;
    }
    return nil;
}

// v1.2.1: the real keyword to submit when the search box is empty. Prefers
// `name` (the canonical keyword), `show_name` as a fallback.
- (NSString *)defaultSearchQueryKeywordWithError:(NSError **)error {
    NSDictionary *data = PPFeedFetchDefaultWordInfo(error);
    for (NSString *key in @[@"name", @"show_name", @"word", @"keyword"]) {
        NSString *value = PPFeedString([data objectForKey:key]);
        if ([value length] > 0) return value;
    }
    return nil;
}

#pragma mark - v1.2.1 hot-search ranking / search discovery


// v1.2.1: GET https://api.bilibili.com/x/v2/search/trending/ranking?limit=N
// response { code, data: { list: [{position, keyword, show_name, icon, recommend_reason, ...}],
//                          top_list: [...] } }  (same endpoint the original PiliPlus
// SearchHttp.searchTrending uses; limit=10 for the search landing page and
// limit=50 + top_list for the full "热搜榜单" page).
- (NSArray *)hotSearchWordsWithLimit:(NSInteger)limit includeTop:(BOOL)includeTop error:(NSError **)error {
    NSInteger lim = limit > 0 ? limit : 50;
    if (lim > 50) lim = 50;
    NSString *url = [NSString stringWithFormat:@"https://api.bilibili.com/x/v2/search/trending/ranking?limit=%ld", (long)lim];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:nil
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:@{@"Referer": @"https://www.bilibili.com/"}
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    if (error != NULL) *error = requestError;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) return @[];
    NSDictionary *root = (NSDictionary *)json;
    if (PPFeedInteger([root objectForKey:@"code"]) != 0) return @[];
    id data = [root objectForKey:@"data"];
    if (![data isKindOfClass:[NSDictionary class]]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    NSArray *topList = includeTop ? [data objectForKey:@"top_list"] : nil;
    NSArray *list = [data objectForKey:@"list"];
    for (NSArray *batch in @[[topList isKindOfClass:[NSArray class]] ? topList : @[], [list isKindOfClass:[NSArray class]] ? list : @[]]) {
        BOOL isTopBatch = (batch == topList);
        for (id raw in batch) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            NSDictionary *item = (NSDictionary *)raw;
            NSString *keyword = PPFeedString([item objectForKey:@"keyword"]);
            if ([keyword length] == 0) keyword = PPFeedString([item objectForKey:@"show_name"]);
            if ([keyword length] == 0 || [seen containsObject:keyword]) continue;
            [seen addObject:keyword];
            PPFeedHotWord *word = [[PPFeedHotWord alloc] init];
            NSString *showName = PPFeedString([item objectForKey:@"show_name"]);
            word.keyword = keyword;
            word.showName = [showName length] > 0 ? showName : keyword;
            id reason = [item objectForKey:@"recommend_reason"];
            NSString *tag = [reason isKindOfClass:[NSString class]] ? [(NSString *)reason stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
            NSString *icon = PPFeedString([item objectForKey:@"icon"]);
            if ([tag length] == 0 && [icon length] > 0) tag = @"热";
            word.tagText = tag;
            word.isTop = isTopBatch;
            [result addObject:word];
        }
    }
    NSInteger rank = 1;
    for (PPFeedHotWord *word in result) word.rank = rank++;
    // Fallback for the landing page list only: if the trending-ranking endpoint
    // fails, reuse the classic hotword feed so the search home still has words.
    if ([result count] == 0 && !includeTop) {
        NSError *legacyError = nil;
        NSArray *legacy = [self hotWordsWithError:&legacyError];
        NSInteger legacyRank = 1;
        for (NSString *word in legacy) {
            if (![word isKindOfClass:[NSString class]] || [word length] == 0) continue;
            PPFeedHotWord *item = [[PPFeedHotWord alloc] init];
            item.keyword = word;
            item.showName = word;
            item.tagText = @"";
            item.isTop = NO;
            item.rank = legacyRank++;
            [result addObject:item];
        }
        if (error != NULL && [result count] > 0) *error = nil;
    }
    return [result copy];
}

// v1.2.1: search discovery. Same endpoint the original PiliPlus calls
// ("searchRecommend" => https://app.bilibili.com/x/v2/search/recommend with
// the android app parameters); response data.list[].keyword / show_name / title.
- (NSArray *)discoverWordsWithError:(NSError **)error {
    NSString *url = @"https://app.bilibili.com/x/v2/search/recommend?build=8430300&channel=master&version=8.43.0&c_locale=zh_CN&mobi_app=android&platform=android&s_locale=zh_CN&from=2";
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:nil
                                                              kind:PPNetworkRequestKindApp
                                                      extraHeaders:@{@"Referer": @"https://www.bilibili.com/"}
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    if (error != NULL) *error = requestError;
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) return @[];
    NSDictionary *root = (NSDictionary *)json;
    if (PPFeedInteger([root objectForKey:@"code"]) != 0) return @[];
    NSDictionary *data = [root objectForKey:@"data"];
    if (![data isKindOfClass:[NSDictionary class]]) return @[];
    NSArray *list = [data objectForKey:@"list"];
    if (![list isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *result = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (id raw in list) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *item = (NSDictionary *)raw;
        NSString *keyword = PPFeedString([item objectForKey:@"keyword"]);
        if ([keyword length] == 0) keyword = PPFeedString([item objectForKey:@"show_name"]);
        if ([keyword length] == 0) keyword = PPFeedString([item objectForKey:@"title"]);
        if ([keyword length] == 0 || [seen containsObject:keyword]) continue;
        [seen addObject:keyword];
        PPFeedDiscoverWord *word = [[PPFeedDiscoverWord alloc] init];
        NSString *showName = PPFeedString([item objectForKey:@"show_name"]);
        if ([showName length] == 0) showName = PPFeedString([item objectForKey:@"title"]);
        word.keyword = keyword;
        word.showName = [showName length] > 0 ? showName : keyword;
        id reason = [item objectForKey:@"reason"];
        if (![reason isKindOfClass:[NSString class]]) reason = [item objectForKey:@"recommend_reason"];
        word.reasonText = [reason isKindOfClass:[NSString class]] ? reason : @"";
        [result addObject:word];
    }
    return [result copy];
}
@end
