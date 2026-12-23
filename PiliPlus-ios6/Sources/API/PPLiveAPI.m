#import "PPLiveAPI.h"
#import "PPNetworkClient.h"
#import "PPAppSigner.h"
#import "PPAPIConstants.h"
#import "LegacyNetworkKit.h"
#import "PPCookieStore.h"

static NSString * const kPPLiveAppUA = @"Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/ios6helper mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/6.1.3 network/2";
static NSString * const kPPLiveReferer = @"https://live.bilibili.com/";

static id PPLiveDict(id value) {
    return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}

static NSArray *PPLiveArray(id value) {
    return [value isKindOfClass:[NSArray class]] ? value : nil;
}

static NSString *PPLiveString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return @"";
}

static long long PPLiveInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}

@implementation PPLiveRoomItem
@end

@implementation PPLiveTagItem
@end

@implementation PPLiveAreaGroup
@end

@implementation PPLiveSortTag
@end

@implementation PPLiveSecondPage
@end

@implementation PPLiveStreamEndpoint
@end

@implementation PPLivePlayInfo
- (PPLiveStreamEndpoint *)endpointWithProtocol:(NSString *)protocolName format:(NSString *)formatName codec:(NSString *)codecName {
    for (id raw in self.streams) {
        if (![raw isKindOfClass:[PPLiveStreamEndpoint class]]) continue;
        PPLiveStreamEndpoint *e = (PPLiveStreamEndpoint *)raw;
        if ([e.protocolName isEqualToString:protocolName] && [e.formatName isEqualToString:formatName] && [e.codecName isEqualToString:codecName]) return e;
    }
    return nil;
}

- (NSArray *)availableQNForProtocol:(NSString *)protocolName format:(NSString *)formatName codec:(NSString *)codecName {
    PPLiveStreamEndpoint *e = [self endpointWithProtocol:protocolName format:formatName codec:codecName];
    return e != nil ? (e.acceptQN ?: @[]) : @[];
}
@end

@implementation PPLiveAPI

+ (instancetype)sharedAPI {
    static PPLiveAPI *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPLiveAPI alloc] init];
    }
    return shared;
}

- (PPLiveRoomItem *)roomFromSmallCard:(NSDictionary *)small {
    if (small == nil) return nil;
    long long rid = PPLiveInteger([small objectForKey:@"id"]);
    if (rid <= 0) rid = PPLiveInteger([small objectForKey:@"roomid"]);
    if (rid <= 0) return nil;
    PPLiveRoomItem *item = [[PPLiveRoomItem alloc] init];
    item.roomId = rid;
    NSString *title = PPLiveString([small objectForKey:@"title"]);
    item.title = [title length] > 0 ? title : @"直播间";
    item.uname = PPLiveString([small objectForKey:@"uname"]);
    item.cover = PPLiveString([small objectForKey:@"cover"]);
    if ([item.cover length] == 0) item.cover = PPLiveString([small objectForKey:@"user_cover"]);
    if ([item.cover length] == 0) item.cover = PPLiveString([small objectForKey:@"system_cover"]);
    item.face = PPLiveString([small objectForKey:@"face"]);
    item.areaName = PPLiveString([small objectForKey:@"area_name"]);
    if ([item.areaName length] == 0) item.areaName = PPLiveString([small objectForKey:@"areaName"]);
    item.parentAreaName = PPLiveString([small objectForKey:@"parent_area_name"]);
    if ([item.parentAreaName length] == 0) item.parentAreaName = PPLiveString([small objectForKey:@"parentAreaName"]);
    if ([item.parentAreaName length] == 0) item.parentAreaName = item.areaName;
    item.online = PPLiveInteger([small objectForKey:@"online"]);
    item.areaId = (NSInteger)PPLiveInteger([small objectForKey:@"area_id"]);
    item.parentAreaId = (NSInteger)PPLiveInteger([small objectForKey:@"parent_area_id"]);
    item.currentQN = (NSInteger)PPLiveInteger([small objectForKey:@"current_qn"]);
    item.liveStatus = 1;
    NSArray *aq = PPLiveArray([small objectForKey:@"accept_quality"]);
    item.acceptQuality = aq ?: @[];
    item.link = PPLiveString([small objectForKey:@"link"]);
    return item;
}

- (NSArray *)roomsFromFeedJSON:(NSDictionary *)root hasMore:(BOOL *)hasMore {
    NSMutableArray *rooms = [NSMutableArray array];
    NSDictionary *data = PPLiveDict([root objectForKey:@"data"]);
    if (data == nil) return rooms;
    for (id rawCard in (PPLiveArray([data objectForKey:@"card_list"]) ?: @[])) {
        NSDictionary *card = PPLiveDict(rawCard);
        if (card == nil) continue;
        NSDictionary *cd = PPLiveDict([card objectForKey:@"card_data"]);
        if (cd == nil) continue;
        NSDictionary *small = PPLiveDict([cd objectForKey:@"small_card_v1"]);
        if (small == nil) small = PPLiveDict([cd objectForKey:@"big_card_v1"]);
        if (small == nil) small = PPLiveDict([cd objectForKey:@"mid_card_v1"]);
        if (small == nil && [cd objectForKey:@"id"] != nil) small = cd;
        PPLiveRoomItem *item = [self roomFromSmallCard:small];
        if (item != nil) [rooms addObject:item];
    }
    if (hasMore != NULL) *hasMore = PPLiveInteger([data objectForKey:@"has_more"]) != 0;
    return rooms;
}

- (NSArray *)fallbackRecommendRoomsWithError:(NSError **)error {
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/room/v1/room/get_user_recommend"];
    NSInteger status = -1;
    NSError *requestError = nil;
    NSDictionary *headers = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": kPPLiveReferer};
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:@{@"page": @1, @"page_size": @30}
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:headers
                                                           timeout:15.0
                                                        statusCode:&status
                                                             error:&requestError];
    NSMutableArray *rooms = [NSMutableArray array];
    if ([json isKindOfClass:[NSDictionary class]] && PPLiveInteger([json objectForKey:@"code"]) == 0) {
        NSArray *list = PPLiveArray([json objectForKey:@"data"]);
        for (id raw in (list ?: @[])) {
            NSDictionary *d = PPLiveDict(raw);
            if (d == nil) continue;
            PPLiveRoomItem *item = [[PPLiveRoomItem alloc] init];
            item.roomId = PPLiveInteger([d objectForKey:@"roomid"]);
            if (item.roomId <= 0) continue;
            NSString *title = PPLiveString([d objectForKey:@"title"]);
            item.title = [title length] > 0 ? title : @"直播间";
            item.uname = PPLiveString([d objectForKey:@"uname"]);
            NSString *cover = PPLiveString([d objectForKey:@"user_cover"]);
            if ([cover length] == 0) cover = PPLiveString([d objectForKey:@"system_cover"]);
            item.cover = cover;
            item.face = PPLiveString([d objectForKey:@"face"]);
            item.areaName = PPLiveString([d objectForKey:@"areaName"]);
            item.parentAreaName = item.areaName;
            item.online = PPLiveInteger([d objectForKey:@"online"]);
            item.areaId = (NSInteger)PPLiveInteger([d objectForKey:@"area"]);
            item.acceptQuality = @[];
            item.link = PPLiveString([d objectForKey:@"link"]);
            item.liveStatus = 1;
            [rooms addObject:item];
        }
    }
    if (error != NULL) *error = requestError;
    return rooms;
}

- (NSArray *)followedLiveRoomsPage:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error {
    if (hasMore != NULL) *hasMore = NO;
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/web-ucenter/user/following"];
    NSInteger usePage = MAX(1, page);
    NSDictionary *params = @{
        @"page": @(usePage),
        @"page_size": @9,
        @"ignoreRecord": @1,
        @"hit_ab": @"true"
    };
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:@{@"Referer": kPPLiveReferer}
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = requestError;
        return @[];
    }
    NSInteger code = (NSInteger)PPLiveInteger([json objectForKey:@"code"]);
    if (code != 0) {
        if (error != NULL) {
            NSString *msg = PPLiveString([json objectForKey:@"message"]) ?: @"获取关注直播失败";
            *error = [NSError errorWithDomain:@"com.piliplus.ios6.live"
                                         code:code
                                     userInfo:@{NSLocalizedDescriptionKey: msg}];
        }
        return @[];
    }
    NSDictionary *data = PPLiveDict([json objectForKey:@"data"]);
    NSArray *rawList = PPLiveArray([data objectForKey:@"list"]);
    NSMutableArray *rooms = [NSMutableArray array];
    for (id raw in (rawList ?: @[])) {
        NSDictionary *d = PPLiveDict(raw);
        if (d == nil) continue;
        NSInteger liveStatus = (NSInteger)PPLiveInteger([d objectForKey:@"live_status"]);
        if (liveStatus != 1) continue;
        long long roomId = PPLiveInteger([d objectForKey:@"roomid"]);
        if (roomId <= 0) roomId = PPLiveInteger([d objectForKey:@"room_id"]);
        if (roomId <= 0) continue;
        PPLiveRoomItem *item = [[PPLiveRoomItem alloc] init];
        item.roomId = roomId;
        item.title = PPLiveString([d objectForKey:@"title"]) ?: @"";
        item.uname = PPLiveString([d objectForKey:@"uname"]) ?: @"";
        item.cover = PPLiveString([d objectForKey:@"room_cover"]);
        if ([item.cover length] == 0) item.cover = PPLiveString([d objectForKey:@"pic"]) ?: @"";
        item.face = PPLiveString([d objectForKey:@"face"]) ?: @"";
        item.areaName = PPLiveString([d objectForKey:@"area_name_v2"]);
        if ([item.areaName length] == 0) item.areaName = PPLiveString([d objectForKey:@"area_name"]) ?: @"";
        item.online = PPLiveInteger([d objectForKey:@"online"]);
        item.liveStatus = 1;
        [rooms addObject:item];
    }
    NSInteger totalPage = (NSInteger)PPLiveInteger([data objectForKey:@"totalPage"]);
    if (totalPage <= 0) totalPage = (NSInteger)PPLiveInteger([data objectForKey:@"total_page"]);
    if (hasMore != NULL) {
        if (totalPage > 0) *hasMore = (usePage < totalPage);
        else *hasMore = ([rawList count] >= 9);
    }
    if (error != NULL) *error = nil;
    return rooms;
}

#pragma mark - Home tags / areas / category lists (v1.4.0)

// The original app sends this header set for the app-signed live APIs. Without
// buvid/fp/session_id the second/getList endpoint answers -352 (risk control).
static NSDictionary *PPLiveAppHeaders(NSString *appKey) {
    static NSString *const kFP = @"1111111111111111111111111111111111111111111111111111111111111111";
    NSString *buvid = [[PPCookieStore sharedStore] valueForKey:PPCookieKeyBuvid3];
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    headers[@"User-Agent"] = kPPLiveAppUA;
    headers[@"Referer"] = kPPLiveReferer;
    headers[@"app-key"] = appKey ?: @"android";
    headers[@"env"] = @"prod";
    headers[@"fp_local"] = kFP;
    headers[@"fp_remote"] = kFP;
    headers[@"session_id"] = @"11111111";
    headers[@"x-bili-trace-id"] = @"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa:aaaaaaaaaaaaaaaa:0:0";
    if ([buvid length] > 0) headers[@"buvid"] = buvid;
    return headers;
}

static NSString *const kPPLiveStatistics = @"{\"appId\":1,\"platform\":1,\"version\":\"8.43.0\",\"abtest\":\"\",\"pool\":\"\",\"grid\":\"\",\"extra\":\"\"}";

// Built-in default tag set copied from the original app's kAreaEntrance. The
// server only ships area_entrance_v3 to sessions that carry a full app header
// set, so this is the normal path for anonymous devices.
static NSArray *PPLiveFallbackTagTriples(void) {
    return @[
        @[@0,      @0,   @"人气"],
        @[@0,      @9,   @"虚拟主播"],
        @[@0,      @14,  @"聊天室"],
        @[@145,    @1,   @"颜值"],
        @[@0,      @1,   @"娱乐"],
        @[@86,     @2,   @"英雄联盟"],
        @[@35,     @3,   @"王者荣耀"],
        @[@0,      @5,   @"电台"],
        @[@89,     @2,   @"CS2"],
        @[@0,      @15,  @"互动玩法"],
        @[@0,      @6,   @"单机游戏"],
        @[@21,     @1,   @"视频唱见"],
        @[@301000, @301, @"帮我玩"],
        @[@1013,   @1,   @"团播"],
    ];
}

- (NSArray *)defaultTagsWithError:(NSError **)error {
    NSDictionary *raw = @{
        @"channel": @"master", @"actionKey": @"appkey", @"build": @"8430300", @"version": @"8.43.0",
        @"c_locale": @"zh_CN", @"device": @"android", @"device_name": @"android", @"device_type": @"0",
        @"fnval": @"912", @"disable_rcmd": @"0", @"https_url_req": @"1", @"mobi_app": @"android",
        @"module_select": @"1", @"network": @"wifi", @"page": @1, @"platform": @"android",
        @"s_locale": @"zh_CN", @"scale": @"2", @"statistics": kPPLiveStatistics
    };
    NSDictionary *params = [[PPAppSigner sharedSigner] signedParametersForParameters:raw];
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/app-interface/v2/index/feed"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindApp
                                                      extraHeaders:PPLiveAppHeaders(@"android")
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    NSMutableArray *tags = [NSMutableArray array];
    if ([json isKindOfClass:[NSDictionary class]] && PPLiveInteger([json objectForKey:@"code"]) == 0) {
        NSDictionary *data = PPLiveDict([json objectForKey:@"data"]);
        for (id rawCard in (PPLiveArray([data objectForKey:@"card_list"]) ?: @[])) {
            NSDictionary *card = PPLiveDict(rawCard);
            if (![[card objectForKey:@"card_type"] isKindOfClass:[NSString class]]) continue;
            if (![[card objectForKey:@"card_type"] isEqualToString:@"area_entrance_v3"]) continue;
            NSDictionary *entrance = PPLiveDict([PPLiveDict([card objectForKey:@"card_data"]) objectForKey:@"area_entrance_v3"]);
            for (id rawTag in (PPLiveArray([entrance objectForKey:@"list"]) ?: @[])) {
                NSDictionary *t = PPLiveDict(rawTag);
                if (t == nil) continue;
                NSString *title = PPLiveString([t objectForKey:@"title"]);
                if ([title length] == 0) continue;
                PPLiveTagItem *tag = [[PPLiveTagItem alloc] init];
                tag.title = title;
                tag.areaId = (NSInteger)PPLiveInteger([t objectForKey:@"area_v2_id"]);
                tag.parentAreaId = (NSInteger)PPLiveInteger([t objectForKey:@"area_v2_parent_id"]);
                [tags addObject:tag];
            }
        }
    }
    if ([tags count] > 0) {
        if (error != NULL) *error = nil;
        return tags;
    }
    for (NSArray *triple in PPLiveFallbackTagTriples()) {
        PPLiveTagItem *tag = [[PPLiveTagItem alloc] init];
        tag.areaId = [[triple objectAtIndex:0] integerValue];
        tag.parentAreaId = [[triple objectAtIndex:1] integerValue];
        tag.title = [triple objectAtIndex:2];
        [tags addObject:tag];
    }
    if (error != NULL) *error = requestError;
    return tags;
}

- (NSArray *)resolvedDefaultTagsWithError:(NSError **)error {
    NSArray *tags = [self defaultTagsWithError:error];
    BOOL needsResolve = NO;
    for (PPLiveTagItem *tag in tags) {
        if (tag.areaId <= 0 && tag.parentAreaId <= 0) needsResolve = YES;
        if (tag.areaId > 0 && tag.parentAreaId <= 0) needsResolve = YES;
    }
    if (!needsResolve) return tags;
    NSArray *groups = [self areaGroupsWithError:NULL];
    if ([groups count] == 0) return tags;
    NSMutableDictionary *byName = [NSMutableDictionary dictionary];
    NSMutableDictionary *parentById = [NSMutableDictionary dictionary];
    for (PPLiveAreaGroup *group in groups) {
        for (PPLiveTagItem *sub in (group.tags ?: @[])) {
            if ([sub.title length] > 0 && [byName objectForKey:sub.title] == nil) [byName setObject:sub forKey:sub.title];
            if (sub.areaId > 0) [parentById setObject:@(sub.parentAreaId) forKey:@(sub.areaId)];
        }
    }
    NSMutableArray *resolved = [NSMutableArray arrayWithCapacity:[tags count]];
    for (PPLiveTagItem *tag in tags) {
        PPLiveTagItem *out = [[PPLiveTagItem alloc] init];
        out.title = tag.title;
        out.areaId = tag.areaId;
        out.parentAreaId = tag.parentAreaId;
        if (out.areaId <= 0 && out.parentAreaId <= 0) {
            PPLiveTagItem *found = [byName objectForKey:tag.title ?: @""];
            if (found != nil) {
                out.areaId = found.areaId;
                out.parentAreaId = found.parentAreaId;
            }
        } else if (out.areaId > 0 && out.parentAreaId <= 0) {
            NSNumber *parent = [parentById objectForKey:@(out.areaId)];
            if (parent != nil) out.parentAreaId = [parent integerValue];
        }
        [resolved addObject:out];
    }
    return resolved;
}

- (NSArray *)areaGroupsWithError:(NSError **)error {
    NSDictionary *raw = @{
        @"channel": @"master", @"actionKey": @"appkey", @"build": @"8430300", @"version": @"8.43.0",
        @"c_locale": @"zh_CN", @"device": @"android", @"disable_rcmd": @"0", @"mobi_app": @"android",
        @"platform": @"android", @"s_locale": @"zh_CN", @"statistics": kPPLiveStatistics
    };
    NSDictionary *params = [[PPAppSigner sharedSigner] signedParametersForParameters:raw];
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/app-interface/v2/index/getAreaList"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindApp
                                                      extraHeaders:PPLiveAppHeaders(@"android")
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    NSMutableArray *groups = [NSMutableArray array];
    if ([json isKindOfClass:[NSDictionary class]] && PPLiveInteger([json objectForKey:@"code"]) == 0) {
        NSDictionary *data = PPLiveDict([json objectForKey:@"data"]);
        for (id rawGroup in (PPLiveArray([data objectForKey:@"list"]) ?: @[])) {
            NSDictionary *g = PPLiveDict(rawGroup);
            if (g == nil) continue;
            PPLiveAreaGroup *group = [[PPLiveAreaGroup alloc] init];
            group.parentId = (NSInteger)PPLiveInteger([g objectForKey:@"id"]);
            group.name = PPLiveString([g objectForKey:@"name"]);
            NSMutableArray *tags = [NSMutableArray array];
            for (id rawTag in (PPLiveArray([g objectForKey:@"area_list"]) ?: @[])) {
                NSDictionary *t = PPLiveDict(rawTag);
                if (t == nil) continue;
                NSString *title = PPLiveString([t objectForKey:@"name"]);
                if ([title length] == 0) continue;
                PPLiveTagItem *tag = [[PPLiveTagItem alloc] init];
                tag.title = title;
                tag.areaId = (NSInteger)PPLiveInteger([t objectForKey:@"id"]);
                // Entries under the "推荐" group carry their real parent in the
                // per-item parent_id, so never use the group id for them.
                tag.parentAreaId = (NSInteger)PPLiveInteger([t objectForKey:@"parent_id"]);
                if (tag.parentAreaId <= 0) tag.parentAreaId = group.parentId;
                tag.pic = PPLiveString([t objectForKey:@"pic"]);
                [tags addObject:tag];
            }
            group.tags = tags;
            if ([tags count] > 0) [groups addObject:group];
        }
    }
    if (error != NULL) *error = requestError;
    return groups;
}

- (NSArray *)tagsForParentArea:(NSInteger)parentAreaId error:(NSError **)error {
    if (parentAreaId <= 0) return @[];
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/room/v1/Area/getList"];
    NSInteger status = -1;
    NSError *requestError = nil;
    NSDictionary *headers = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": kPPLiveReferer};
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:@{@"parent_id": @(parentAreaId), @"need_entrance": @1, @"source_id": @2}
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:headers
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    NSMutableArray *tags = [NSMutableArray array];
    if ([json isKindOfClass:[NSDictionary class]] && PPLiveInteger([json objectForKey:@"code"]) == 0) {
        for (id rawTag in (PPLiveArray([json objectForKey:@"data"]) ?: @[])) {
            NSDictionary *t = PPLiveDict(rawTag);
            if (t == nil) continue;
            NSString *title = PPLiveString([t objectForKey:@"name"]);
            if ([title length] == 0) continue;
            PPLiveTagItem *tag = [[PPLiveTagItem alloc] init];
            tag.title = title;
            tag.areaId = (NSInteger)PPLiveInteger([t objectForKey:@"id"]);
            tag.parentAreaId = (NSInteger)PPLiveInteger([t objectForKey:@"parent_id"]);
            if (tag.parentAreaId <= 0) tag.parentAreaId = parentAreaId;
            tag.pic = PPLiveString([t objectForKey:@"pic"]);
            [tags addObject:tag];
        }
    }
    if (error != NULL) *error = requestError;
    return tags;
}

- (PPLiveSecondPage *)secondPageForParentArea:(NSInteger)parentAreaId
                                         area:(NSInteger)areaId
                                     sortType:(NSString *)sortType
                                         page:(NSInteger)page
                                        error:(NSError **)error {
    NSInteger pg = page > 0 ? page : 1;
    NSMutableDictionary *raw = [NSMutableDictionary dictionaryWithDictionary:@{
        @"channel": @"master", @"actionKey": @"appkey", @"build": @"8430300", @"version": @"8.43.0",
        @"c_locale": @"zh_CN", @"device": @"android", @"disable_rcmd": @"0", @"mobi_app": @"android",
        @"need_entrance": @"0", @"page": @(pg), @"page_size": @"20", @"platform": @"android",
        @"qn": @"0", @"s_locale": @"zh_CN", @"scale": @"2", @"tag_version": @"1",
        @"statistics": kPPLiveStatistics
    }];
    if (sortType != nil) raw[@"sort_type"] = sortType;
    if (parentAreaId > 0) raw[@"parent_area_id"] = @(parentAreaId);
    if (areaId > 0) raw[@"area_id"] = @(areaId);
    NSDictionary *params = [[PPAppSigner sharedSigner] signedParametersForParameters:raw];
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/app-interface/v2/second/getList"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindApp
                                                      extraHeaders:PPLiveAppHeaders(@"android")
                                                           timeout:15.0
                                                        statusCode:&status
                                                             error:&requestError];
    PPLiveSecondPage *result = [[PPLiveSecondPage alloc] init];
    result.rooms = @[];
    result.count = 0;
    result.hasMore = NO;
    result.sortTags = @[];
    if ([json isKindOfClass:[NSDictionary class]] && PPLiveInteger([json objectForKey:@"code"]) == 0) {
        NSDictionary *data = PPLiveDict([json objectForKey:@"data"]);
        NSMutableArray *rooms = [NSMutableArray array];
        for (id rawRoom in (PPLiveArray([data objectForKey:@"list"]) ?: @[])) {
            PPLiveRoomItem *item = [self roomFromSmallCard:PPLiveDict(rawRoom)];
            if (item != nil) [rooms addObject:item];
        }
        NSMutableArray *sortTags = [NSMutableArray array];
        for (id rawTag in (PPLiveArray([data objectForKey:@"new_tags"]) ?: @[])) {
            NSDictionary *t = PPLiveDict(rawTag);
            if (t == nil) continue;
            PPLiveSortTag *tag = [[PPLiveSortTag alloc] init];
            tag.name = PPLiveString([t objectForKey:@"name"]);
            tag.sortType = PPLiveString([t objectForKey:@"sort_type"]);
            if ([tag.name length] > 0) [sortTags addObject:tag];
        }
        result.rooms = rooms;
        result.count = (NSInteger)PPLiveInteger([data objectForKey:@"count"]);
        result.sortTags = sortTags;
        result.hasMore = ([rooms count] > 0);   // count is a sentinel; page fullness decides
    } else if (requestError == nil) {
        requestError = [NSError errorWithDomain:@"PPLiveAPI"
                                           code:(NSInteger)PPLiveInteger([json objectForKey:@"code"])
                                       userInfo:@{NSLocalizedDescriptionKey: PPLiveString([json objectForKey:@"message"])}];
    }
    if (error != NULL) *error = requestError;
    return result;
}


- (NSArray *)liveFeedPage:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error {
    NSInteger pg = page > 0 ? page : 1;
    if (hasMore != NULL) *hasMore = NO;
    NSDictionary *raw = @{
        @"channel": @"master", @"actionKey": @"appkey", @"build": @"8430300", @"version": @"8.43.0",
        @"c_locale": @"zh_CN", @"device": @"android", @"device_name": @"android", @"device_type": @"0",
        @"fnval": @"912", @"disable_rcmd": @"0", @"https_url_req": @"1", @"mobi_app": @"android",
        @"network": @"wifi", @"page": @(pg), @"platform": @"android", @"s_locale": @"zh_CN", @"scale": @"2"
    };
    NSDictionary *params = [[PPAppSigner sharedSigner] signedParametersForParameters:raw];
    NSDictionary *headers = @{@"User-Agent": kPPLiveAppUA, @"Referer": kPPLiveReferer, @"app-key": @"android"};
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/app-interface/v2/index/feed"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindApp
                                                      extraHeaders:headers
                                                           timeout:15.0
                                                        statusCode:&status
                                                             error:&requestError];
    NSArray *rooms = @[];
    if ([json isKindOfClass:[NSDictionary class]] && PPLiveInteger([json objectForKey:@"code"]) == 0) {
        rooms = [self roomsFromFeedJSON:json hasMore:hasMore];
    }
    if ([rooms count] == 0 && pg == 1) {
        NSError *fallbackError = nil;
        NSArray *fallback = [self fallbackRecommendRoomsWithError:&fallbackError];
        if ([fallback count] > 0) {
            if (error != NULL) *error = nil;
            if (hasMore != NULL) *hasMore = NO;
            return fallback;
        }
    }
    if (error != NULL) *error = requestError;
    return rooms;
}

- (NSArray *)selectDiverseRooms:(NSArray *)rooms count:(NSInteger)count {
    NSMutableArray *chosen = [NSMutableArray array];
    NSMutableArray *rest = [NSMutableArray array];
    NSMutableSet *seenAreas = [NSMutableSet set];
    NSMutableSet *seenIds = [NSMutableSet set];
    for (id raw in (rooms ?: @[])) {
        if (![raw isKindOfClass:[PPLiveRoomItem class]]) continue;
        PPLiveRoomItem *room = (PPLiveRoomItem *)raw;
        if (room.roomId <= 0) continue;
        NSNumber *key = @(room.roomId);
        if ([seenIds containsObject:key]) continue;
        [seenIds addObject:key];
        NSString *areaKey = [room.parentAreaName length] > 0 ? room.parentAreaName : room.areaName;
        if ([areaKey length] == 0) areaKey = @"未分区";
        if (![seenAreas containsObject:areaKey] && (NSInteger)[chosen count] < count) {
            [seenAreas addObject:areaKey];
            [chosen addObject:room];
        } else {
            [rest addObject:room];
        }
    }
    for (PPLiveRoomItem *room in rest) {
        if ((NSInteger)[chosen count] >= count) break;
        [chosen addObject:room];
    }
    return chosen;
}

- (PPLiveRoomItem *)roomMetadataForRoomId:(long long)roomId error:(NSError **)error {
    if (roomId <= 0) {
        if (error != NULL) *error = [NSError errorWithDomain:@"PPLiveAPI" code:-2 userInfo:@{NSLocalizedDescriptionKey: @"invalid room id"}];
        return nil;
    }
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/web-room/v1/index/getH5InfoByRoom"];
    NSDictionary *headers = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": kPPLiveReferer};
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:@{@"room_id": @(roomId)}
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:headers
                                                           timeout:12.0
                                                        statusCode:&status
                                                             error:&requestError];
    if (error != NULL) *error = requestError;
    if (![json isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *root = (NSDictionary *)json;
    if (PPLiveInteger([root objectForKey:@"code"]) != 0) {
        if (error != NULL) *error = [NSError errorWithDomain:@"PPLiveAPI" code:PPLiveInteger([root objectForKey:@"code"]) userInfo:@{NSLocalizedDescriptionKey: PPLiveString([root objectForKey:@"message"])}];
        return nil;
    }
    NSDictionary *data = PPLiveDict([root objectForKey:@"data"]);
    NSDictionary *roomInfo = PPLiveDict([data objectForKey:@"room_info"]);
    NSDictionary *anchorInfo = PPLiveDict([data objectForKey:@"anchor_info"]);
    NSDictionary *baseInfo = PPLiveDict([anchorInfo objectForKey:@"base_info"]);
    if (roomInfo == nil) return nil;
    PPLiveRoomItem *item = [[PPLiveRoomItem alloc] init];
    item.roomId = PPLiveInteger([roomInfo objectForKey:@"room_id"]);
    if (item.roomId <= 0) item.roomId = roomId;
    item.title = PPLiveString([roomInfo objectForKey:@"title"]);
    item.uname = PPLiveString([baseInfo objectForKey:@"uname"]);
    item.face = PPLiveString([baseInfo objectForKey:@"face"]);
    item.cover = PPLiveString([roomInfo objectForKey:@"cover"]);
    item.areaName = PPLiveString([roomInfo objectForKey:@"area_name"]);
    item.parentAreaName = PPLiveString([roomInfo objectForKey:@"parent_area_name"]);
    item.online = PPLiveInteger([roomInfo objectForKey:@"online"]);
    item.liveStatus = (NSInteger)PPLiveInteger([roomInfo objectForKey:@"live_status"]);
    item.liveStartTimeText = PPLiveString([roomInfo objectForKey:@"live_start_time"]);
    item.liveStartTimestamp = PPLiveInteger([roomInfo objectForKey:@"live_start_time"]);
    if (item.liveStartTimestamp <= 0) item.liveStartTimestamp = PPLiveInteger([roomInfo objectForKey:@"live_time"]);
    if (item.liveStartTimestamp > 0 && [[roomInfo objectForKey:@"live_start_time"] isKindOfClass:[NSString class]]) {
        NSString *raw = [roomInfo objectForKey:@"live_start_time"];
        item.liveStartTimestamp = [raw length] > 9 ? [raw longLongValue] : 0;
    }
    item.areaId = (NSInteger)PPLiveInteger([roomInfo objectForKey:@"area_id"]);
    item.parentAreaId = (NSInteger)PPLiveInteger([roomInfo objectForKey:@"parent_area_id"]);
    return item;
}

static NSString *PPLiveBuildURL(NSString *host, NSString *base, NSString *extra) {
    NSString *h = [host ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    while ([h hasSuffix:@"/"]) h = [h substringToIndex:[h length] - 1];
    NSString *b = base ?: @"";
    NSString *e = extra ?: @"";
    if ([b hasPrefix:@"http://"] || [b hasPrefix:@"https://"]) return [b stringByAppendingString:e];
    return [NSString stringWithFormat:@"%@%@%@", h, b, e];
}

- (PPLivePlayInfo *)playInfoForRoom:(long long)roomId platform:(NSString *)platform qn:(NSInteger)qn error:(NSError **)error {
    PPLivePlayInfo *info = [[PPLivePlayInfo alloc] init];
    info.roomId = roomId;
    info.platform = platform ?: @"web";
    info.requestedQN = qn;
    info.apiCode = -1;
    info.httpStatus = -1;
    info.streams = @[];
    NSString *url = [PPAPILiveBaseURL stringByAppendingString:@"/xlive/web-room/v2/index/getRoomPlayInfo"];
    NSDictionary *params = @{
        @"room_id": @(roomId), @"protocol": @"0,1", @"format": @"0,1,2", @"codec": @"0,1",
        @"qn": @(qn), @"platform": info.platform, @"ptype": @8, @"dolby": @5, @"panorama": @1,
        @"web_location": @444.8
    };
    NSDictionary *headers = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": kPPLiveReferer};
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                        parameters:params
                                                              kind:PPNetworkRequestKindWeb
                                                      extraHeaders:headers
                                                           timeout:15.0
                                                        statusCode:&status
                                                             error:&requestError];
    info.httpStatus = status;
    if (error != NULL) *error = requestError;
    if (![json isKindOfClass:[NSDictionary class]]) {
        info.message = requestError != nil ? [requestError localizedDescription] : @"non-JSON response";
        return info;
    }
    NSDictionary *root = (NSDictionary *)json;
    info.apiCode = (NSInteger)PPLiveInteger([root objectForKey:@"code"]);
    info.message = PPLiveString([root objectForKey:@"message"]);
    NSDictionary *data = PPLiveDict([root objectForKey:@"data"]);
    if (data == nil) return info;
    info.liveStatus = (NSInteger)PPLiveInteger([data objectForKey:@"live_status"]);
    info.roomId = PPLiveInteger([data objectForKey:@"room_id"]);
    if (info.roomId <= 0) info.roomId = roomId;
    NSDictionary *playurlInfo = PPLiveDict([data objectForKey:@"playurl_info"]);
    NSDictionary *playurl = PPLiveDict([playurlInfo objectForKey:@"playurl"]);
    NSArray *streams = PPLiveArray([playurl objectForKey:@"stream"]);
    NSMutableArray *endpoints = [NSMutableArray array];
    for (id rawStream in (streams ?: @[])) {
        NSDictionary *stream = PPLiveDict(rawStream);
        if (stream == nil) continue;
        NSString *protocolName = PPLiveString([stream objectForKey:@"protocol_name"]);
        for (id rawFormat in (PPLiveArray([stream objectForKey:@"format"]) ?: @[])) {
            NSDictionary *format = PPLiveDict(rawFormat);
            if (format == nil) continue;
            NSString *formatName = PPLiveString([format objectForKey:@"format_name"]);
            for (id rawCodec in (PPLiveArray([format objectForKey:@"codec"]) ?: @[])) {
                NSDictionary *codec = PPLiveDict(rawCodec);
                if (codec == nil) continue;
                PPLiveStreamEndpoint *ep = [[PPLiveStreamEndpoint alloc] init];
                ep.protocolName = protocolName;
                ep.formatName = formatName;
                ep.codecName = PPLiveString([codec objectForKey:@"codec_name"]);
                ep.currentQN = (NSInteger)PPLiveInteger([codec objectForKey:@"current_qn"]);
                NSMutableArray *accept = [NSMutableArray array];
                for (id q in (PPLiveArray([codec objectForKey:@"accept_qn"]) ?: @[])) {
                    [accept addObject:@(PPLiveInteger(q))];
                }
                ep.acceptQN = accept;
                NSString *baseURL = PPLiveString([codec objectForKey:@"base_url"]);
                NSMutableArray *urls = [NSMutableArray array];
                for (id rawInfo in (PPLiveArray([codec objectForKey:@"url_info"]) ?: @[])) {
                    NSDictionary *ui = PPLiveDict(rawInfo);
                    if (ui == nil) continue;
                    NSString *full = PPLiveBuildURL(PPLiveString([ui objectForKey:@"host"]), baseURL, PPLiveString([ui objectForKey:@"extra"]));
                    if ([full length] > 0 && ![urls containsObject:full]) [urls addObject:full];
                }
                ep.urls = urls;
                [endpoints addObject:ep];
            }
        }
    }
    info.streams = endpoints;
    return info;
}

- (NSData *)fetchDataForURL:(NSString *)url headers:(NSDictionary *)headers timeout:(NSTimeInterval)timeout response:(LNKResponse **)outResponse error:(NSError **)error {
    return [self fetchDataForURL:url headers:headers timeout:timeout response:outResponse error:error usingLiveClient:YES];
}

- (LNKTask *)fetchDataAsyncForURL:(NSString *)url
                          headers:(NSDictionary *)headers
                          timeout:(NSTimeInterval)timeout
                  usingLiveClient:(BOOL)useLiveClient
                       completion:(void (^)(NSData *data, LNKResponse *response, NSError *error))completion {
    if ([url length] == 0) {
        if (completion) {
            completion(nil, nil, [NSError errorWithDomain:@"PPLiveAPI" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"empty URL"}]);
        }
        return nil;
    }
    [[PPNetworkClient sharedClient] prepare];
    NSTimeInterval limit = timeout > 0.0 ? timeout : 15.0;
    LNKRequest *request = [LNKRequest requestWithURL:url];
    request.timeout = limit;
    request.connectTimeout = (limit < 3.0) ? limit : 3.0;
    for (NSString *name in headers) {
        id value = [headers objectForKey:name];
        if ([value isKindOfClass:[NSString class]]) [request setHeader:value forName:name];
    }
    PPNetworkClient *client = [PPNetworkClient sharedClient];
    LNKClient *lnk = (useLiveClient && client.liveClientEnabled && client.liveClient != nil) ? client.liveClient : client.mediaClient;
    return [lnk sendRequest:request completion:^(LNKResponse *response, NSData *data, NSError *transportError) {
        if (completion) completion([data copy], response, transportError);
    }];
}

- (NSData *)fetchDataForURL:(NSString *)url headers:(NSDictionary *)headers timeout:(NSTimeInterval)timeout response:(LNKResponse **)outResponse error:(NSError **)error usingLiveClient:(BOOL)useLiveClient {
    if ([url length] == 0) {
        if (error != NULL) *error = [NSError errorWithDomain:@"PPLiveAPI" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"empty URL"}];
        return nil;
    }
    NSTimeInterval limit = timeout > 0.0 ? timeout : 15.0;
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *resultData = nil;
    __block LNKResponse *resultResponse = nil;
    __block NSError *resultError = nil;
    LNKTask *task = [self fetchDataAsyncForURL:url headers:headers timeout:limit usingLiveClient:useLiveClient completion:^(NSData *data, LNKResponse *response, NSError *transportError) {
        resultData = data;
        resultResponse = response;
        resultError = transportError;
        dispatch_semaphore_signal(semaphore);
    }];
    long long waited = 0;
    while (dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC)) != 0) {
        waited += 100;
        if (waited > (long long)((limit + 1.5) * 1000.0)) {
            [task cancel];
            if (resultError == nil) resultError = [NSError errorWithDomain:@"PPLiveAPI" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"live fetch timed out"}];
            break;
        }
    }
    if (outResponse != NULL) *outResponse = resultResponse;
    if (error != NULL) *error = resultError;
    return resultData;
}

- (LNKMediaStream *)mediaStreamForURL:(NSString *)url headers:(NSDictionary *)headers timeout:(NSTimeInterval)timeout connectTimeout:(NSTimeInterval)connectTimeout bufferBytes:(NSUInteger)bufferBytes onResponse:(void (^)(LNKMediaResponse *response))onResponse onData:(void (^)(NSData *chunk))onData onComplete:(void (^)(NSError *error))onComplete {
    return [self mediaStreamForURL:url headers:headers timeout:timeout connectTimeout:connectTimeout bufferBytes:bufferBytes onResponse:onResponse onData:onData onComplete:onComplete usingLiveClient:YES];
}

- (LNKMediaStream *)mediaStreamForURL:(NSString *)url headers:(NSDictionary *)headers timeout:(NSTimeInterval)timeout connectTimeout:(NSTimeInterval)connectTimeout bufferBytes:(NSUInteger)bufferBytes onResponse:(void (^)(LNKMediaResponse *response))onResponse onData:(void (^)(NSData *chunk))onData onComplete:(void (^)(NSError *error))onComplete usingLiveClient:(BOOL)useLiveClient {
    [[PPNetworkClient sharedClient] prepare];
    if ([url length] == 0) return nil;
    LNKRequest *request = [LNKRequest requestWithURL:url method:LNKMethodGET];
    request.timeout = timeout > 0.0 ? timeout : 8.0;
    request.connectTimeout = connectTimeout > 0.0 ? connectTimeout : 5.0;
    request.mediaBufferBytes = bufferBytes > 0 ? bufferBytes : (256 * 1024);
    BOOL hasEncoding = NO;
    for (NSString *name in headers) {
        id value = [headers objectForKey:name];
        if ([value isKindOfClass:[NSString class]]) {
            [request setHeader:value forName:name];
            if ([[name lowercaseString] isEqualToString:@"accept-encoding"]) hasEncoding = YES;
        }
    }
    if (!hasEncoding) [request setHeader:@"identity" forName:@"Accept-Encoding"];
    PPNetworkClient *streamClient = [PPNetworkClient sharedClient];
    LNKClient *lnkStream = (useLiveClient && streamClient.liveClientEnabled && streamClient.liveClient != nil) ? streamClient.liveClient : streamClient.mediaClient;
    return [lnkStream mediaStreamRequest:request
                                                               onResponse:^(LNKMediaResponse *response) {
        if (onResponse != NULL) onResponse(response);
    } onData:^(NSData *chunk) {
        if (onData != NULL) onData(chunk);
    } onComplete:^(NSError *completeError) {
        if (onComplete != NULL) onComplete(completeError);
    }];
}

@end
