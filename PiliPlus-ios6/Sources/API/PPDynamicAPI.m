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

static NSString *PPDynRichNodesText(NSDictionary *desc) {
    if (![desc isKindOfClass:[NSDictionary class]]) return nil;
    NSArray *nodes = [desc objectForKey:@"rich_text_nodes"];
    if (![nodes isKindOfClass:[NSArray class]] || [nodes count] == 0) return nil;
    NSMutableString *buf = [NSMutableString string];
    for (id node in nodes) {
        if (![node isKindOfClass:[NSDictionary class]]) continue;
        NSString *piece = PPDynString([node objectForKey:@"text"]);
        if ([piece length] > 0) [buf appendString:piece];
    }
    return [buf length] > 0 ? [buf copy] : nil;
}

static NSString *PPDynTrimmedNonEmpty(NSString *value) {
    if (![value isKindOfClass:[NSString class]]) return nil;
    NSString *trimmed = [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return [trimmed length] > 0 ? trimmed : nil;
}

static NSString *PPDynOpusText(NSDictionary *opus) {
    if (![opus isKindOfClass:[NSDictionary class]]) return nil;
    NSString *title = PPDynTrimmedNonEmpty(PPDynString([opus objectForKey:@"title"]));
    NSDictionary *summaryDict = [opus objectForKey:@"summary"];
    NSString *summary = [summaryDict isKindOfClass:[NSDictionary class]]
        ? PPDynTrimmedNonEmpty(PPDynString([summaryDict objectForKey:@"text"]))
        : nil;
    if (summary == nil && [summaryDict isKindOfClass:[NSDictionary class]]) {
        summary = PPDynTrimmedNonEmpty(PPDynRichNodesText(summaryDict));
    }
    if ([title length] > 0 && [summary length] > 0) {
        if ([summary rangeOfString:title].location == NSNotFound) {
            return [NSString stringWithFormat:@"%@\n%@", title, summary];
        }
        return summary;
    }
    return [summary length] > 0 ? summary : title;
}

static void PPDynCollectImageURLs(id rawArray, NSMutableArray *urls) {
    if (![rawArray isKindOfClass:[NSArray class]]) return;
    for (id image in rawArray) {
        if (![image isKindOfClass:[NSDictionary class]]) continue;
        NSString *url = PPDynString([image objectForKey:@"src"]);
        if ([url length] == 0) url = PPDynString([image objectForKey:@"url"]);
        if ([url length] > 0 && ![urls containsObject:url]) [urls addObject:url];
    }
}

@interface PPDynamicItem ()
@property (nonatomic, copy, readwrite) NSString *dynamicID;
@property (nonatomic, assign, readwrite) long long authorMid;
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
        if ([author isKindOfClass:[NSDictionary class]]) {
            self.authorMid = PPDynLongLong([author objectForKey:@"mid"]);
            self.authorName = PPDynString([author objectForKey:@"name"]) ?: @"";
        } else {
            self.authorMid = 0;
            self.authorName = @"";
        }
        self.authorFace = ([author isKindOfClass:[NSDictionary class]]) ? (PPDynString([author objectForKey:@"face"]) ?: @"") : @"";
        self.pubTimeText = ([author isKindOfClass:[NSDictionary class]]) ? (PPDynString([author objectForKey:@"pub_time"]) ?: @"") : @"";
        self.pubTimestamp = ([author isKindOfClass:[NSDictionary class]]) ? PPDynLongLong([author objectForKey:@"pub_ts"]) : 0;
        self.imageURLs = @[];
        self.kind = 0;
        NSDictionary *desc = [dynamic isKindOfClass:[NSDictionary class]] ? [dynamic objectForKey:@"desc"] : nil;
        NSString *text = ([desc isKindOfClass:[NSDictionary class]]) ? PPDynTrimmedNonEmpty(PPDynString([desc objectForKey:@"text"])) : nil;
        if ([text length] == 0) {
            text = PPDynTrimmedNonEmpty(PPDynRichNodesText(desc));
        }
        NSDictionary *major = [dynamic isKindOfClass:[NSDictionary class]] ? [dynamic objectForKey:@"major"] : nil;
        if ([major isKindOfClass:[NSDictionary class]]) {
            NSDictionary *archive = [major objectForKey:@"archive"];
            NSDictionary *opus = [major objectForKey:@"opus"];
            NSDictionary *draw = [major objectForKey:@"draw"];
            if ([archive isKindOfClass:[NSDictionary class]]) {
                if ([text length] == 0) text = PPDynTrimmedNonEmpty(PPDynString([archive objectForKey:@"title"]));
                self.bvid = PPDynString([archive objectForKey:@"bvid"]) ?: @"";
                self.aid = PPDynLongLong([archive objectForKey:@"aid"]);
                self.cid = PPDynLongLong([archive objectForKey:@"cid"]);
                self.cover = PPDynString([archive objectForKey:@"cover"]) ?: @"";
                self.duration = PPDynDurationFromText([archive objectForKey:@"duration_text"]);
                if (self.duration <= 0.0) self.duration = PPDynDurationFromText([archive objectForKey:@"duration"]);
                if ([self.bvid length] > 0) self.kind = 1;
            } else {
                NSMutableArray *urls = [NSMutableArray array];
                if ([draw isKindOfClass:[NSDictionary class]]) {
                    id items = [draw objectForKey:@"items"];
                    if (![items isKindOfClass:[NSArray class]]) items = [draw objectForKey:@"pics"];
                    PPDynCollectImageURLs(items, urls);
                    if ([text length] == 0) {
                        text = PPDynTrimmedNonEmpty(PPDynString([draw objectForKey:@"title"]));
                    }
                }
                if ([opus isKindOfClass:[NSDictionary class]]) {
                    PPDynCollectImageURLs([opus objectForKey:@"pics"], urls);
                    if ([text length] == 0) {
                        text = PPDynOpusText(opus);
                    }
                }
                if ([urls count] > 0) {
                    self.imageURLs = [urls copy];
                    self.kind = 2;
                }
            }
        }
        if ([text length] == 0) {
            NSDictionary *orig = [raw objectForKey:@"orig"];
            if ([orig isKindOfClass:[NSDictionary class]]) {
                NSDictionary *origMods = [orig objectForKey:@"modules"];
                NSDictionary *origDyn = [origMods isKindOfClass:[NSDictionary class]] ? [origMods objectForKey:@"module_dynamic"] : nil;
                NSDictionary *origDesc = [origDyn isKindOfClass:[NSDictionary class]] ? [origDyn objectForKey:@"desc"] : nil;
                NSString *origText = PPDynTrimmedNonEmpty(PPDynString([origDesc objectForKey:@"text"]));
                if ([origText length] == 0) origText = PPDynTrimmedNonEmpty(PPDynRichNodesText(origDesc));
                NSDictionary *origMajor = [origDyn isKindOfClass:[NSDictionary class]] ? [origDyn objectForKey:@"major"] : nil;
                if ([origText length] == 0 && [origMajor isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *origOpus = [origMajor objectForKey:@"opus"];
                    NSDictionary *origArch = [origMajor objectForKey:@"archive"];
                    if ([origOpus isKindOfClass:[NSDictionary class]]) origText = PPDynOpusText(origOpus);
                    else if ([origArch isKindOfClass:[NSDictionary class]]) origText = PPDynTrimmedNonEmpty(PPDynString([origArch objectForKey:@"title"]));
                }
                if ([origText length] > 0) {
                    text = [@"转发：" stringByAppendingString:origText];
                }
            }
        }
        // Keep empty string if genuinely no text exists so cell collapses cleanly.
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
    return [self fetchFeedWithOffset:offset type:@"all" error:error];
}

- (PPDynamicFeedResult *)fetchFeedWithURL:(NSString *)url params:(NSDictionary *)params fallbackOffset:(NSString *)offset error:(NSError **)error {
    PPDynamicFeedResult *result = [[PPDynamicFeedResult alloc] init];
    result.items = @[];
    result.offset = offset ?: @"";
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

- (PPDynamicFeedResult *)fetchFeedWithOffset:(NSString *)offset type:(NSString *)type error:(NSError **)error {
    NSString *useType = ([type isEqualToString:@"video"] || [type isEqualToString:@"article"]) ? type : @"all";
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/polymer/web-dynamic/v1/feed/all"];
    NSDictionary *params = @{
        @"type": useType,
        @"page": @1,
        @"offset": offset ?: @"",
        @"features": @"itemOpusStyle"
    };
    return [self fetchFeedWithURL:url params:params fallbackOffset:offset error:error];
}

- (PPDynamicFeedResult *)fetchSpaceFeedWithMid:(long long)mid offset:(NSString *)offset error:(NSError **)error {
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/polymer/web-dynamic/v1/feed/space"];
    NSDictionary *params = @{
        @"host_mid": @(mid),
        @"offset": offset ?: @"",
        @"features": @"itemOpusStyle"
    };
    return [self fetchFeedWithURL:url params:params fallbackOffset:offset error:error];
}
@end
