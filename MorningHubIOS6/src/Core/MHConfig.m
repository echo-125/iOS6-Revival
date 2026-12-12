#import "MHConfig.h"

#import <CoreFoundation/CoreFoundation.h>

NSString *const MHConfigDirectory = @"/var/mobile/Library/Application Support/MorningHub";
NSString *const MHConfigPath = @"/var/mobile/Library/Application Support/MorningHub/config.plist";
NSString *const MHAudioCacheDirectory = @"/var/mobile/Library/Caches/MorningHub/audio";
NSString *const MHBriefingCacheDirectory = @"/var/mobile/Library/Caches/MorningHub/briefing";
NSString *const MHBriefingCachePath = @"/var/mobile/Library/Caches/MorningHub/briefing-latest.json";

// 后端地址**不写进源码**：真实值由 scripts/push_config.sh 写入
// /var/mobile/Library/Application Support/MorningHub/config.plist。
// 留空是有意的——这样 -isConfigured 会正确返回 NO，界面提示「未配置」，
// 而不是拿一个占位域名去发请求（那只会得到一堆 DNS 失败）。
// 本机真实域名见 AGENT.md §19（该文件不入版本库）。
NSString *const MHDefaultBaseURL = @"";

// v1.0.1：严格 percent-encoding。旧的 stringByAddingPercentEscapesUsingEncoding
// 不转义 & + = ? # % 等保留字符，城市名/搜索词含这些字符时会拼坏 query。
static NSString *MHEscapeQueryValue(NSString *value)
{
	NSString *s = [value isKindOfClass:[NSString class]] ? value : [value description];
	if (s == nil)
		return @"";
	CFStringRef original = (__bridge CFStringRef)s;
	CFStringRef escaped = CFURLCreateStringByAddingPercentEscapes(
		NULL, original, NULL,
		CFSTR("!*'();:@&=+$,/?%#[] "),
		kCFStringEncodingUTF8);
	return escaped ? (__bridge_transfer NSString *)escaped : s;
}

#pragma mark - MHAlarmConfig

@implementation MHAlarmConfig

+ (instancetype)defaultConfig
{
	MHAlarmConfig *c = [[MHAlarmConfig alloc] init];
	c.enabled = NO;
	c.hour = 7;
	c.minute = 0;
	c.weekdays = @[@1, @2, @3, @4, @5];   // 工作日
	c.fadeIn = YES;
	return c;
}

- (id)copyWithZone:(NSZone *)zone
{
	MHAlarmConfig *c = [[MHAlarmConfig allocWithZone:zone] init];
	c.enabled = _enabled;
	c.hour = _hour;
	c.minute = _minute;
	c.weekdays = [_weekdays copy];
	c.fadeIn = _fadeIn;
	return c;
}

- (NSDate *)nextFireDateFrom:(NSDate *)now
{
	NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
	NSDateComponents *base = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit |
		NSDayCalendarUnit | NSWeekdayCalendarUnit) fromDate:now];

	// 往后最多找 8 天，覆盖「今天的时间已过 + 本周该星期已过」两种情况。
	for (NSInteger offset = 0; offset <= 8; offset++) {
		NSDate *candidateDay = [cal dateFromComponents:base];
		if (offset > 0) {
			NSDateComponents *add = [[NSDateComponents alloc] init];
			add.day = offset;
			candidateDay = [cal dateByAddingComponents:add toDate:candidateDay options:0];
		}

		NSDateComponents *dayParts = [cal components:NSWeekdayCalendarUnit fromDate:candidateDay];
		NSInteger weekdayIndex = dayParts.weekday - 1;   // 0 = 周日

		if (![_weekdays containsObject:@(weekdayIndex)])
			continue;

		NSDateComponents *fire = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit |
			NSDayCalendarUnit) fromDate:candidateDay];
		fire.hour = _hour;
		fire.minute = _minute;
		fire.second = 0;

		NSDate *fireDate = [cal dateFromComponents:fire];
		if ([fireDate timeIntervalSinceDate:now] > 0)
			return fireDate;
	}

	return nil;
}

- (NSString *)weekdaySummary
{
	NSArray *all = @[@0, @1, @2, @3, @4, @5, @6];
	if ([_weekdays count] == 0)
		return @"不重复";
	if ([_weekdays isEqualToArray:@[@1, @2, @3, @4, @5]])
		return @"工作日";
	if ([_weekdays isEqualToArray:all])
		return @"每天";

	NSArray *names = @[@"日", @"一", @"二", @"三", @"四", @"五", @"六"];
	NSMutableArray *parts = [NSMutableArray array];
	for (NSNumber *n in [[_weekdays sortedArrayUsingSelector:@selector(compare:)] copy]) {
		NSInteger idx = [n integerValue];
		if (idx >= 0 && idx < [names count])
			[parts addObject:names[idx]];
	}
	return [NSString stringWithFormat:@"周%@", [parts componentsJoinedByString:@"、"]];
}

@end

#pragma mark - MHConfig

@implementation MHConfig

static MHConfig *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHConfig class]) {
		if (gShared == nil)
			gShared = [self loadFromDisk];
		return gShared;
	}
}

+ (instancetype)reload
{
	@synchronized([MHConfig class]) {
		gShared = [self loadFromDisk];
		return gShared;
	}
}

+ (instancetype)loadFromDisk
{
	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:MHConfigPath];
	MHConfig *c = [[MHConfig alloc] init];
	c.baseURL = MHDefaultBaseURL;
	c.apiKey = @"";
	c.adminApiKey = @"";
	c.monitorIntervalSec = 30;
	c.alarmConfig = [MHAlarmConfig defaultConfig];

	if (![dict isKindOfClass:[NSDictionary class]])
		return c;

	NSString *base = dict[@"baseURL"];
	if ([base isKindOfClass:[NSString class]] && [base length] > 0)
		c.baseURL = base;
	NSString *key = dict[@"apiKey"];
	if ([key isKindOfClass:[NSString class]])
		c.apiKey = key;
	NSString *admin = dict[@"adminApiKey"];
	if ([admin isKindOfClass:[NSString class]])
		c.adminApiKey = admin;
	NSNumber *interval = dict[@"monitorIntervalSec"];
	if ([interval isKindOfClass:[NSNumber class]])
		c.monitorIntervalSec = [interval integerValue];

	NSDictionary *alarm = dict[@"alarmConfig"];
	if ([alarm isKindOfClass:[NSDictionary class]]) {
		MHAlarmConfig *a = [MHAlarmConfig defaultConfig];
		if ([alarm[@"enabled"] isKindOfClass:[NSNumber class]])
			a.enabled = [alarm[@"enabled"] boolValue];
		if ([alarm[@"hour"] isKindOfClass:[NSNumber class]])
			a.hour = [alarm[@"hour"] integerValue];
		if ([alarm[@"minute"] isKindOfClass:[NSNumber class]])
			a.minute = [alarm[@"minute"] integerValue];
		if ([alarm[@"fadeIn"] isKindOfClass:[NSNumber class]])
			a.fadeIn = [alarm[@"fadeIn"] boolValue];
		if ([alarm[@"weekdays"] isKindOfClass:[NSArray class]])
			a.weekdays = alarm[@"weekdays"];
		c.alarmConfig = a;
	}

	return c;
}

- (BOOL)isConfigured
{
	return ([_baseURL length] > 0 && [_apiKey length] > 0);
}

- (NSString *)effectiveAdminKey
{
	return ([_adminApiKey length] > 0) ? _adminApiKey : _apiKey;
}

- (NSDictionary *)dictionaryRepresentation
{
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	d[@"baseURL"] = _baseURL ?: MHDefaultBaseURL;
	d[@"apiKey"] = _apiKey ?: @"";
	d[@"adminApiKey"] = _adminApiKey ?: @"";
	d[@"monitorIntervalSec"] = @(_monitorIntervalSec);
	d[@"alarmConfig"] = @{
		@"enabled": @(_alarmConfig.enabled),
		@"hour": @(_alarmConfig.hour),
		@"minute": @(_alarmConfig.minute),
		@"weekdays": _alarmConfig.weekdays ?: @[],
		@"fadeIn": @(_alarmConfig.fadeIn)
	};
	return d;
}

- (BOOL)save
{
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:MHConfigDirectory])
		[fm createDirectoryAtPath:MHConfigDirectory withIntermediateDirectories:YES attributes:nil error:NULL];

	BOOL ok = [[self dictionaryRepresentation] writeToFile:MHConfigPath atomically:YES];
	// 只有 mobile 自己可读：文件里有 API Key。
	[[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0600}
		ofItemAtPath:MHConfigPath error:NULL];
	return ok;
}

- (NSString *)maskedAPIKey
{
	if ([_apiKey length] == 0)
		return @"未配置";
	if ([_apiKey length] <= 8)
		return @"已配置";
	return [NSString stringWithFormat:@"%@…%@", [_apiKey substringToIndex:4],
		[_apiKey substringFromIndex:[_apiKey length] - 4]];
}

- (NSString *)maskedAdminKey
{
	if ([_adminApiKey length] == 0)
		return @"未配置（回退 API Key）";
	if ([_adminApiKey length] <= 8)
		return @"已配置";
	return [NSString stringWithFormat:@"%@…%@", [_adminApiKey substringToIndex:4],
		[_adminApiKey substringFromIndex:[_adminApiKey length] - 4]];
}

+ (NSString *)queryString:(NSDictionary *)query
{
	if ([query count] == 0)
		return @"";

	NSMutableArray *pairs = [NSMutableArray array];
	for (NSString *key in [[query allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
		id value = query[key];
		// v1.0.1：严格转义保留字符（& + = ? # % / 等），不再依赖已废弃 API。
		NSString *escaped = MHEscapeQueryValue(value);
		[pairs addObject:[NSString stringWithFormat:@"%@=%@", key, escaped]];
	}
	return [pairs componentsJoinedByString:@"&"];
}

- (NSString *)absoluteURLStringForPath:(NSString *)path query:(NSDictionary *)query
{
	NSString *base = [_baseURL length] > 0 ? _baseURL : MHDefaultBaseURL;
	if ([base hasSuffix:@"/"])
		base = [base substringToIndex:[base length] - 1];

	NSString *qs = [MHConfig queryString:query];
	if ([qs length] > 0)
		return [NSString stringWithFormat:@"%@%@?%@", base, path, qs];
	return [NSString stringWithFormat:@"%@%@", base, path];
}

- (NSURL *)URLForPath:(NSString *)path query:(NSDictionary *)query
{
	return [NSURL URLWithString:[self absoluteURLStringForPath:path query:query]];
}

@end
