#import "PPReplyAPI.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"
#import "PPWbiSigner.h"

static NSString *PPReplyString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static NSInteger PPReplyInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}
static long long PPReplyLongLong(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}
static BOOL PPReplyHasVVoucher(NSDictionary *root) {
    id top = [root objectForKey:@"v_voucher"];
    if ([top isKindOfClass:[NSString class]] && [top length] > 0) return YES;
    id data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        id inner = [data objectForKey:@"v_voucher"];
        if ([inner isKindOfClass:[NSString class]] && [inner length] > 0) return YES;
    }
    return NO;
}

// v1.2.1: comments no longer render Bilibili `[...]` emote codes at all (the
// earlier Unicode mapping table / `[动作]` policy was removed). Emote keys are
// taken from content.emote; unknown leftovers fall back to this conservative
// list of classic Bilibili emote names (without the square brackets).
static NSSet *PPKnownBilibiliEmoteNames(void) {
    static NSSet *names = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray *list = @[
            @"小电视", @"干杯", @"委屈", @"滑稽", @"笑哭", @"微笑", @"偷笑", @"花", @"赞", @"点赞",
            @"爱心", @"鼓掌", @"支持", @"抱拳", @"星星眼", @"妙啊", @"吃瓜", @"捂脸", @"大哭", @"呲牙",
            @"害羞", @"思考", @"疑问", @"惊讶", @"无语", @"生气", @"傲娇", @"加油", @"给心心", @"保佑",
            @"喜欢", @"脱单doge", @"doge", @"tv_doge", @"奶茶", @"打call", @"玫瑰", @"蜡烛", @"好耶", @"哇",
            @"泪目", @"再见", @"拜拜", @"坏笑", @"斜眼笑", @"翻白眼", @"撇嘴", @"抓狂", @"衰", @"打脸",
            @"大笑", @"踩", @"心碎", @"礼物", @"蛋糕", @"咖啡", @"啤酒", @"太阳", @"月亮", @"星星",
            @"彩虹", @"闪电", @"炸弹", @"药丸", @"信封", @"钞票", @"手机", @"电脑", @"相机", @"电视",
            @"火车", @"飞机", @"汽车", @"自行车", @"房子", @"学校", @"医院", @"酒店", @"邮局", @"办公室",
            @"工厂", @"商店", @"城堡", @"帐篷", @"教堂", @"汗", @"尴尬", @"晕", @"睡", @"馋",
            @"抠鼻", @"崇拜", @"亲亲", @"飞吻", @"眨眼", @"酷", @"墨镜", @"口罩", @"生病", @"受伤",
            @"开心", @"难过", @"震惊", @"疑惑", @"无奈", @"崩溃", @"摸鱼", @"打工", @"三连", @"收藏",
            @"关注", @"投币", @"分享", @"转发", @"评论", @"红包", @"福", @"哈哈", @"笑死", @"绝了",
            @"牛", @"强", @"稳", @"离谱", @"服了", @"懂了", @"学到了", @"感谢", @"抱歉", @"对不起", @"没关系"
        ];
        names = [NSSet setWithArray:list];
    });
    return names;
}

BOOL PPIsKnownBilibiliEmoteName(NSString *name) {
    if (![name isKindOfClass:[NSString class]] || [name length] == 0) return NO;
    if ([name rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].location != NSNotFound) return NO;
    // Bilibili series / custom emotes always carry an underscore separator, and
    // classic ASCII emote codes (doge / tv_doge / ...) are plain identifier text.
    if ([name rangeOfString:@"_"].location != NSNotFound) return YES;
    // Only well-known names: generic bracketed text such as [1] or [某资料] must
    // survive, so ASCII-only tokens are not treated as emote codes unless listed.
    return [PPKnownBilibiliEmoteNames() containsObject:name];
}

static NSString *PPCollapseSpaces(NSString *text) {
    NSMutableString *s = [text mutableCopy];
    // Collapse runs of ASCII space/tab/full-width space into one ASCII space.
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[ \\t\\u3000]{2,}" options:0 error:NULL];
    if (re != nil) [re replaceMatchesInString:s options:0 range:NSMakeRange(0, [s length]) withTemplate:@" "];
    return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

NSString *PPCleanCommentMessage(NSString *message, id emote) {
    if (![message isKindOfClass:[NSString class]]) return @"";
    NSMutableString *result = [message mutableCopy];
    // 1) Authoritative: every key of content.emote is an emote code used by the
    //    server in this message. Longest keys first so prefixes never truncate.
    if ([emote isKindOfClass:[NSDictionary class]]) {
        NSArray *keys = [[(NSDictionary *)emote allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
            NSUInteger la = [a isKindOfClass:[NSString class]] ? [(NSString *)a length] : 0;
            NSUInteger lb = [b isKindOfClass:[NSString class]] ? [(NSString *)b length] : 0;
            if (la == lb) return NSOrderedSame;
            return la > lb ? NSOrderedAscending : NSOrderedDescending;
        }];
        for (id key in keys) {
            if (![key isKindOfClass:[NSString class]] || [(NSString *)key length] == 0) continue;
            NSString *token = [(NSString *)key stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([token length] < 2) continue;
            [result replaceOccurrencesOfString:token withString:@"" options:0 range:NSMakeRange(0, [result length])];
        }
    }
    // 2) Fallback / leftover cleanup: bracketed codes that are recognisably
    //    Bilibili emotes are removed as well; ordinary bracketed prose is kept.
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"\\[([^\\[\\]\\n]{1,28})\\]" options:0 error:NULL];
    if (re != nil) {
        NSArray *matches = [re matchesInString:result options:0 range:NSMakeRange(0, [result length])];
        for (NSInteger i = (NSInteger)[matches count] - 1; i >= 0; i--) {
            NSTextCheckingResult *m = [matches objectAtIndex:(NSUInteger)i];
            NSString *name = [result substringWithRange:[m rangeAtIndex:1]];
            if (PPIsKnownBilibiliEmoteName(name)) [result deleteCharactersInRange:[m range]];
        }
    }
    NSString *cleaned = PPCollapseSpaces(result);
    BOOL hadContent = ([[message stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0);
    if ([cleaned length] == 0 && hadContent) {
        // All-emote comment: keep a neutral, bracket-free placeholder so the
        // cell still has text with a sane minimum height and never collapses.
        return @"（仅表情）";
    }
    return cleaned;
}

@interface PPReplyItem ()
@property (nonatomic, assign, readwrite) long long rpid;
@property (nonatomic, copy, readwrite) NSString *userName;
@property (nonatomic, copy, readwrite) NSString *avatarURL;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, assign, readwrite) long long likeCount;
@property (nonatomic, assign, readwrite) NSInteger replyCount;
@property (nonatomic, assign, readwrite) long long ctime;
@property (nonatomic, assign, readwrite) long long rootRpid;
- (instancetype)initWithDictionary:(NSDictionary *)raw;
@end

@implementation PPReplyItem
- (instancetype)initWithDictionary:(NSDictionary *)raw {
    self = [super init];
    if (self) {
        self.rpid = PPReplyLongLong([raw objectForKey:@"rpid"]);
        NSDictionary *member = [raw objectForKey:@"member"];
        self.userName = ([member isKindOfClass:[NSDictionary class]] ? PPReplyString([member objectForKey:@"uname"]) : nil) ?: @"";
        self.avatarURL = ([member isKindOfClass:[NSDictionary class]] ? PPReplyString([member objectForKey:@"avatar"]) : nil) ?: @"";
        NSDictionary *content = [raw objectForKey:@"content"];
        NSString *rawMessage = ([content isKindOfClass:[NSDictionary class]] ? PPReplyString([content objectForKey:@"message"]) : nil) ?: @"";
        id emote = [content isKindOfClass:[NSDictionary class]] ? [content objectForKey:@"emote"] : nil;
        // v1.2.1: emote codes are stripped at parse time for main comments and
        // nested replies alike (both flow through this initializer).
        self.message = PPCleanCommentMessage(rawMessage, emote);
        self.likeCount = PPReplyLongLong([raw objectForKey:@"like"]);
        self.replyCount = PPReplyInteger([raw objectForKey:@"rcount"]);
        self.ctime = PPReplyLongLong([raw objectForKey:@"ctime"]);
        self.rootRpid = PPReplyLongLong([raw objectForKey:@"root"]);
    }
    return self;
}
@end

@interface PPReplyResult ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, copy, readwrite) NSString *endpointLabel;
@property (nonatomic, copy, readwrite) NSArray *items;
@property (nonatomic, copy, readwrite) NSString *nextCursor;
@property (nonatomic, copy, readwrite) NSString *nextOffset;
@property (nonatomic, assign, readwrite) BOOL vVoucherPresent;
- (void)applyJSON:(id)json status:(NSInteger)status;
@end

@implementation PPReplyResult
- (BOOL)riskBlocked { return self.apiCode == -352 || self.apiCode == -403; }
- (void)applyJSON:(id)json status:(NSInteger)status {
    self.httpStatus = status;
    self.items = @[];
    if (![json isKindOfClass:[NSDictionary class]]) {
        self.apiCode = -1;
        self.message = @"invalid JSON response";
        return;
    }
    NSDictionary *root = json;
    self.apiCode = PPReplyInteger([root objectForKey:@"code"]);
    self.message = PPReplyString([root objectForKey:@"message"]) ?: @"";
    self.vVoucherPresent = PPReplyHasVVoucher(root);
    NSDictionary *data = [root objectForKey:@"data"];
    if (![data isKindOfClass:[NSDictionary class]]) return;
    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *key in @[@"top_replies", @"replies"]) {
        NSArray *list = [data objectForKey:key];
        if (![list isKindOfClass:[NSArray class]]) continue;
        for (id raw in list) {
            if (![raw isKindOfClass:[NSDictionary class]]) continue;
            PPReplyItem *item = [[PPReplyItem alloc] initWithDictionary:raw];
            NSNumber *identity = @(item.rpid);
            if (![seen containsObject:identity]) {
                [seen addObject:identity];
                [items addObject:item];
            }
        }
    }
    self.items = items;
        NSDictionary *cursor = [data objectForKey:@"cursor"];
    if ([cursor isKindOfClass:[NSDictionary class]]) {
        id next = [cursor objectForKey:@"next"];
        if (next != nil) self.nextCursor = [next description];
        id pagination = [cursor objectForKey:@"pagination_str"];
        if (self.nextCursor == nil && pagination != nil) self.nextCursor = [pagination description];
        id paginationReply = [cursor objectForKey:@"pagination_reply"];
        if ([paginationReply isKindOfClass:[NSDictionary class]]) {
            id nextOffset = [paginationReply objectForKey:@"next_offset"];
            if ([nextOffset isKindOfClass:[NSString class]]) self.nextOffset = nextOffset;
            else if (nextOffset != nil) self.nextOffset = [nextOffset description];
        }
    }
    if (self.nextCursor == nil) {
        NSDictionary *page = [data objectForKey:@"page"];
        if ([page isKindOfClass:[NSDictionary class]]) {
            id count = [page objectForKey:@"count"];
            if (count != nil) self.nextCursor = [count description];
        }
    }
}
@end

@implementation PPReplyAPI
+ (instancetype)sharedAPI {
    static PPReplyAPI *sharedAPI = nil;
    if (sharedAPI == nil) sharedAPI = [[PPReplyAPI alloc] init];
    return sharedAPI;
}

- (PPReplyResult *)requestPath:(NSString *)path params:(NSDictionary *)params wbi:(BOOL)wbi label:(NSString *)label error:(NSError **)error {
    PPReplyResult *result = [[PPReplyResult alloc] init];
    result.endpointLabel = label;
    NSDictionary *signedParams = params;
    if (wbi) {
        NSError *signError = nil;
        signedParams = [[PPWbiSigner sharedSigner] signedParametersForParameters:params error:&signError];
        if (signedParams == nil) {
            result.apiCode = -1;
            result.message = @"WBI signing failed";
            if (error != NULL) *error = signError;
            return result;
        }
    }
    NSString *url = [PPAPIBaseURL stringByAppendingString:path];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url parameters:signedParams kind:PPNetworkRequestKindWeb timeout:20.0 statusCode:&status error:&requestError];
    if (requestError != nil) {
        result.httpStatus = status;
        result.apiCode = -1;
        result.message = @"transport failure";
        if (error != NULL) *error = requestError;
        return result;
    }
    [result applyJSON:json status:status];
    return result;
}

- (PPReplyResult *)mainCommentsWithAid:(long long)aid error:(NSError **)error {
    return [self mainCommentsWithAid:aid mode:3 nextCursor:@"0" error:error];
}

- (PPReplyResult *)mainCommentsWithAid:(long long)aid mode:(NSInteger)mode nextCursor:(NSString *)nextCursor error:(NSError **)error {
    return [self requestPath:@"/x/v2/reply/main"
                      params:@{@"type": @1, @"oid": @(aid), @"mode": @(mode), @"next": @([nextCursor integerValue])}
                         wbi:NO label:@"reply/main" error:error];
}

- (PPReplyResult *)mainCommentsWithAid:(long long)aid mode:(NSInteger)mode paginationOffset:(NSString *)offset error:(NSError **)error {
    NSString *paginationString = [NSString stringWithFormat:@"{\"offset\":\"%@\"}", offset ?: @""];
    return [self requestPath:@"/x/v2/reply/main"
                      params:@{@"type": @1, @"oid": @(aid), @"mode": @(mode), @"next": @0, @"pagination_str": paginationString}
                         wbi:NO label:@"reply/main" error:error];
}

- (PPReplyResult *)legacyCommentsWithAid:(long long)aid error:(NSError **)error {
    return [self legacyCommentsWithAid:aid sort:2 page:1 size:20 error:error];
}

- (PPReplyResult *)legacyCommentsWithAid:(long long)aid sort:(NSInteger)sort page:(NSInteger)page size:(NSInteger)size error:(NSError **)error {
    return [self requestPath:@"/x/v2/reply"
                      params:@{@"type": @1, @"oid": @(aid), @"sort": @(sort), @"pn": @(MAX(1, page)), @"ps": @(MAX(1, size))}
                         wbi:NO label:@"reply/legacy" error:error];
}

- (PPReplyResult *)wbiMainCommentsWithAid:(long long)aid error:(NSError **)error {
    return [self wbiMainCommentsWithAid:aid pagination:@"" error:error];
}

- (PPReplyResult *)wbiMainCommentsWithAid:(long long)aid pagination:(NSString *)pagination error:(NSError **)error {
    NSString *paginationString = [NSString stringWithFormat:@"{\"offset\":\"%@\"}", pagination ?: @""];
    return [self requestPath:@"/x/v2/reply/wbi/main"
                      params:@{@"type": @1, @"oid": @(aid), @"mode": @3, @"pagination_str": paginationString}
                         wbi:YES label:@"reply/wbi/main" error:error];
}

- (PPReplyResult *)repliesWithAid:(long long)aid root:(long long)rootRpid error:(NSError **)error {
    return [self repliesWithAid:aid root:rootRpid page:1 size:10 error:error];
}

- (PPReplyResult *)repliesWithAid:(long long)aid root:(long long)rootRpid page:(NSInteger)page size:(NSInteger)size error:(NSError **)error {
    return [self requestPath:@"/x/v2/reply/reply"
                      params:@{@"type": @1, @"oid": @(aid), @"root": @(rootRpid), @"pn": @(MAX(1, page)), @"ps": @(MAX(1, size))}
                         wbi:NO label:@"reply/reply" error:error];
}

- (PPReplyResult *)bestMainCommentsWithAid:(long long)aid wbiFallbackUsed:(BOOL *)wbiFallbackUsed error:(NSError **)error {
    if (wbiFallbackUsed != NULL) *wbiFallbackUsed = NO;
    PPReplyResult *mainResult = [self mainCommentsWithAid:aid error:NULL];
    PPReplyResult *legacyResult = [self legacyCommentsWithAid:aid error:NULL];
    BOOL mainOK = (mainResult.apiCode == 0 && [mainResult.items count] > 0);
    BOOL legacyOK = (legacyResult.apiCode == 0 && [legacyResult.items count] > 0);
    PPReplyResult *wbiResult = nil;
    if (!mainOK || !legacyOK) {
        if (wbiFallbackUsed != NULL) *wbiFallbackUsed = YES;
        wbiResult = [self wbiMainCommentsWithAid:aid error:error];
    }
    if (mainOK) return mainResult;
    if (legacyOK) return legacyResult;
    if (wbiResult != nil) return wbiResult;
    if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.reply" code:1 userInfo:@{NSLocalizedDescriptionKey: @"no HTTP comment path returned data"}];
    return mainResult;
}
@end
