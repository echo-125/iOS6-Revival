#import "PPDynamicAPI.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"

static NSString *PPDynString(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}
static long long PPDynLongLong(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}
static NSInteger PPDynInteger(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}
static NSTimeInterval PPDynDurationFromText(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value doubleValue];
    if (![value isKindOfClass:[NSString class]]) return 0.0;
    NSArray *parts = [value componentsSeparatedByString:@":"];
    if ([parts count] == 2) return [[parts objectAtIndex:0] integerValue] * 60.0 + [[parts objectAtIndex:1] integerValue];
    if ([parts count] == 3) return [[parts objectAtIndex:0] integerValue] * 3600.0 + [[parts objectAtIndex:1] integerValue] * 60.0 + [[parts objectAtIndex:2] integerValue];
    return [value doubleValue];
}
static BOOL PPDynHasVoucher(NSDictionary *root) {
    id top = [root objectForKey:@"v_voucher"];
    if ([top isKindOfClass:[NSString class]] && [top length] > 0) return YES;
    id data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        id inner = [data objectForKey:@"v_voucher"];
        if ([inner isKindOfClass:[NSString class]] && [inner length] > 0) return YES;
    }
    return NO;
}

@interface PPDynamicItem ()
@property (nonatomic, copy, readwrite) NSString *dynamicID;
@property (nonatomic, copy, readwrite) NSString *authorName;
@property (nonatomic, copy, readwrite) NSString *authorFace;
@property (nonatomic, copy, readwrite) NSString *text;
@property (nonatomic, assign, readwrite) long long likeCount;
@property (nonatomic, assign, readwrite) long long commentCount;
@property (nonatomic, assign, readwrite) long long forwardCount;
@property (nonatomic, copy, readwrite) NSString *bvid;
@property (nonatomic, assign, readwrite) long long aid;
@property (nonatomic, assign, readwrite) long long cid;
@property (nonatomic, copy, readwrite) NSString *cover;
@property (nonatomic, assign, readwrite) NSTimeInterval duration;
@property (nonatomic, copy, readwrite) NSString *pubTimeText;
@property (nonatomic, assign, readwrite) long long pubTimestamp;
@property (nonatomic, copy, readwrite) NSArray *imageURLs;
@property (nonatomic, assign, readwrite) NSInteger kind;
- (instancetype)initWithDictionary:(NSDictionary *)raw;
@end
@implementation PPDynamicItem
- (instancetype)initWithDictionary:(NSDictionary *)raw {
    self = [super init];
    if (self) {
        self.dynamicID = PPDynString([raw objectForKey:@"id_str"]) ?: @"";
        NSDictionary *modules = [raw objectForKey:@"modules"];
        NSDictionary *author = [modules isKindOfClass:[NSDictionary class]] ? [modules objectForKey:@"module_author"] : nil;
        NSDictionary *dynamic = [modules isKindOfClass:[NSDictionary class]] ? [modules objectForKey:@"module_dynamic"] : nil;
        NSDictionary *stat = [modules isKindOfClass:[NSDictionary class]] ? [modules objectForKey:@"module_stat"] : nil;
        if ([author isKindOfClass:[NSDictionary class]]) self.authorName = PPDynString([author objectForKey:@"name"]) ?: @"";
        else self.authorName = @"";
        self.authorFace = ([author isKindOfClass:[NSDictionary class]]) ? (PPDynString([author objectForKey:@"face"]) ?: @"") : @"";
        self.pubTimeText = ([author isKindOfClass:[NSDictionary class]]) ? (PPDynString([author objectForKey:@"pub_time"]) ?: @"") : @"";
        self.pubTimestamp = ([author isKindOfClass:[NSDictionary class]]) ? PPDynLongLong([author objectForKey:@"pub_ts"]) : 0;
        self.imageURLs = @[];
        self.kind = 0;
        NSDictionary *desc = [dynamic isKindOfClass:[NSDictionary class]] ? [dynamic objectForKey:@"desc"] : nil;
        NSString *text = ([desc isKindOfClass:[NSDictionary class]]) ? PPDynString([desc objectForKey:@"text"]) : nil;
        NSDictionary *major = [dynamic isKindOfClass:[NSDictionary class]] ? [dynamic objectForKey:@"major"] : nil;
        if ([major isKindOfClass:[NSDictionary class]]) {
            NSDictionary *archive = [major objectForKey:@"archive"];
            NSDictionary *opus = [major objectForKey:@"opus"];
            NSDictionary *draw = [major objectForKey:@"draw"];
            if ([archive isKindOfClass:[NSDictionary class]]) {
                if ([text length] == 0) text = PPDynString([archive objectForKey:@"title"]);
                self.bvid = PPDynString([archive objectForKey:@"bvid"]) ?: @"";
                self.aid = PPDynLongLong([archive objectForKey:@"aid"]);
                self.cid = PPDynLongLong([archive objectForKey:@"cid"]);
                self.cover = PPDynString([archive objectForKey:@"cover"]) ?: @"";
                self.duration = PPDynDurationFromText([archive objectForKey:@"duration_text"]);
                if (self.duration <= 0.0) self.duration = PPDynDurationFromText([archive objectForKey:@"duration"]);
                if ([self.bvid length] > 0) self.kind = 1;
            } else if ([draw isKindOfClass:[NSDictionary class]]) {
                NSMutableArray *urls = [NSMutableArray array];
                NSArray *items = [draw objectForKey:@"items"];
                if (![items isKindOfClass:[NSArray class]]) items = [draw objectForKey:@"pics"];
                if ([items isKindOfClass:[NSArray class]]) {
                    for (id image in items) {
                        if (![image isKindOfClass:[NSDictionary class]]) continue;
                        NSString *url = PPDynString([image objectForKey:@"src"]) ?: PPDynString([image objectForKey:@"url"]);
                        if ([url length] > 0 && ![urls containsObject:url]) [urls addObject:url];
                    }
                }
                self.imageURLs = [urls copy];
                if ([urls count] > 0) self.kind = 2;
                if ([text length] == 0) {
                    NSString *drawTitle = PPDynString([draw objectForKey:@"title"]);
                    if ([drawTitle length] > 0) text = drawTitle;
                }
            } else if ([opus isKindOfClass:[NSDictionary class]]) {
                if ([text length] == 0) text = PPDynString([opus objectForKey:@"title"]);
                self.bvid = @"";
            }
        }
        // v1.2.0: pure-image dynamics keep an empty text so the cell can render
        // the image grid compactly instead of a debug-looking placeholder.
        self.text = [text length] > 0 ? text : @"";
        if ([stat isKindOfClass:[NSDictionary class]]) {
            NSDictionary *like = [stat objectForKey:@"like"];
            NSDictionary *comment = [stat objectForKey:@"comment"];
            NSDictionary *forward = [stat objectForKey:@"forward"];
            self.likeCount = [like isKindOfClass:[NSDictionary class]] ? PPDynLongLong([like objectForKey:@"count"]) : 0;
            self.commentCount = [comment isKindOfClass:[NSDictionary class]] ? PPDynLongLong([comment objectForKey:@"count"]) : 0;
            self.forwardCount = [forward isKindOfClass:[NSDictionary class]] ? PPDynLongLong([forward objectForKey:@"count"]) : 0;
        }
    }
    return self;
}
@end

@interface PPDynamicFeedResult ()
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, assign, readwrite) NSInteger apiCode;
@property (nonatomic, copy, readwrite) NSString *message;
@property (nonatomic, copy, readwrite) NSArray *items;
@property (nonatomic, copy, readwrite) NSString *offset;
@property (nonatomic, assign, readwrite) BOOL hasMore;
@property (nonatomic, assign, readwrite) BOOL vVoucherPresent;
@end
@implementation PPDynamicFeedResult
- (BOOL)riskBlocked { return self.apiCode == -352 || self.apiCode == -101; }
@end

@implementation PPDynamicAPI
+ (instancetype)sharedAPI {
    static PPDynamicAPI *sharedAPI = nil;
    if (sharedAPI == nil) sharedAPI = [[PPDynamicAPI alloc] init];
    return sharedAPI;
}
- (PPDynamicFeedResult *)fetchFeedWithOffset:(NSString *)offset error:(NSError **)error {
    PPDynamicFeedResult *result = [[PPDynamicFeedResult alloc] init];
    result.items = @[];
    result.offset = offset ?: @"";
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/polymer/web-dynamic/v1/feed/all"];
    NSDictionary *params = @{@"type": @"all", @"page": @1, @"offset": offset ?: @""};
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
    result.apiCode = PPDynInteger([root objectForKey:@"code"]);
    result.message = PPDynString([root objectForKey:@"message"]) ?: @"";
    result.vVoucherPresent = PPDynHasVoucher(root);
    NSDictionary *data = [root objectForKey:@"data"];
    if ([data isKindOfClass:[NSDictionary class]]) {
        NSArray *rawItems = [data objectForKey:@"items"];
        NSMutableArray *items = [NSMutableArray array];
        if ([rawItems isKindOfClass:[NSArray class]]) {
            for (id raw in rawItems) {
                if (![raw isKindOfClass:[NSDictionary class]]) continue;
                // Feed items include Opus/article/vote cards whose major keys
                // can be NSNull (e.g. {"archive":null,"draw":null}). A single
                // unexpected shape must skip that item, never crash the feed.
                @try {
                    PPDynamicItem *item = [[PPDynamicItem alloc] initWithDictionary:raw];
                    [items addObject:item];
                } @catch (NSException *exception) {
                    (void)exception;
                }
            }
        }
        result.items = items;
        id nextOffset = [data objectForKey:@"offset"];
        result.offset = nextOffset != nil ? [nextOffset description] : (offset ?: @"");
        id hasMore = [data objectForKey:@"has_more"];
        result.hasMore = [hasMore respondsToSelector:@selector(boolValue)] ? [hasMore boolValue] : NO;
    }
    return result;
}
@end
