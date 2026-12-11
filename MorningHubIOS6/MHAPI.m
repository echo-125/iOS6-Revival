#import "MHAPI.h"
#import "MHLog.h"

#import <CommonCrypto/CommonDigest.h>

NSString *const MHUserAgent = @"MorningHub-iOS6/1.0";
NSString *const MHAPIErrorDomain = @"MHAPIErrorDomain";

@implementation MHAPI

static MHAPI *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHAPI class]) {
		if (gShared == nil) {
			gShared = [[MHAPI alloc] init];
			gShared.config = [MHConfig shared];
		}
		return gShared;
	}
}

- (MHConfig *)config
{
	if (_config == nil)
		_config = [MHConfig shared];
	return _config;
}

#pragma mark - request plumbing

// 所有请求的唯一出口：这里保证 https、UA、X-API-Key 三件事，别处不许绕过。
- (LNKRequest *)requestForPath:(NSString *)path query:(NSDictionary *)query
{
	NSString *urlString = [self.config absoluteURLStringForPath:path query:query];

	LNKRequest *r = [LNKRequest requestWithURL:urlString];
	r.timeout = 30;
	r.connectTimeout = 15;

	if (![urlString hasPrefix:@"https://"]) {
		// 契约要求全部 HTTPS；非 https 的 baseURL 是配置错误，不是可降级项。
		r.url = @"";
		return r;
	}

	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = MHUserAgent;
	headers[@"Accept"] = @"application/json";
	NSString *key = self.config.apiKey;
	if ([key length] > 0)
		headers[@"X-API-Key"] = key;
	r.headers = headers;

	return r;
}

- (NSError *)errorWithCode:(MHAPIErrorCode)code message:(NSString *)message
{
	return [NSError errorWithDomain:MHAPIErrorDomain code:code
		userInfo:@{NSLocalizedDescriptionKey: message ?: @"请求失败"}];
}

// 统一把「HTTP 状态 + 传输错误」压成一种 NSError；json 解析交给调用方。
- (NSError *)errorForResponse:(LNKResponse *)resp transport:(NSError *)err
{
	if (err != nil) {
		NSString *reason = nil;
		NSNumber *tlsCode = err.userInfo[LNKTLSErrorCodeKey];
		if (tlsCode != nil) {
			reason = err.userInfo[LNKTLSErrorReasonKey];
			return [NSError errorWithDomain:MHAPIErrorDomain code:MHAPIErrorCodeInsecureURL
				userInfo:@{NSLocalizedDescriptionKey: [NSString stringWithFormat:@"TLS 校验失败（%@）",
					reason ?: @"证书问题"], NSUnderlyingErrorKey: err}];
		}
		return err;
	}
	if (resp == nil)
		return [self errorWithCode:MHAPIErrorCodeNotConfigured message:@"没有收到响应"];

	switch (resp.statusCode) {
		case 200:
		case 202:
		case 206:
		case 304:
			return nil;
		case 400:
			return [self errorWithCode:MHAPIErrorCodeBadJSON message:@"请求参数格式错误"];
		case 401:
			return [self errorWithCode:MHAPIErrorCodeUnauthorized
				message:@"API Key 无效，请在设置页填入正确的 X-API-Key"];
		case 404:
			return [self errorWithCode:MHAPIErrorCodeNotFound message:@"该日期暂无数据"];
		case 409:
			return [self errorWithCode:MHAPIErrorCodeConflict
				message:@"资源冲突（可能已存在或任务正在运行）"];
		case 503:
			return [self errorWithCode:MHAPIErrorCodeServerBusy message:@"服务端监控采样器未启动"];
		default:
			return [self errorWithCode:MHAPIErrorCodeBadJSON
				message:[NSString stringWithFormat:@"服务端返回 HTTP %ld", (long)resp.statusCode]];
	}
}

- (NSDictionary *)jsonFromData:(NSData *)data error:(NSError **)outError
{
	if ([data length] == 0) {
		if (outError)
			*outError = [self errorWithCode:MHAPIErrorCodeBadJSON message:@"响应体为空"];
		return nil;
	}
	NSError *parseError = nil;
	id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseError];
	if (![obj isKindOfClass:[NSDictionary class]]) {
		if (outError)
			*outError = [self errorWithCode:MHAPIErrorCodeBadJSON
				message:parseError ? [parseError localizedDescription] : @"响应不是 JSON 对象"];
		return nil;
	}
	return (NSDictionary *)obj;
}

+ (NSString *)messageForError:(NSError *)error
{
	if (error == nil)
		return @"";
	if ([error.domain isEqualToString:MHAPIErrorDomain])
		return [error localizedDescription];

	NSNumber *tlsCode = error.userInfo[LNKTLSErrorCodeKey];
	if (tlsCode != nil)
		return [NSString stringWithFormat:@"TLS 错误：%@",
			error.userInfo[LNKTLSErrorReasonKey] ?: @"证书校验失败"];

	return [error localizedDescription];
}

#pragma mark - health

- (LNKTask *)fetchHealth:(MHJSONBlock)completion
{
	// /health 免鉴权，但仍然带 UA（服务端日志据此区分客户端）。
	NSString *urlString = [self.config absoluteURLStringForPath:@"/api/v1/health" query:nil];
	LNKRequest *r = [LNKRequest requestWithURL:urlString];
	r.timeout = 20;
	r.connectTimeout = 12;
	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = MHUserAgent;
	headers[@"Accept"] = @"application/json";
	if ([self.config.apiKey length] > 0)
		headers[@"X-API-Key"] = self.config.apiKey;
	r.headers = headers;

	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, fatal);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, jsonError);
	}];
}

#pragma mark - briefing

- (LNKTask *)requestBriefingAtPath:(NSString *)path etag:(NSString *)etag completion:(MHBriefingBlock)completion
{
	LNKRequest *r = [self requestForPath:path query:nil];
	if ([r.url length] == 0) {
		if (completion) completion(nil, nil, NO,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	if ([etag length] > 0) {
		NSMutableDictionary *headers = [r.headers mutableCopy];
		headers[@"If-None-Match"] = etag;
		r.headers = headers;
	}

	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, nil, NO, fatal);
			return;
		}

		NSString *newETag = [resp headerNamed:@"etag"];

		if (resp.statusCode == 304) {
			if (completion) completion(nil, newETag ?: etag, YES, nil);
			return;
		}

		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, newETag, NO, jsonError);
	}];
}

- (LNKTask *)fetchLatestBriefingWithETag:(NSString *)etag completion:(MHBriefingBlock)completion
{
	return [self requestBriefingAtPath:@"/api/v1/briefing/latest" etag:etag completion:completion];
}

- (LNKTask *)fetchBriefingForDate:(NSString *)date withETag:(NSString *)etag completion:(MHBriefingBlock)completion
{
	NSString *path = [NSString stringWithFormat:@"/api/v1/briefing/%@", date ?: @""];
	return [self requestBriefingAtPath:path etag:etag completion:completion];
}

- (LNKTask *)fetchArchiveWithinDays:(NSInteger)days completion:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/briefing/archive"
		query:@{@"days": @(days > 0 ? days : 14)}];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}

	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, fatal);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, jsonError);
	}];
}

#pragma mark - audio

- (LNKTask *)downloadAudioForDate:(NSString *)date
                           toPath:(NSString *)path
                       resumeFrom:(long long)offset
                         progress:(LNKProgressBlock)progress
                       completion:(void (^)(NSString *, NSError *))completion
{
	NSString *rawPath = [NSString stringWithFormat:@"/api/v1/briefing/audio/%@.mp3", date ?: @""];
	LNKRequest *r = [self requestForPath:rawPath query:nil];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	r.timeout = 300;          // 1.1 MB 音频在慢速 Wi-Fi 下也要留足
	r.connectTimeout = 15;

	return [[LNKClient sharedClient] downloadRequest:r toPath:path resumeFrom:offset
		progress:progress
		completion:^(NSString *savedPath, NSError *err) {
			if (completion) completion(savedPath, err);
		}];
}

// 带缓存破缓存的下载：URL 追加 ?v=<sha256 前 8 位>。
// 实测发现同一 URL 会被边缘缓存住旧内容，导致下载文件的 sha256/size 与
// /briefing/latest 里的元信息对不上；加上内容指纹后每次都拿到当前真实文件。
- (LNKTask *)downloadAudioForDate:(NSString *)date
                           toPath:(NSString *)path
                       resumeFrom:(long long)offset
                          version:(NSString *)version
                         progress:(LNKProgressBlock)progress
                       completion:(void (^)(NSString *, NSError *))completion
{
	NSMutableDictionary *query = [NSMutableDictionary dictionary];
	if ([version length] >= 8)
		query[@"v"] = [version substringToIndex:8];
	else if ([version length] > 0)
		query[@"v"] = version;

	NSString *rawPath = [NSString stringWithFormat:@"/api/v1/briefing/audio/%@.mp3", date ?: @""];
	LNKRequest *r = [self requestForPath:rawPath query:([query count] > 0 ? query : nil)];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	r.timeout = 300;
	r.connectTimeout = 15;

	return [[LNKClient sharedClient] downloadRequest:r toPath:path resumeFrom:offset
		progress:progress
		completion:^(NSString *savedPath, NSError *err) {
			if (completion) completion(savedPath, err);
		}];
}

+ (long long)fileSizeAtPath:(NSString *)path
{
	NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
	NSNumber *size = attrs[NSFileSize];
	return [size isKindOfClass:[NSNumber class]] ? [size longLongValue] : -1;
}

+ (NSString *)sha256OfFileAtPath:(NSString *)path
{
	// 设备上没有 shasum 可借用，校验全部在进程内算。
	NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:NULL];
	if (data == nil)
		return nil;

	unsigned char digest[CC_SHA256_DIGEST_LENGTH];
	if (CC_SHA256([data bytes], (CC_LONG)[data length], digest) == NULL)
		return nil;

	NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
	for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++)
		[hex appendFormat:@"%02x", digest[i]];
	return hex;
}

#pragma mark - rebuild

- (LNKTask *)triggerRebuildForDate:(NSString *)date completion:(MHJSONBlock)completion
{
	NSDictionary *query = ([date length] > 0) ? @{@"date": date} : nil;
	LNKRequest *r = [self writeRequestForPath:@"/api/v1/briefing/rebuild" query:query];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	r.method = LNKMethodPOST;
	r.body = [@"" dataUsingEncoding:NSUTF8StringEncoding];

	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, fatal);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, jsonError);
	}];
}

- (LNKTask *)fetchRebuildStatus:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/briefing/rebuild/status" query:nil];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}

	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, fatal);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, jsonError);
	}];
}

#pragma mark - monitor

- (LNKTask *)fetchMonitorStatus:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/monitor/status" query:nil];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	r.timeout = 20;

	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, fatal);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, jsonError);
	}];
}

#pragma mark - 写接口鉴权 + 通用发送

// 写接口统一加 Authorization: Bearer <adminApiKey ?: apiKey>。
- (LNKRequest *)writeRequestForPath:(NSString *)path query:(NSDictionary *)query
{
	LNKRequest *r = [self requestForPath:path query:query];
	if ([r.url length] == 0)
		return r;
	NSMutableDictionary *headers = [r.headers mutableCopy];
	NSString *admin = [self.config effectiveAdminKey];
	if ([admin length] > 0)
		headers[@"Authorization"] = [NSString stringWithFormat:@"Bearer %@", admin];
	headers[@"Content-Type"] = @"application/json";
	r.headers = headers;
	return r;
}

#pragma mark - 瞬时网络错误自动退避重试（仅 idempotent GET/HEAD）

- (BOOL)isTransientNetworkError:(NSError *)e
{
	if (e == nil)
		return NO;
	// 用户主动取消或 TLS 证书校验失败：绝不重试。
	if ([e.domain isEqualToString:LNKErrorDomain] &&
		(e.code == LNKErrorCodeCancelled || e.code == LNKErrorCodeTLS ||
		 e.code == LNKErrorCodeInvalidURL || e.code == LNKErrorCodeTooManyRedirects ||
		 e.code == LNKErrorCodeRedirectNotAllowed))
		return NO;
	if (e.userInfo[LNKTLSErrorCodeKey] != nil)
		return NO;
	if ([e.domain isEqualToString:LNKErrorDomain] &&
		(e.code == LNKErrorCodeTimeout || e.code == LNKErrorCodeTransport))
		return YES;
	NSString *d = [[e localizedDescription] lowercaseString];
	if ([d length] == 0)
		return NO;
	NSArray *keys = @[@"eof", @"reset", @"timed out", @"timeout", @"could not connect",
		@"connection", @"network", @"ssl", @"broken pipe", @"recv", @"send", @"curl"];
	for (NSString *k in keys)
		if ([d rangeOfString:k].location != NSNotFound)
			return YES;
	return NO;
}

// GET/HEAD 遇瞬时错误（TLS EOF / 连接重置 / 超时）最多重试 2 次：0.8s、1.8s。
// POST/PATCH 为写请求，绝不自动重试（避免重复投喂/重复重建）。
- (LNKTask *)sendRetriableRequest:(LNKRequest *)r completion:(LNKResponseDataBlock)completion
{
	return [self sendRetriableRequest:r retriesLeft:2 rootTask:nil completion:completion];
}

- (LNKTask *)sendRetriableRequest:(LNKRequest *)r
                       retriesLeft:(NSInteger)left
                          rootTask:(LNKTask *)rootTask
                        completion:(LNKResponseDataBlock)completion
{
	BOOL isRead = ([r.method isEqualToString:LNKMethodGET] ||
		[r.method isEqualToString:@"HEAD"]);
	__block LNKTask *task = nil;
	task = [[LNKClient sharedClient] sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		LNKTask *cancelCheck = rootTask ?: task;
		if ([cancelCheck isCancelled]) {
			if (completion)
				completion(resp, data, e ?: [NSError errorWithDomain:LNKErrorDomain
					code:LNKErrorCodeCancelled
					userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}]);
			return;
		}
		// LNKClient 在 curl 传输失败时仍会构造 LNKResponse（statusCode=0），
		// 因此必须用 (resp == nil || resp.statusCode == 0) 判定未收到 HTTP 响应。
		BOOL noHTTP = (resp == nil || resp.statusCode == 0);
		BOOL transient = (noHTTP && e != nil && [self isTransientNetworkError:e]);
		if (transient && isRead && left > 0) {
			NSTimeInterval delay = (left == 2) ? 0.8 : 1.8;
			MHLog(@"MHAPI 瞬时网络错误(%@)，%.1fs 后重试（剩 %ld 次）",
				[e localizedDescription], delay, (long)(left - 1));
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
					if ([cancelCheck isCancelled]) {
						if (completion)
							completion(nil, nil, [NSError errorWithDomain:LNKErrorDomain
								code:LNKErrorCodeCancelled
								userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}]);
						return;
					}
					[self sendRetriableRequest:r retriesLeft:left - 1
						rootTask:cancelCheck completion:completion];
				});
			return;
		}
		if (completion)
			completion(resp, data, e);
	}];
	return task;
}

- (LNKTask *)sendJSONRequest:(LNKRequest *)r completion:(MHJSONBlock)completion
{
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, fatal);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, jsonError);
	}];
}

#pragma mark - feeds

- (LNKTask *)fetchFeedSources:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/feeds/sources" query:nil];
	return [self sendJSONRequest:r completion:completion];
}

- (LNKTask *)fetchFeedEpisodesForSource:(NSString *)sourceId
                                  limit:(NSInteger)limit
                                 offset:(NSInteger)offset
                                   etag:(NSString *)etag
                             completion:(MHBriefingBlock)completion
{
	NSMutableDictionary *q = [NSMutableDictionary dictionary];
	if ([sourceId length] > 0) q[@"source_id"] = sourceId;
	q[@"limit"] = @(limit > 0 ? limit : 20);
	q[@"offset"] = @(offset > 0 ? offset : 0);

	LNKRequest *r = [self requestForPath:@"/api/v1/feeds/episodes" query:q];
	if ([r.url length] == 0) {
		if (completion) completion(nil, nil, NO,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	if ([etag length] > 0) {
		NSMutableDictionary *headers = [r.headers mutableCopy];
		headers[@"If-None-Match"] = etag;
		r.headers = headers;
	}
	return [self sendRetriableRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		NSError *fatal = [self errorForResponse:resp transport:e];
		if (fatal != nil) {
			if (completion) completion(nil, nil, NO, fatal);
			return;
		}
		NSString *newETag = [resp headerNamed:@"etag"];
		if (resp.statusCode == 304) {
			if (completion) completion(nil, newETag ?: etag, YES, nil);
			return;
		}
		NSError *jsonError = nil;
		NSDictionary *json = [self jsonFromData:data error:&jsonError];
		if (completion) completion(json, newETag, NO, jsonError);
	}];
}

- (LNKTask *)fetchFeedEpisodeWithId:(NSString *)episodeId
                    includeSegments:(BOOL)includeSegments
                         completion:(MHJSONBlock)completion
{
	NSDictionary *q = includeSegments ? @{@"include_segments": @1} : nil;
	NSString *path = [NSString stringWithFormat:@"/api/v1/feeds/episodes/%@", episodeId ?: @""];
	LNKRequest *r = [self requestForPath:path query:q];
	return [self sendJSONRequest:r completion:completion];
}

// etag 里带引号和非法字符，清洗成 URL 安全串再拼 ?v=，破边缘缓存。
static NSString *MHFeedCleanVersion(NSString *raw)
{
	if ([raw length] == 0)
		return @"";
	NSMutableString *out = [NSMutableString stringWithCapacity:[raw length]];
	NSCharacterSet *allowed = [NSCharacterSet alphanumericCharacterSet];
	for (NSUInteger i = 0; i < [raw length]; i++) {
		unichar c = [raw characterAtIndex:i];
		if ([allowed characterIsMember:c])
			[out appendFormat:@"%C", c];
	}
	return out;
}

- (LNKTask *)downloadFeedAudio:(NSString *)episodeId
                        toPath:(NSString *)path
                    resumeFrom:(long long)offset
                       version:(NSString *)version
                      progress:(LNKProgressBlock)progress
                    completion:(void (^)(NSString *, NSError *))completion
{
	NSString *clean = MHFeedCleanVersion(version);
	NSDictionary *q = [clean length] > 0 ? @{@"v": clean} : nil;
	NSString *rawPath = [NSString stringWithFormat:@"/api/v1/feeds/audio/%@.mp3", episodeId ?: @""];
	LNKRequest *r = [self requestForPath:rawPath query:q];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	r.timeout = 300;
	r.connectTimeout = 15;
	return [[LNKClient sharedClient] downloadRequest:r toPath:path resumeFrom:offset
		progress:progress
		completion:^(NSString *savedPath, NSError *err) {
			if (completion) completion(savedPath, err);
		}];
}

- (LNKTask *)triggerFeedsSync:(MHJSONBlock)completion
{
	LNKRequest *r = [self writeRequestForPath:@"/api/v1/feeds/sync" query:nil];
	r.method = LNKMethodPOST;
	r.body = [@"" dataUsingEncoding:NSUTF8StringEncoding];
	return [self sendJSONRequest:r completion:completion];
}

- (LNKTask *)fetchFeedsSyncStatus:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/feeds/sync/status" query:nil];
	return [self sendJSONRequest:r completion:completion];
}

- (LNKTask *)ingestFeedWithURL:(NSString *)url completion:(MHJSONBlock)completion
{
	LNKRequest *r = [self writeRequestForPath:@"/api/v1/feeds/ingest" query:nil];
	r.method = LNKMethodPOST;
	NSData *body = [NSJSONSerialization dataWithJSONObject:@{@"url": url ?: @""} options:0 error:NULL];
	r.body = body ?: [@"" dataUsingEncoding:NSUTF8StringEncoding];
	return [self sendJSONRequest:r completion:completion];
}

#pragma mark - service status

- (LNKTask *)fetchServiceStatus:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/service/status" query:nil];
	r.timeout = 20;
	return [self sendJSONRequest:r completion:completion];
}

#pragma mark - settings

- (LNKTask *)fetchSettings:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/settings" query:nil];
	return [self sendJSONRequest:r completion:completion];
}

- (LNKTask *)patchSettings:(NSDictionary *)patch completion:(MHJSONBlock)completion
{
	LNKRequest *r = [self writeRequestForPath:@"/api/v1/settings" query:nil];
	r.method = @"PATCH";
	NSData *body = [NSJSONSerialization dataWithJSONObject:patch ?: @{} options:0 error:NULL];
	r.body = body ?: [@"" dataUsingEncoding:NSUTF8StringEncoding];
	r.timeout = 25;
	return [self sendJSONRequest:r completion:completion];
}

- (LNKTask *)searchCities:(NSString *)query completion:(MHJSONBlock)completion
{
	LNKRequest *r = [self requestForPath:@"/api/v1/settings/cities"
		query:@{@"q": query ?: @""}];
	return [self sendJSONRequest:r completion:completion];
}

@end
