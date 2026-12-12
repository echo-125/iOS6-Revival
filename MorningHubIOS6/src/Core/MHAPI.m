#import "MHAPI.h"
#import "MHLog.h"

#import <CommonCrypto/CommonDigest.h>

NSString *const MHUserAgent = @"MorningHub-iOS6/1.0.1";
NSString *const MHAPIErrorDomain = @"MHAPIErrorDomain";

// v1.0.1：User-Agent 动态取 Info.plist 的 CFBundleShortVersionString，
// 避免 Info.plist / control / 二进制里的 UA 三处版本漂移。
static NSString *MHUserAgentString(void)
{
	NSString *v = [[[NSBundle mainBundle] infoDictionary]
		objectForKey:@"CFBundleShortVersionString"];
	if ([v length] == 0)
		v = @"1.0.1";
	return [NSString stringWithFormat:@"MorningHub-iOS6/%@", v];
}

@interface MHAPI ()
- (void)applyCommonHeadersToRequest:(LNKRequest *)r;
- (LNKRequest *)requestForPath:(NSString *)path query:(NSDictionary *)query;
- (LNKRequest *)audioRequestForServedURL:(NSString *)servedURL fallbackPath:(NSString *)fallbackPath;
- (void)applyResumeHeadersToRequest:(LNKRequest *)r etag:(NSString *)etag resumeFrom:(long long)offset;
- (LNKTask *)downloadRequest:(LNKRequest *)r toPath:(NSString *)path resumeFrom:(long long)offset
                    progress:(LNKProgressBlock)progress
                  completion:(void (^)(NSString *, NSError *))completion;
- (BOOL)isCertificateTLSFailure:(NSError *)e;
- (BOOL)isTransientNetworkError:(NSError *)e;
- (BOOL)shouldRetryStatus:(NSInteger)status method:(NSString *)method retriesLeft:(NSInteger)left;
- (NSString *)logPathForRequest:(LNKRequest *)r;
- (void)logRequestFinished:(LNKRequest *)r response:(LNKResponse *)resp error:(NSError *)e
                     start:(NSTimeInterval)start retries:(NSInteger)retries;
- (LNKTask *)sendRetriableRequest:(LNKRequest *)r completion:(LNKResponseDataBlock)completion;
- (LNKTask *)sendRetriableRequest:(LNKRequest *)r retriesLeft:(NSInteger)left
                         rootTask:(LNKTask *)rootTask startTime:(NSTimeInterval)start
                          retries:(NSInteger)retries completion:(LNKResponseDataBlock)completion;
- (LNKTask *)sendJSONRequest:(LNKRequest *)r completion:(MHJSONBlock)completion;
@end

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

+ (NSString *)userAgentString
{
	return MHUserAgentString();
}

- (MHConfig *)config
{
	if (_config == nil)
		_config = [MHConfig shared];
	return _config;
}

#pragma mark - request plumbing

// 所有请求共用的鉴权/身份头。只在这里写一次，避免各请求漂移。
- (void)applyCommonHeadersToRequest:(LNKRequest *)r
{
	NSMutableDictionary *headers = [NSMutableDictionary dictionary];
	headers[@"User-Agent"] = MHUserAgentString();
	headers[@"Accept"] = @"application/json";
	NSString *key = self.config.apiKey;
	if ([key length] > 0)
		headers[@"X-API-Key"] = key;
	r.headers = headers;
}

// 所有请求的唯一出口：这里保证 https、UA、X-API-Key 三件事，别处不许绕过。
- (LNKRequest *)requestForPath:(NSString *)path query:(NSDictionary *)query
{
	NSString *urlString = [self.config absoluteURLStringForPath:path query:query];

	LNKRequest *r = [LNKRequest requestWithURL:urlString];
	r.timeout = 20;          // v1.0.1：普通 JSON 由 30s 收紧到 20s（音频下载单独 300s）
	r.connectTimeout = 15;

	if (![urlString hasPrefix:@"https://"]) {
		// 契约要求全部 HTTPS；非 https 的 baseURL 是配置错误，不是可降级项。
		r.url = @"";
		return r;
	}

	[self applyCommonHeadersToRequest:r];
	return r;
}

// v1.0.1：下载请求按服务端返回的 audio.url 拼地址，为空才回退固定路径。
// servedURL 可能是相对路径（/api/v1/...），也可能是绝对 URL。
- (LNKRequest *)audioRequestForServedURL:(NSString *)servedURL
                            fallbackPath:(NSString *)fallbackPath
{
	NSString *urlString = nil;
	if ([servedURL length] > 0) {
		if ([servedURL hasPrefix:@"https://"] || [servedURL hasPrefix:@"http://"]) {
			urlString = servedURL;
		} else {
			NSString *p = [servedURL hasPrefix:@"/"] ? servedURL
				: [@"/" stringByAppendingString:servedURL];
			urlString = [self.config absoluteURLStringForPath:p query:nil];
		}
	} else if ([fallbackPath length] > 0) {
		urlString = [self.config absoluteURLStringForPath:fallbackPath query:nil];
	}

	LNKRequest *r = [LNKRequest requestWithURL:urlString ?: @""];
	r.timeout = 300;         // 1–5 MB 音频在慢速 Wi-Fi 下留足
	r.connectTimeout = 15;

	if (![urlString hasPrefix:@"https://"]) {
		r.url = @"";
		return r;
	}

	[self applyCommonHeadersToRequest:r];
	return r;
}

// v1.0.1：续传时若已有强 ETag，注入 If-Range。弱 ETag（W/"..."）不能用于
// If-Range（RFC 7233 要求强校验器），会被服务端忽略退回 200，因此跳过。
- (void)applyResumeHeadersToRequest:(LNKRequest *)r
                               etag:(NSString *)etag
                         resumeFrom:(long long)offset
{
	if (r == nil || offset <= 0 || [etag length] == 0)
		return;
	NSString *t = [etag stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([t length] == 0 || [t hasPrefix:@"W/"] || [t hasPrefix:@"w/"])
		return;
	if (![t hasPrefix:@"\""])
		t = [NSString stringWithFormat:@"\"%@\"", t];
	[r setHeader:t forName:@"If-Range"];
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
	[self applyCommonHeadersToRequest:r];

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
	return [self downloadAudioForDate:date toPath:path resumeFrom:offset
		servedURL:nil etag:nil progress:progress completion:completion];
}

// v1.0.1：优先用服务端返回的 audio.url（servedURL），为空回退固定路径；
// 续传且 etag 为强 ETag 时注入 If-Range。不再拼 ?v= 破缓存参数。
- (LNKTask *)downloadAudioForDate:(NSString *)date
                           toPath:(NSString *)path
                       resumeFrom:(long long)offset
                        servedURL:(NSString *)servedURL
                            etag:(NSString *)etag
                         progress:(LNKProgressBlock)progress
                       completion:(void (^)(NSString *, NSError *))completion
{
	NSString *fallback = [NSString stringWithFormat:@"/api/v1/briefing/audio/%@.mp3", date ?: @""];
	LNKRequest *r = [self audioRequestForServedURL:servedURL fallbackPath:fallback];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	[self applyResumeHeadersToRequest:r etag:etag resumeFrom:offset];
	return [self downloadRequest:r toPath:path resumeFrom:offset
		progress:progress completion:completion];
}

// 统一的下载执行入口，附带一行结构化诊断日志（不含密钥）。
- (LNKTask *)downloadRequest:(LNKRequest *)r
                      toPath:(NSString *)path
                  resumeFrom:(long long)offset
                    progress:(LNKProgressBlock)progress
                  completion:(void (^)(NSString *, NSError *))completion
{
	NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
	return [[LNKClient sharedClient] downloadRequest:r toPath:path resumeFrom:offset
		progress:progress
		completion:^(NSString *savedPath, NSError *err) {
			double ms = ([NSDate timeIntervalSinceReferenceDate] - start) * 1000.0;
			MHLog(@"MHAPI DOWNLOAD %@ resume=%lld rc=%@ size=%lld elapsed=%.0fms",
				[self logPathForRequest:r], offset, err ? @"fail" : @"ok",
				savedPath ? [MHAPI fileSizeAtPath:savedPath] : (long long)-1, ms);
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

// v1.0.1：重试上限 3 次，间隔 1s → 2s → 4s。
static const NSInteger MHAPIMaxRetries = 3;

// 证书校验失败 / 主机名不匹配 / CA 不可信等安全类 TLS 错误：永不重试。
- (BOOL)isCertificateTLSFailure:(NSError *)e
{
	if (e == nil || ![e.domain isEqualToString:LNKErrorDomain])
		return NO;
	NSNumber *tls = e.userInfo[LNKTLSErrorCodeKey];
	if ([tls isKindOfClass:[NSNumber class]])
		return ([tls integerValue] != LNKTLSErrorNone);
	return NO;
}

- (BOOL)isTransientNetworkError:(NSError *)e
{
	if (e == nil)
		return NO;
	if ([e.domain isEqualToString:LNKErrorDomain]) {
		// 用户主动取消 / URL 非法 / 重定向异常：绝不重试。
		if (e.code == LNKErrorCodeCancelled ||
			e.code == LNKErrorCodeInvalidURL ||
			e.code == LNKErrorCodeTooManyRedirects ||
			e.code == LNKErrorCodeRedirectNotAllowed)
			return NO;
		// 证书类 TLS 错误（安全）：绝不重试。
		if ([self isCertificateTLSFailure:e])
			return NO;
		// LNK 只在证书校验失败时产出 LNKErrorCodeTLS；握手阶段 EOF / 连接重置
		// （UNEXPECTED_EOF_WHILE_READING / SSL_ERROR_SYSCALL / CURLE_RECV_ERROR /
		//  CURLE_GOT_NOTHING / CURLE_SSL_CONNECT_ERROR）会被映射成 Transport。
		// 此分支放行「TLS 码但无证书分类」的握手断连，允许重试。
		if (e.code == LNKErrorCodeTLS)
			return YES;
		if (e.code == LNKErrorCodeTimeout || e.code == LNKErrorCodeTransport)
			return YES;
	}
	NSString *d = [[e localizedDescription] lowercaseString];
	if ([d length] == 0)
		return NO;
	NSArray *keys = @[@"eof", @"reset", @"timed out", @"timeout", @"could not connect",
		@"connection", @"network", @"ssl connect", @"got nothing", @"broken pipe",
		@"recv", @"send"];
	for (NSString *k in keys)
		if ([d rangeOfString:k].location != NSNotFound)
			return YES;
	return NO;
}

// 5xx（尤其 502/503/504）在 GET/HEAD 下可退避重试；写接口与全部 4xx 一律不重试。
- (BOOL)shouldRetryStatus:(NSInteger)status method:(NSString *)method retriesLeft:(NSInteger)left
{
	if (left <= 0)
		return NO;
	BOOL isRead = ([method isEqualToString:LNKMethodGET] || [method isEqualToString:@"HEAD"]);
	if (!isRead)
		return NO;
	return (status >= 500 && status <= 599);
}

#pragma mark - 结构化请求日志（不含密钥）

- (NSString *)logPathForRequest:(LNKRequest *)r
{
	NSURL *u = [NSURL URLWithString:r.url ?: @""];
	NSString *p = [u path];
	return [p length] > 0 ? p : (r.url ?: @"-");
}

- (void)logRequestFinished:(LNKRequest *)r
                  response:(LNKResponse *)resp
                     error:(NSError *)e
                     start:(NSTimeInterval)start
                   retries:(NSInteger)retries
{
	NSInteger status = resp ? resp.statusCode : (e ? -1 : 0);
	double ms = ([NSDate timeIntervalSinceReferenceDate] - start) * 1000.0;
	MHLog(@"MHAPI %@ %@ status=%ld elapsed=%.0fms retries=%ld",
		r.method ?: @"GET", [self logPathForRequest:r], (long)status, ms, (long)retries);
}

- (LNKTask *)sendRetriableRequest:(LNKRequest *)r completion:(LNKResponseDataBlock)completion
{
	NSTimeInterval start = [NSDate timeIntervalSinceReferenceDate];
	return [self sendRetriableRequest:r retriesLeft:MHAPIMaxRetries rootTask:nil
		startTime:start retries:0 completion:completion];
}

- (LNKTask *)sendRetriableRequest:(LNKRequest *)r
                      retriesLeft:(NSInteger)left
                         rootTask:(LNKTask *)rootTask
                        startTime:(NSTimeInterval)start
                          retries:(NSInteger)retries
                       completion:(LNKResponseDataBlock)completion
{
	BOOL isRead = ([r.method isEqualToString:LNKMethodGET] ||
		[r.method isEqualToString:@"HEAD"]);
	__block LNKTask *task = nil;
	task = [[LNKClient sharedClient] sendRequest:r completion:^(LNKResponse *resp, NSData *data, NSError *e) {
		LNKTask *cancelCheck = rootTask ?: task;
		if ([cancelCheck isCancelled]) {
			[self logRequestFinished:r response:resp error:e start:start retries:retries];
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
		NSInteger status = resp ? resp.statusCode : 0;
		BOOL retryStatus = (resp != nil &&
			[self shouldRetryStatus:status method:r.method retriesLeft:left]);
		if (isRead && left > 0 && (transient || retryStatus)) {
			// 1s → 2s → 4s
			NSTimeInterval delay = (NSTimeInterval)(1 << (MHAPIMaxRetries - left));
			NSString *why = transient
				? [e localizedDescription]
				: [NSString stringWithFormat:@"HTTP %ld", (long)status];
			MHLog(@"MHAPI %@ %@ 可重试(%@)，%.0fs 后重试（剩 %ld 次）",
				r.method ?: @"GET", [self logPathForRequest:r], why, delay, (long)(left - 1));
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
					if ([cancelCheck isCancelled]) {
						[self logRequestFinished:r response:nil error:nil start:start retries:retries];
						if (completion)
							completion(nil, nil, [NSError errorWithDomain:LNKErrorDomain
								code:LNKErrorCodeCancelled
								userInfo:@{NSLocalizedDescriptionKey: @"cancelled"}]);
						return;
					}
					[self sendRetriableRequest:r retriesLeft:left - 1
						rootTask:cancelCheck startTime:start retries:retries + 1
						completion:completion];
				});
			return;
		}
		[self logRequestFinished:r response:resp error:e start:start retries:retries];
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

- (LNKTask *)downloadFeedAudio:(NSString *)episodeId
                        toPath:(NSString *)path
                    resumeFrom:(long long)offset
                     servedURL:(NSString *)servedURL
                         etag:(NSString *)etag
                      progress:(LNKProgressBlock)progress
                    completion:(void (^)(NSString *, NSError *))completion
{
	NSString *fallback = [NSString stringWithFormat:@"/api/v1/feeds/audio/%@.mp3", episodeId ?: @""];
	LNKRequest *r = [self audioRequestForServedURL:servedURL fallbackPath:fallback];
	if ([r.url length] == 0) {
		if (completion) completion(nil,
			[self errorWithCode:MHAPIErrorCodeInsecureURL message:@"服务器地址必须是 https://"]);
		return nil;
	}
	[self applyResumeHeadersToRequest:r etag:etag resumeFrom:offset];
	return [self downloadRequest:r toPath:path resumeFrom:offset
		progress:progress completion:completion];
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
