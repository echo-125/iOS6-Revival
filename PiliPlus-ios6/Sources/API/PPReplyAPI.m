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
        self.message = ([content isKindOfClass:[NSDictionary class]] ? PPReplyString([content objectForKey:@"message"]) : nil) ?: @"";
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
