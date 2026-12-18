#import "PPVideoAPI.h"
#import "PPFeedAPI.h"
#import "PPAPIConstants.h"
#import "PPAppSigner.h"
#import "PPCookieStore.h"
#import "PPNetworkClient.h"
#import "PPQueryCodec.h"
#import "PPWbiSigner.h"
#ifdef ENABLE_AUTOTEST
#import "PPAutotestPerf.h"
#endif

static NSError *PPVideoError(NSInteger code, NSString *reason) {
    return [NSError errorWithDomain:@"com.piliplus.ios6.videoapi"
                              code:code
                          userInfo:@{NSLocalizedDescriptionKey: reason}];
}

static NSString *PPStringValue(id value) {
    if ([value isKindOfClass:[NSString class]]) return value;
    if ([value isKindOfClass:[NSNumber class]]) return [value stringValue];
    return nil;
}

static NSInteger PPIntegerValue(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value integerValue];
    if ([value isKindOfClass:[NSString class]]) return [value integerValue];
    return 0;
}

static long long PPLongLongValue(id value) {
    if ([value isKindOfClass:[NSNumber class]]) return [value longLongValue];
    if ([value isKindOfClass:[NSString class]]) return [value longLongValue];
    return 0;
}

static NSArray *PPQualityArray(id value) {
    if (![value isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *qualities = [NSMutableArray array];
    for (id item in value) {
        NSNumber *quality = nil;
        if ([item isKindOfClass:[NSNumber class]]) {
            quality = item;
        } else if ([item isKindOfClass:[NSString class]]) {
            quality = @([item integerValue]);
        }
        if (quality != nil && ![qualities containsObject:quality]) {
            [qualities addObject:quality];
        }
    }
    return qualities;
}

@interface PPVideoPageInfo ()
- (instancetype)initWithDictionary:(NSDictionary *)dictionary;
@end

@interface PPVideoViewInfo ()
- (instancetype)initWithDictionary:(NSDictionary *)dictionary bvid:(NSString *)bvid;
@end

@implementation PPVideoPageInfo

// v1.2.0: dimension {width,height,rotate}. rotate==1 means the stored frame is
// rotated 90 degrees, so display width/height are swapped. Valid portrait iff
// effective height > effective width (both > 0).
- (void)applyDimensionDictionary:(NSDictionary *)dimension {
    if (![dimension isKindOfClass:[NSDictionary class]]) return;
    NSInteger w = PPIntegerValue([dimension objectForKey:@"width"]);
    NSInteger h = PPIntegerValue([dimension objectForKey:@"height"]);
    NSInteger r = PPIntegerValue([dimension objectForKey:@"rotate"]);
    if (r != 0) {
        NSInteger t = w; w = h; h = t;
    }
    _dimensionWidth = w > 0 ? w : 0;
    _dimensionHeight = h > 0 ? h : 0;
    _dimensionRotate = r;
}

- (BOOL)isPortrait {
    return (_dimensionWidth > 0 && _dimensionHeight > 0 && _dimensionHeight > _dimensionWidth);
}

- (instancetype)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    if (self) {
        _pageIndex = PPIntegerValue([dictionary objectForKey:@"page"]);
        _cid = PPLongLongValue([dictionary objectForKey:@"cid"]);
        _duration = PPLongLongValue([dictionary objectForKey:@"duration"]);
        _part = [[dictionary objectForKey:@"part"] isKindOfClass:[NSString class]] ? [dictionary objectForKey:@"part"] : @"";
        [self applyDimensionDictionary:[dictionary objectForKey:@"dimension"]];
    }
    return self;
}

@end

@implementation PPVideoViewInfo

- (void)applyDimensionDictionary:(NSDictionary *)dimension {
    if (![dimension isKindOfClass:[NSDictionary class]]) return;
    NSInteger w = PPIntegerValue([dimension objectForKey:@"width"]);
    NSInteger h = PPIntegerValue([dimension objectForKey:@"height"]);
    NSInteger r = PPIntegerValue([dimension objectForKey:@"rotate"]);
    if (r != 0) {
        NSInteger t = w; w = h; h = t;
    }
    _dimensionWidth = w > 0 ? w : 0;
    _dimensionHeight = h > 0 ? h : 0;
    _dimensionRotate = r;
}

- (instancetype)initWithDictionary:(NSDictionary *)dictionary bvid:(NSString *)bvid {
    self = [super init];
    if (self) {
        _aid = PPLongLongValue([dictionary objectForKey:@"aid"]);
        _cid = PPLongLongValue([dictionary objectForKey:@"cid"]);
        _duration = (NSTimeInterval)PPLongLongValue([dictionary objectForKey:@"duration"]);
        _pubdate = PPLongLongValue([dictionary objectForKey:@"pubdate"]);
        _ctime = PPLongLongValue([dictionary objectForKey:@"ctime"]);
        _bvid = [bvid copy];
        _title = [[dictionary objectForKey:@"title"] isKindOfClass:[NSString class]] ? [dictionary objectForKey:@"title"] : @"";
        _pic = PPStringValue([dictionary objectForKey:@"pic"]) ?: @"";
        _desc = PPStringValue([dictionary objectForKey:@"desc"]) ?: @"";
        NSDictionary *owner = [dictionary objectForKey:@"owner"];
        if ([owner isKindOfClass:[NSDictionary class]]) {
            _ownerName = PPStringValue([owner objectForKey:@"name"]) ?: @"";
            _ownerFace = PPStringValue([owner objectForKey:@"face"]) ?: @"";
            _ownerMid = PPLongLongValue([owner objectForKey:@"mid"]);
        } else {
            _ownerName = @"";
            _ownerFace = @"";
            _ownerMid = 0;
        }
        NSDictionary *stat = [dictionary objectForKey:@"stat"];
        if ([stat isKindOfClass:[NSDictionary class]]) {
            _viewCount = PPLongLongValue([stat objectForKey:@"view"]);
            _likeCount = PPLongLongValue([stat objectForKey:@"like"]);
            _coinCount = PPLongLongValue([stat objectForKey:@"coin"]);
            _favoriteCount = PPLongLongValue([stat objectForKey:@"favorite"]);
            _replyCount = PPLongLongValue([stat objectForKey:@"reply"]);
        }
        NSMutableArray *parsedPages = [NSMutableArray array];
        id rawPages = [dictionary objectForKey:@"pages"];
        if ([rawPages isKindOfClass:[NSArray class]]) {
            for (id rawPage in rawPages) {
                if ([rawPage isKindOfClass:[NSDictionary class]]) {
                    PPVideoPageInfo *page = [[PPVideoPageInfo alloc] initWithDictionary:rawPage];
                    [parsedPages addObject:page];
                }
            }
        }
        _pages = [parsedPages copy];
        [self applyDimensionDictionary:[dictionary objectForKey:@"dimension"]];
        // Some responses only carry dimension on pages[i]; inherit the first
        // valid page dimension for the video-level fallback.
        if (_dimensionWidth <= 0 || _dimensionHeight <= 0) {
            for (PPVideoPageInfo *page in _pages) {
                if (page.dimensionWidth > 0 && page.dimensionHeight > 0) {
                    _dimensionWidth = page.dimensionWidth;
                    _dimensionHeight = page.dimensionHeight;
                    _dimensionRotate = page.dimensionRotate;
                    break;
                }
            }
        }
    }
    return self;
}

- (BOOL)isPortrait {
    return (_dimensionWidth > 0 && _dimensionHeight > 0 && _dimensionHeight > _dimensionWidth);
}

- (PPVideoPageInfo *)pageInfoForCID:(long long)cid {
    if (cid <= 0) return nil;
    for (PPVideoPageInfo *page in _pages) {
        if (page.cid == cid) return page;
    }
    return nil;
}

- (BOOL)isPagePortraitAtIndex:(NSInteger)index {
    if (index >= 0 && index < (NSInteger)[_pages count]) {
        PPVideoPageInfo *page = [_pages objectAtIndex:index];
        if (page.dimensionWidth > 0 && page.dimensionHeight > 0) return page.isPortrait;
    }
    return self.isPortrait;
}

@end

@interface PPVideoPlayRouteResult () {
    NSString *_routeName;
    NSString *_endpointPath;
    NSInteger _requestedQN;
    NSInteger _httpStatus;
    NSInteger _apiCode;
    NSString *_message;
    NSString *_format;
    NSInteger _quality;
    NSArray *_acceptQualities;
    NSInteger _durlCount;
    long long _firstSize;
    BOOL _isMP4;
    NSArray *_candidateURLs;
    NSInteger _videoCodecid;
    NSArray *_availableCodecs;
}
- (instancetype)initWithRoute:(NSString *)route endpoint:(NSString *)endpoint qn:(NSInteger)qn;
- (void)applyJSON:(id)json httpStatus:(NSInteger)httpStatus;
- (void)applyError:(NSError *)error;
@end

@implementation PPVideoPlayRouteResult

- (instancetype)initWithRoute:(NSString *)route endpoint:(NSString *)endpoint qn:(NSInteger)qn {
    self = [super init];
    if (self) {
        _routeName = [route copy];
        _endpointPath = [endpoint copy];
        _requestedQN = qn;
        _httpStatus = -1;
        _apiCode = -1;
        _message = [@"" copy];
        _format = [@"" copy];
        _quality = qn;
        _acceptQualities = @[];
        _candidateURLs = @[];
        _availableCodecs = @[];
    }
    return self;
}

- (NSString *)routeName { return _routeName; }
- (NSString *)endpointPath { return _endpointPath; }
- (NSInteger)requestedQN { return _requestedQN; }
- (NSInteger)httpStatus { return _httpStatus; }
- (NSInteger)apiCode { return _apiCode; }
- (NSString *)message { return _message; }
- (NSString *)format { return _format; }
- (NSInteger)quality { return _quality; }
- (NSArray *)acceptQualities { return _acceptQualities; }
- (NSInteger)durlCount { return _durlCount; }
- (long long)firstSize { return _firstSize; }
- (BOOL)isMP4 { return _isMP4; }
- (NSArray *)candidateURLs { return _candidateURLs; }
- (NSInteger)videoCodecid { return _videoCodecid; }
- (NSArray *)availableCodecs { return _availableCodecs; }

- (void)applyError:(NSError *)error {
    _httpStatus = -1;
    _apiCode = -1;
    _message = [NSString stringWithFormat:@"transport error %ld", (long)[error code]];
}

- (void)applyJSON:(id)json httpStatus:(NSInteger)httpStatus {
    _httpStatus = httpStatus;
    if (![json isKindOfClass:[NSDictionary class]]) {
        _message = [@"invalid JSON response" copy];
        return;
    }
    NSDictionary *root = (NSDictionary *)json;
    _apiCode = PPIntegerValue([root objectForKey:@"code"]);
    NSString *message = PPStringValue([root objectForKey:@"message"]);
    if ([message length] == 0) {
        message = PPStringValue([root objectForKey:@"msg"]);
    }
    _message = [message length] > 0 ? [message copy] : @"";
    NSDictionary *data = [root objectForKey:@"data"];
    if (![data isKindOfClass:[NSDictionary class]]) {
        data = root;
    }
    _format = [[PPStringValue([data objectForKey:@"format"]) lowercaseString] copy] ?: @"";
    _quality = PPIntegerValue([data objectForKey:@"quality"]);
    if (_quality == 0) {
        _quality = _requestedQN;
    }
    _acceptQualities = PPQualityArray([data objectForKey:@"accept_quality"]);
    _videoCodecid = PPIntegerValue([data objectForKey:@"video_codecid"]);

    NSMutableArray *codecs = [NSMutableArray array];
    if (_videoCodecid != 0) {
        [codecs addObject:[NSString stringWithFormat:@"codecid:%ld", (long)_videoCodecid]];
    }
    id supportFormats = [data objectForKey:@"support_formats"];
    if ([supportFormats isKindOfClass:[NSArray class]]) {
        for (id supportFormat in supportFormats) {
            if (![supportFormat isKindOfClass:[NSDictionary class]]) continue;
            NSString *codec = PPStringValue([supportFormat objectForKey:@"codecs"]);
            if ([codec length] > 0 && ![codecs containsObject:codec]) {
                [codecs addObject:codec];
            }
            NSNumber *quality = @(PPIntegerValue([supportFormat objectForKey:@"quality"]));
            if ([quality integerValue] > 0 && ![_acceptQualities containsObject:quality]) {
                NSMutableArray *qualities = [_acceptQualities mutableCopy];
                [qualities addObject:quality];
                _acceptQualities = [qualities copy];
            }
        }
    }
    _availableCodecs = [codecs copy];

    NSMutableArray *candidates = [NSMutableArray array];
    NSArray *durl = [data objectForKey:@"durl"];
    if ([durl isKindOfClass:[NSArray class]]) {
        _durlCount = (NSInteger)[durl count];
        // Only durl[0] plus its backup_url[] are mirrors of the same segment.
        // Additional durl entries are later timeline segments, NEVER mirrors.
        if ([durl count] > 0 && [[durl objectAtIndex:0] isKindOfClass:[NSDictionary class]]) {
            NSDictionary *segment = [durl objectAtIndex:0];
            _firstSize = PPLongLongValue([segment objectForKey:@"size"]);
            NSString *URL = PPStringValue([segment objectForKey:@"url"]);
            if ([URL length] > 0 && ![candidates containsObject:URL]) {
                [candidates addObject:URL];
            }
            id backups = [segment objectForKey:@"backup_url"];
            if ([backups isKindOfClass:[NSArray class]]) {
                for (id backup in backups) {
                    if ([backup isKindOfClass:[NSString class]] && [backup length] > 0 && ![candidates containsObject:backup]) {
                        [candidates addObject:backup];
                    }
                }
            }
        }
    }
    _candidateURLs = [candidates copy];

    NSString *firstURL = [candidates count] > 0 ? [candidates objectAtIndex:0] : nil;
    NSString *extension = [[[firstURL componentsSeparatedByString:@"?"] objectAtIndex:0] pathExtension];
    BOOL urlIsMP4 = ([[extension lowercaseString] isEqualToString:@"mp4"]);
    BOOL formatHasMP4 = ([_format rangeOfString:@"mp4"].location != NSNotFound);
    BOOL formatHasFLV = ([_format rangeOfString:@"flv"].location != NSNotFound);
    _isMP4 = (_durlCount > 0 && ((formatHasMP4 && !formatHasFLV) || urlIsMP4));
}

- (NSString *)compactSummary {
    NSMutableArray *qualityStrings = [NSMutableArray array];
    for (NSNumber *quality in _acceptQualities) {
        [qualityStrings addObject:[quality stringValue]];
    }
    return [NSString stringWithFormat:@"%@ qn=%ld actualQ=%ld http=%ld code=%ld fmt=%@ mp4=%d durl=%ld first=%lld q=[%@] codec=[%@]",
        _routeName, (long)_requestedQN, (long)_quality, (long)_httpStatus, (long)_apiCode,
        [_format length] > 0 ? _format : @"-", _isMP4 ? 1 : 0,
        (long)_durlCount, _firstSize,
        [qualityStrings componentsJoinedByString:@","],
        [_availableCodecs componentsJoinedByString:@","]];
}

@end

@interface PPVideoAPI () {
    NSLock *_playURLCacheLock;
    NSMutableDictionary *_playURLCache;
}
@end

@implementation PPVideoAPI

+ (instancetype)sharedAPI {
    static PPVideoAPI *sharedAPI = nil;
    @synchronized (self) {
        if (sharedAPI == nil) sharedAPI = [[PPVideoAPI alloc] init];
    }
    return sharedAPI;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _playURLCacheLock = [[NSLock alloc] init];
        _playURLCache = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (NSString *)playURLCacheKeyForBVID:(NSString *)bvid cid:(long long)cid qn:(NSInteger)qn {
    NSString *account = [[PPCookieStore sharedStore] activeAccountKey] ?: @"@anonymous";
    return [NSString stringWithFormat:@"%@|%lld|%ld|%@", bvid ?: @"", cid, (long)qn, account];
}

- (void)invalidatePlayURLCacheForBVID:(NSString *)bvid cid:(long long)cid qn:(NSInteger)qn {
    NSString *key = [self playURLCacheKeyForBVID:bvid cid:cid qn:qn];
    [_playURLCacheLock lock];
    [_playURLCache removeObjectForKey:key];
    [_playURLCacheLock unlock];
}

- (PPVideoViewInfo *)viewInfoForBVID:(NSString *)bvid error:(NSError **)error {
    if ([bvid length] == 0) {
        if (error != NULL) *error = PPVideoError(1, @"empty bvid");
        return nil;
    }
    NSError *signError = nil;
    NSDictionary *params = [[PPWbiSigner sharedSigner] signedParametersForParameters:@{@"bvid": bvid} error:&signError];
    if (params == nil) {
        if (error != NULL) *error = PPVideoError(2, @"WBI signing failed for view request");
        return nil;
    }
    PPNetworkClient *network = [PPNetworkClient sharedClient];
    [network prepare];
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/wbi/view"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [network GETJSONSynchronousURL:url parameters:params kind:PPNetworkRequestKindWeb timeout:20.0 statusCode:&status error:&requestError];
    if (requestError != nil || status < 200 || status >= 300 || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = PPVideoError(3, @"view request failed");
        return nil;
    }
    NSInteger apiCode = PPIntegerValue([(NSDictionary *)json objectForKey:@"code"]);
    NSDictionary *data = [(NSDictionary *)json objectForKey:@"data"];
    if (apiCode != 0 || ![data isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = PPVideoError(apiCode != 0 ? apiCode : 4, @"view API rejected request");
        return nil;
    }
    return [[PPVideoViewInfo alloc] initWithDictionary:data bvid:bvid];
}

- (PPVideoPlayRouteResult *)probeRoute:(NSString *)routeName
                              endpoint:(NSString *)endpoint
                            parameters:(NSDictionary *)parameters
                                  kind:(PPNetworkRequestKind)kind
                                    qn:(NSInteger)qn
                                   wbi:(BOOL)usesWBI
                                 error:(NSError **)error {
    PPVideoPlayRouteResult *result = [[PPVideoPlayRouteResult alloc] initWithRoute:routeName endpoint:endpoint qn:qn];
    NSDictionary *signedParameters = parameters;
    if (usesWBI) {
        NSError *signError = nil;
        signedParameters = [[PPWbiSigner sharedSigner] signedParametersForParameters:parameters error:&signError];
        if (signedParameters == nil) {
            NSError *finalError = PPVideoError(10, @"WBI signing failed");
            [result applyError:finalError];
            if (error != NULL) *error = finalError;
            return result;
        }
    } else {
        signedParameters = [[PPAppSigner sharedSigner] signedParametersForParameters:parameters];
    }
    PPNetworkClient *network = [PPNetworkClient sharedClient];
    [network prepare];
    NSString *url = [PPAPIBaseURL stringByAppendingString:endpoint];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [network GETJSONSynchronousURL:url parameters:signedParameters kind:kind timeout:20.0 statusCode:&status error:&requestError];
    if (requestError != nil) {
        [result applyError:requestError];
        if (error != NULL) *error = PPVideoError(11, @"playurl transport failed");
        return result;
    }
    [result applyJSON:json httpStatus:status];
    return result;
}

- (NSArray *)probePlayUrlsWithAid:(long long)aid
                              bvid:(NSString *)bvid
                               cid:(long long)cid
                                qn:(NSInteger)qn
                             error:(NSError **)error {
    if (cid <= 0 || (aid <= 0 && [bvid length] == 0)) {
        if (error != NULL) *error = PPVideoError(20, @"invalid video identifier");
        return @[];
    }

    NSString *cacheKey = [self playURLCacheKeyForBVID:bvid cid:cid qn:qn];
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    [_playURLCacheLock lock];
    NSDictionary *cachedEntry = [_playURLCache objectForKey:cacheKey];
    NSArray *cachedResults = nil;
    if ([[cachedEntry objectForKey:@"expires"] doubleValue] > now) cachedResults = [cachedEntry objectForKey:@"results"];
    else if (cachedEntry != nil) [_playURLCache removeObjectForKey:cacheKey];
    [_playURLCacheLock unlock];
    if ([cachedResults count] > 0) {
#ifdef ENABLE_AUTOTEST
        PPPerfTraceMark(@"playurl_cache_hit", [NSString stringWithFormat:@"qn=%ld cid=%lld", (long)qn, cid]);
#endif
        if (error != NULL) *error = nil;
        return cachedResults;
    }

    NSDictionary *common = @{
        @"bvid": bvid ?: @"",
        @"cid": @(cid),
        @"qn": @(qn),
        @"fnval": @1,
        @"fnver": @0,
        @"fourk": @0,
        @"gaia_source": @"pre-load",
        @"isGaiaAvoided": @YES,
        @"dm_img_list": @"[]",
        @"dm_img_str": PPRandomBase64String(16, 64),
        @"dm_cover_img_str": PPRandomBase64String(32, 128),
        @"dm_img_inter": @"{\"ds\":[],\"wh\":[0,0,0],\"of\":[0,0,0]}",
        @"web_location": @1315873
    };

    // P0-1: probe Route A (web wbi) and Route C (TV app) CONCURRENTLY. The single
    // LNK network thread multiplexes them via curl_multi, so wall time is ~max(A,C)
    // instead of A+B+C serial. Route B is a redundant html5 variant of A and is only
    // probed as a last-resort fallback when neither A nor C is playable.
    __block PPVideoPlayRouteResult *resultA = nil;
    __block PPVideoPlayRouteResult *resultC = nil;
    NSMutableDictionary *tvParams = [NSMutableDictionary dictionary];
    [tvParams setObject:@(aid) forKey:@"object_id"];
    [tvParams setObject:@(cid) forKey:@"cid"];
    [tvParams setObject:@(qn) forKey:@"qn"];
    [tvParams setObject:@0 forKey:@"protocol"];
    [tvParams setObject:@1 forKey:@"playurl_type"];
    [tvParams setObject:@"android" forKey:@"mobi_app"];
    [tvParams setObject:@"android" forKey:@"platform"];
    [tvParams setObject:[PPAppSigner appKey] forKey:@"actionKey"];
    [tvParams setObject:@1 forKey:@"is_proj"];
    NSString *accessKey = [[PPCookieStore sharedStore] accessKey];
    if ([accessKey length] > 0) {
        [tvParams setObject:accessKey forKey:@"access_key"];
        [tvParams setObject:accessKey forKey:@"mobile_access_key"];
    }
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        resultA = [self probeRoute:@"A" endpoint:@"/x/player/wbi/playurl" parameters:common kind:PPNetworkRequestKindWeb qn:qn wbi:YES error:NULL];
    });
    dispatch_group_async(group, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        resultC = [self probeRoute:@"C" endpoint:@"/x/tv/playurl" parameters:tvParams kind:PPNetworkRequestKindApp qn:qn wbi:NO error:NULL];
    });
    dispatch_group_wait(group, DISPATCH_TIME_FOREVER);
    NSMutableArray *results = [NSMutableArray arrayWithCapacity:3];
    if (resultA != nil) [results addObject:resultA];
    if (resultC != nil) [results addObject:resultC];
    BOOL anyPlayable = NO;
    for (PPVideoPlayRouteResult *r in results) { if ([[self class] isPlayableRoute:r]) { anyPlayable = YES; break; } }
    if (!anyPlayable) {
        NSMutableDictionary *html5Params = [common mutableCopy];
        [html5Params setObject:@"html5" forKey:@"platform"];
        [html5Params setObject:@1 forKey:@"high_quality"];
        PPVideoPlayRouteResult *resultB = [self probeRoute:@"B" endpoint:@"/x/player/wbi/playurl" parameters:html5Params kind:PPNetworkRequestKindWeb qn:qn wbi:YES error:NULL];
        if (resultB != nil) [results addObject:resultB];
    }
    if (anyPlayable) {
        NSArray *immutable = [results copy];
        [_playURLCacheLock lock];
        [_playURLCache setObject:@{@"expires": @(now + 600.0), @"results": immutable} forKey:cacheKey];
        if ([_playURLCache count] > 32) {
            NSArray *keys = [_playURLCache allKeys];
            for (NSString *key in keys) {
                if ([_playURLCache count] <= 24) break;
                NSDictionary *entry = [_playURLCache objectForKey:key];
                if ([[entry objectForKey:@"expires"] doubleValue] <= now || ![key isEqualToString:cacheKey]) [_playURLCache removeObjectForKey:key];
            }
        }
        [_playURLCacheLock unlock];
    }
    if (error != NULL) *error = nil;
    return [results copy];
}

- (NSArray *)relatedVideosForBVID:(NSString *)bvid error:(NSError **)error {
    if ([bvid length] == 0) {
        if (error != NULL) *error = PPVideoError(30, @"empty bvid");
        return @[];
    }
    NSString *url = [PPAPIBaseURL stringByAppendingString:@"/x/web-interface/archive/related"];
    NSInteger status = -1;
    NSError *requestError = nil;
    id json = [[PPNetworkClient sharedClient] GETJSONSynchronousURL:url
                                                       parameters:@{@"bvid": bvid}
                                                             kind:PPNetworkRequestKindWeb
                                                          timeout:20.0
                                                       statusCode:&status
                                                            error:&requestError];
    if (requestError != nil || ![json isKindOfClass:[NSDictionary class]]) {
        if (error != NULL) *error = PPVideoError(31, @"related request failed");
        return @[];
    }
    NSInteger code = PPIntegerValue([(NSDictionary *)json objectForKey:@"code"]);
    id data = [(NSDictionary *)json objectForKey:@"data"];
    if (code != 0 || ![data isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *items = [NSMutableArray array];
    for (id raw in data) {
        if (![raw isKindOfClass:[NSDictionary class]]) continue;
        PPFeedVideoItem *item = [[PPFeedVideoItem alloc] initWithDictionary:raw searchShape:NO];
        if ([item.bvid length] > 0) [items addObject:item];
    }
    return [items copy];
}

+ (BOOL)isPlayableRoute:(PPVideoPlayRouteResult *)result {
    if (result == nil) return NO;
    return (result.apiCode == 0 && result.durlCount == 1 && result.isMP4 && [result.candidateURLs count] > 0);
}

- (PPVideoPlayRouteResult *)playableRouteFromResults:(NSArray *)results
                                      preferredOrder:(NSArray *)routeNames
                                           excluding:(NSSet *)excludedRouteNames {
    for (NSString *name in routeNames) {
        if ([excludedRouteNames containsObject:name]) continue;
        for (PPVideoPlayRouteResult *result in results) {
            if (![result.routeName isEqualToString:name]) continue;
            if ([[self class] isPlayableRoute:result]) return result;
        }
    }
    return nil;
}

@end
