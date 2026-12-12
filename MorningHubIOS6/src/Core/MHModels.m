#import "MHModels.h"

#pragma mark - helpers

// 后端偶尔把数字写成字符串，统一取值避免界面空白。
static double MHNumber(id value, double fallback)
{
	if ([value isKindOfClass:[NSNumber class]])
		return [(NSNumber *)value doubleValue];
	if ([value isKindOfClass:[NSString class]])
		return [(NSString *)value doubleValue];
	return fallback;
}

static long long MHLongLong(id value, long long fallback)
{
	if ([value isKindOfClass:[NSNumber class]])
		return [(NSNumber *)value longLongValue];
	if ([value isKindOfClass:[NSString class]])
		return [(NSString *)value longLongValue];
	return fallback;
}

static NSString *MHString(id value)
{
	if ([value isKindOfClass:[NSString class]])
		return (NSString *)value;
	if ([value isKindOfClass:[NSNumber class]])
		return [(NSNumber *)value stringValue];
	return nil;
}

NSString *MHFormatBytes(long long bytes)
{
	if (bytes < 0)
		return @"—";
	if (bytes < 1024)
		return [NSString stringWithFormat:@"%lld B", bytes];
	if (bytes < 1024 * 1024)
		return [NSString stringWithFormat:@"%.0f KB", bytes / 1024.0];
	if (bytes < 1024LL * 1024 * 1024)
		return [NSString stringWithFormat:@"%.1f MB", bytes / 1048576.0];
	return [NSString stringWithFormat:@"%.2f GB", bytes / 1073741824.0];
}

// 磁贴副标专用：单位只留 1 个字母，数值最多 4 位有效数字。
// 目标是把 "787.0 MB/1...." 压成 "787M/1.7G"（实测那行可用宽度只有 72pt）。
NSString *MHFormatBytesCompact(long long bytes)
{
	if (bytes < 0)
		return @"—";
	if (bytes < 1024)
		return [NSString stringWithFormat:@"%lldB", bytes];

	double kb = bytes / 1024.0;
	if (kb < 1024.0) {
		if (kb < 10.0)
			return [NSString stringWithFormat:@"%.1fK", kb];
		return [NSString stringWithFormat:@"%.0fK", kb];
	}

	double mb = kb / 1024.0;
	if (mb < 1024.0) {
		if (mb < 10.0)
			return [NSString stringWithFormat:@"%.1fM", mb];
		return [NSString stringWithFormat:@"%.0fM", mb];
	}

	double gb = mb / 1024.0;
	// GB 一档始终保留一位小数：10.3G / 39.3G / 2.0G。
	// 之前 >=10 就取整会得到 "10G/39G"，丢了精度也不符合验收要求的
	// "10.3/39.3G" 形态；一位小数最多 6 字符（100.0G），72pt 放得下。
	if (gb < 100.0)
		return [NSString stringWithFormat:@"%.1fG", gb];
	return [NSString stringWithFormat:@"%.0fG", gb];
}

// "787M/1.7G"。两个分量各自最多 6 字符，加起来天然不超过 13；
// 实测最长的组合（"10.3G/39.3G"）是 11 字符，72pt @ 10.5pt 字号放得下。
NSString *MHFormatBytesPairCompact(long long used, long long total)
{
	if (total <= 0)
		return @"—";
	return [NSString stringWithFormat:@"%@/%@",
		MHFormatBytesCompact(used), MHFormatBytesCompact(total)];
}

NSString *MHFormatDuration(double seconds)
{
	if (seconds <= 0)
		return @"0:00";
	NSInteger total = (NSInteger)(seconds + 0.5);
	return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

#pragma mark - MHBriefingItem

@implementation MHBriefingItem

+ (instancetype)itemWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	MHBriefingItem *i = [[MHBriefingItem alloc] init];
	i.title = MHString(dict[@"title"]) ?: @"";
	i.summary = MHString(dict[@"summary"]) ?: @"";
	i.category = MHString(dict[@"category"]) ?: @"综合";
	i.url = MHString(dict[@"url"]);

	// 后端字段名两种写法都容忍：detail / source_content，sourceContent / source_content。
	NSString *detail = MHString(dict[@"detail"]);
	if ([detail length] == 0)
		detail = MHString(dict[@"body"]);
	i.detail = detail ?: @"";

	NSString *src = MHString(dict[@"source_content"]);
	if ([src length] == 0)
		src = MHString(dict[@"sourceContent"]);
	if ([src length] == 0)
		src = MHString(dict[@"excerpt"]);
	i.sourceContent = src ?: @"";

	if ([i.title length] == 0)
		return nil;
	return i;
}

- (NSString *)bodyText
{
	if ([_detail length] > 0)
		return _detail;
	return _summary ?: @"";
}

- (BOOL)hasSourceContent
{
	return ([_sourceContent length] > 0);
}

- (NSString *)sourceHost
{
	if ([_url length] == 0)
		return @"";
	NSURL *u = [NSURL URLWithString:_url];
	NSString *host = [u host];
	if ([host length] == 0)
		return @"";
	if ([host hasPrefix:@"www."])
		host = [host substringFromIndex:4];
	return host;
}

@end

#pragma mark - MHAudioMeta

@implementation MHAudioMeta

+ (instancetype)metaWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	MHAudioMeta *m = [[MHAudioMeta alloc] init];
	m.date = MHString(dict[@"date"]);
	m.filename = MHString(dict[@"filename"]);
	m.sha256 = MHString(dict[@"sha256"]);
	m.url = MHString(dict[@"url"]);
	m.etag = MHString(dict[@"etag"]);
	m.sizeBytes = MHLongLong(dict[@"size_bytes"], -1);
	m.durationSec = MHNumber(dict[@"duration_sec"], 0);
	if ([m.date length] == 0 && [m.filename length] == 0)
		return nil;
	return m;
}

@end

#pragma mark - MHBriefing

@implementation MHBriefing

+ (instancetype)briefingWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;

	MHBriefing *b = [[MHBriefing alloc] init];
	b.date = MHString(dict[@"date"]);
	b.generatedAt = MHString(dict[@"generated_at"]);
	b.summary = MHString(dict[@"summary"]);
	b.broadcastScript = MHString(dict[@"broadcast_script"]);
	b.audio = [MHAudioMeta metaWithDictionary:dict[@"audio"]];

	NSMutableArray *items = [NSMutableArray array];
	id rawItems = dict[@"items"];
	if ([rawItems isKindOfClass:[NSArray class]]) {
		for (id raw in (NSArray *)rawItems) {
			MHBriefingItem *i = [MHBriefingItem itemWithDictionary:raw];
			if (i)
				[items addObject:i];
		}
	}
	b.items = items;

	NSDictionary *w = dict[@"weather"];
	if ([w isKindOfClass:[NSDictionary class]]) {
		b.weather = w;
		b.weatherCity = MHString(w[@"city"]);
		b.weatherSummary = MHString(w[@"summary"]);
		b.weatherAdvice = MHString(w[@"advice"]);

		NSDictionary *cur = w[@"current"];
		if ([cur isKindOfClass:[NSDictionary class]]) {
			b.temperatureC = MHNumber(cur[@"temperature_c"], 0);
			b.weatherText = MHString(cur[@"weather_text"]);
		}
		NSDictionary *daily = w[@"daily"];
		if ([daily isKindOfClass:[NSDictionary class]]) {
			b.temperatureMaxC = MHNumber(daily[@"temperature_max_c"], 0);
			b.temperatureMinC = MHNumber(daily[@"temperature_min_c"], 0);
			b.precipitationProbability = (NSInteger)MHNumber(daily[@"precipitation_probability"], 0);
		}
	}

	return b;
}

- (BOOL)isUsable
{
	return ([_date length] > 0 && [_items count] > 0);
}

- (NSString *)temperatureLine
{
	NSMutableArray *parts = [NSMutableArray array];
	if ([_weatherText length] > 0)
		[parts addObject:_weatherText];
	[parts addObject:[NSString stringWithFormat:@"%.1f°C", _temperatureC]];
	if (_temperatureMaxC != 0 || _temperatureMinC != 0)
		[parts addObject:[NSString stringWithFormat:@"%.0f~%.0f°C", _temperatureMinC, _temperatureMaxC]];
	return [parts componentsJoinedByString:@"  "];
}

- (NSString *)precipitationLine
{
	NSMutableString *s = [NSMutableString stringWithFormat:@"降水概率 %ld%%",
		(long)_precipitationProbability];
	if (_precipitationProbability >= 50)
		[s appendString:@" · 记得带伞"];
	else if (_temperatureC <= 12)
		[s appendString:@" · 注意保暖"];
	else if (_temperatureMaxC >= 30)
		[s appendString:@" · 注意防晒"];
	return s;
}

@end

#pragma mark - MHArchiveEntry

@implementation MHArchiveEntry

+ (instancetype)entryWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *date = MHString(dict[@"date"]);
	if ([date length] == 0)
		return nil;

	MHArchiveEntry *e = [[MHArchiveEntry alloc] init];
	e.date = date;
	e.weatherText = MHString(dict[@"weather_text"]);
	e.weatherSummary = MHString(dict[@"weather_summary"]);
	e.firstTitle = MHString(dict[@"first_title"]);
	e.itemCount = (NSInteger)MHNumber(dict[@"item_count"], 0);
	e.durationSec = MHNumber(dict[@"duration_sec"], 0);
	e.hasAudio = [dict[@"has_audio"] isKindOfClass:[NSNumber class]] ?
		[dict[@"has_audio"] boolValue] : NO;
	return e;
}

@end

#pragma mark - MHServiceStatus

@implementation MHServiceStatus

+ (instancetype)serviceWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *name = MHString(dict[@"name"]);
	if ([name length] == 0)
		return nil;

	MHServiceStatus *s = [[MHServiceStatus alloc] init];
	s.name = name;
	s.active = MHString(dict[@"active"]);
	s.subState = MHString(dict[@"sub_state"]);
	s.status = MHString(dict[@"status"]) ?: @"unknown";
	s.memoryBytes = MHLongLong(dict[@"memory_bytes"], -1);
	return s;
}

- (BOOL)isHealthy
{
	// not-found 表示这台机器没装该服务，按契约不产生告警，界面上也不算故障。
	return ([_status isEqualToString:@"active"] || [_status isEqualToString:@"not-found"] ||
		[_status isEqualToString:@"unavailable"]);
}

- (NSString *)statusText
{
	if ([_status isEqualToString:@"active"])
		return _subState ? [NSString stringWithFormat:@"active/%@", _subState] : @"active";
	if ([_status isEqualToString:@"not-found"])
		return @"未安装";
	if ([_status isEqualToString:@"unavailable"])
		return @"不可用";
	if ([_status isEqualToString:@"failed"])
		return @"failed";
	return [_status length] > 0 ? _status : @"unknown";
}

@end

#pragma mark - MHContainerStatus

@implementation MHContainerStatus

+ (instancetype)containerWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *name = MHString(dict[@"name"]);
	if ([name length] == 0)
		return nil;

	MHContainerStatus *c = [[MHContainerStatus alloc] init];
	c.name = name;
	c.image = MHString(dict[@"image"]);
	c.state = MHString(dict[@"state"]) ?: @"unknown";
	c.status = MHString(dict[@"status"]);
	c.cpuPercent = MHNumber(dict[@"cpu_percent"], 0);
	c.memoryMB = MHNumber(dict[@"memory_mb"], 0);
	return c;
}

- (BOOL)isHealthy
{
	return ([_state isEqualToString:@"running"] || [_state isEqualToString:@"exited"]);
}

- (NSString *)healthLabel
{
	if ([_state isEqualToString:@"running"])
		return @"running";
	if ([_state isEqualToString:@"exited"])
		return @"exited";
	return [_state length] > 0 ? _state : @"unknown";
}

@end

#pragma mark - MHMonitorSnapshot

@implementation MHMonitorSnapshot

+ (instancetype)snapshotWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;

	MHMonitorSnapshot *m = [[MHMonitorSnapshot alloc] init];
	m.collectedAt = MHString(dict[@"collected_at"]);
	m.level = MHString(dict[@"level"]) ?: @"unknown";

	id rawAlerts = dict[@"alerts"];
	m.alerts = [rawAlerts isKindOfClass:[NSArray class]] ? rawAlerts : @[];

	NSDictionary *host = dict[@"host"];
	if ([host isKindOfClass:[NSDictionary class]]) {
		m.cpuPercent = MHNumber(host[@"cpu_percent"], 0);
		m.cpuCount = (NSInteger)MHNumber(host[@"cpu_count"], 0);
		m.uptimeSec = MHNumber(host[@"uptime_sec"], 0);

		NSDictionary *load = host[@"load"];
		if ([load isKindOfClass:[NSDictionary class]]) {
			m.load1 = MHNumber(load[@"1m"], 0);
			m.load5 = MHNumber(load[@"5m"], 0);
			m.load15 = MHNumber(load[@"15m"], 0);
		}

		NSDictionary *mem = host[@"memory"];
		if ([mem isKindOfClass:[NSDictionary class]]) {
			m.memTotal = MHLongLong(mem[@"total_bytes"], 0);
			m.memUsed = MHLongLong(mem[@"used_bytes"], 0);
			m.memPercent = MHNumber(mem[@"percent"], 0);
		}

		NSDictionary *swap = host[@"swap"];
		if ([swap isKindOfClass:[NSDictionary class]]) {
			m.swapTotal = MHLongLong(swap[@"total_bytes"], 0);
			m.swapUsed = MHLongLong(swap[@"used_bytes"], 0);
			m.swapPercent = MHNumber(swap[@"percent"], 0);
		}

		NSDictionary *disk = host[@"disk"];
		if ([disk isKindOfClass:[NSDictionary class]]) {
			m.diskTotal = MHLongLong(disk[@"total_bytes"], 0);
			m.diskUsed = MHLongLong(disk[@"used_bytes"], 0);
			m.diskFree = MHLongLong(disk[@"free_bytes"], 0);
			m.diskPercent = MHNumber(disk[@"percent"], 0);
		}
	}

	NSMutableArray *services = [NSMutableArray array];
	id rawServices = dict[@"services"];
	if ([rawServices isKindOfClass:[NSArray class]]) {
		for (id raw in (NSArray *)rawServices) {
			MHServiceStatus *s = [MHServiceStatus serviceWithDictionary:raw];
			if (s)
				[services addObject:s];
		}
	}
	m.services = services;

	NSDictionary *docker = dict[@"docker"];
	if ([docker isKindOfClass:[NSDictionary class]]) {
		m.dockerAvailable = [docker[@"available"] isKindOfClass:[NSNumber class]] ?
			[docker[@"available"] boolValue] : NO;
		NSMutableArray *containers = [NSMutableArray array];
		id rawContainers = docker[@"containers"];
		if ([rawContainers isKindOfClass:[NSArray class]]) {
			for (id raw in (NSArray *)rawContainers) {
				MHContainerStatus *c = [MHContainerStatus containerWithDictionary:raw];
				if (c)
					[containers addObject:c];
			}
		}
		m.containers = containers;
	} else {
		m.containers = @[];
	}

	return m;
}

- (BOOL)isUsable
{
	return ([_level length] > 0 && ([_services count] > 0 || _memTotal > 0));
}

- (NSInteger)healthyServiceCount
{
	NSInteger n = 0;
	for (MHServiceStatus *s in _services)
		if ([s isHealthy])
			n++;
	return n;
}

- (NSInteger)healthyContainerCount
{
	NSInteger n = 0;
	for (MHContainerStatus *c in _containers)
		if ([c isHealthy])
			n++;
	return n;
}

- (NSString *)alertSummary
{
	if ([_alerts count] == 0)
		return nil;

	NSMutableArray *parts = [NSMutableArray array];
	for (NSDictionary *a in _alerts) {
		if (![a isKindOfClass:[NSDictionary class]])
			continue;
		NSString *msg = MHString(a[@"message"]);
		if ([msg length] > 0)
			[parts addObject:msg];
	}
	return [parts count] > 0 ? [parts componentsJoinedByString:@"；"] : nil;
}

- (NSString *)compactStatusLine
{
	NSInteger totalServices = [_services count];
	NSInteger totalContainers = [_containers count];
	NSInteger healthy = [self healthyServiceCount] + [self healthyContainerCount];
	NSInteger total = totalServices + totalContainers;

	return [NSString stringWithFormat:@"CPU %.0f%% | RAM %.0f%% | 服务 %ld/%ld",
		_cpuPercent, _memPercent, (long)healthy, (long)total];
}

@end

#pragma mark - MHFeedSource

@implementation MHFeedSource

+ (instancetype)sourceWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *sid = MHString(dict[@"id"]);
	if ([sid length] == 0)
		return nil;

	MHFeedSource *s = [[MHFeedSource alloc] init];
	s.sourceId = sid;
	s.name = MHString(dict[@"name"]) ?: sid;
	s.type = MHString(dict[@"type"]) ?: @"";
	s.uid = MHString(dict[@"uid"]) ?: @"";
	s.enabled = [dict[@"enabled"] isKindOfClass:[NSNumber class]] ?
		[dict[@"enabled"] boolValue] : YES;
	s.count = (NSInteger)MHNumber(dict[@"count"], 0);
	s.latestPublishedAt = MHString(dict[@"latest_published_at"]) ?: @"";
	return s;
}

- (NSString *)sourceKey
{
	return [NSString stringWithFormat:@"feed:%@", _sourceId ?: @""];
}

@end

#pragma mark - MHFeedEpisode

@implementation MHFeedEpisode

+ (instancetype)episodeWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *eid = MHString(dict[@"id"]);
	if ([eid length] == 0)
		return nil;

	MHFeedEpisode *e = [[MHFeedEpisode alloc] init];
	e.episodeId = eid;
	e.sourceId = MHString(dict[@"source_id"]) ?: @"";
	e.sourceName = MHString(dict[@"source_name"]) ?: @"";
	e.sourceType = MHString(dict[@"source_type"]) ?: @"";
	e.title = MHString(dict[@"title"]) ?: @"";
	e.url = MHString(dict[@"url"]) ?: @"";
	e.publishedAt = MHString(dict[@"published_at"]) ?: @"";
	e.fetchedAt = MHString(dict[@"fetched_at"]) ?: @"";
	e.durationSec = MHNumber(dict[@"duration_sec"], 0);

	NSDictionary *audio = dict[@"audio"];
	if ([audio isKindOfClass:[NSDictionary class]]) {
		e.audioAvailable = [audio[@"available"] isKindOfClass:[NSNumber class]] ?
			[audio[@"available"] boolValue] : NO;
		e.audioSizeBytes = MHLongLong(audio[@"size_bytes"], -1);
		e.audioFilename = MHString(audio[@"filename"]) ?: @"";
		e.audioEtag = MHString(audio[@"etag"]) ?: @"";
		e.audioURL = MHString(audio[@"url"]) ?: @"";
	}

	NSDictionary *tr = dict[@"transcript"];
	if ([tr isKindOfClass:[NSDictionary class]]) {
		e.transcriptStatus = MHString(tr[@"status"]) ?: @"unavailable";
		e.summary = MHString(tr[@"summary"]) ?: @"";
		id kp = tr[@"key_points"];
		if ([kp isKindOfClass:[NSArray class]]) {
			NSMutableArray *cleanKP = [NSMutableArray array];
			for (id one in (NSArray *)kp) {
				NSString *ks = MHString(one);
				if ([ks length] > 0)
					[cleanKP addObject:ks];
			}
			e.keyPoints = cleanKP;
		} else {
			e.keyPoints = @[];
		}
		if ([tr[@"segments"] isKindOfClass:[NSArray class]])
			e.hasSegments = [(NSArray *)tr[@"segments"] count] > 0;
		// 关键：详情接口的完整正文在 transcript.clean_text 里（不是顶层）。
		NSString *ct = MHString(tr[@"clean_text"]);
		if ([ct length] > 0)
			e.cleanText = ct;
	} else {
		e.keyPoints = @[];
	}

	// 兼容：少数接口把完整正文放在顶层 clean_text / transcript_text。
	// **绝不能回退到 summary** —— summary 只有几十字，当成「完整文稿」会误导。
	if ([e.cleanText length] == 0) {
		NSString *topClean = MHString(dict[@"clean_text"]);
		if ([topClean length] > 0)
			e.cleanText = topClean;
	}
	if ([e.cleanText length] == 0) {
		NSString *legacy = MHString(dict[@"transcript_text"]);
		if ([legacy length] > 0)
			e.cleanText = legacy;
	}

	return e;
}

- (BOOL)hasTranscript
{
	return ([_transcriptStatus isEqualToString:@"ready"] &&
		([_keyPoints count] > 0 || [_cleanText length] > 0));
}

- (NSString *)publishedDay
{
	// published_at: 2026-12-10T19:04:26+08:00 → 12-10
	if ([_publishedAt length] >= 10)
		return [_publishedAt substringWithRange:NSMakeRange(5, 5)];
	return _publishedAt ?: @"";
}

- (NSString *)durationLine
{
	NSInteger total = (NSInteger)(_durationSec + 0.5);
	if (total <= 0)
		return @"--:--";
	return [NSString stringWithFormat:@"%ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

- (NSString *)transcriptBadge
{
	return [self hasTranscript] ? @"字幕文稿" : @"纯音频";
}

- (NSString *)sourceKey
{
	return [NSString stringWithFormat:@"feed:%@", _sourceId ?: @""];
}

@end

#pragma mark - MHContentService

@implementation MHContentService

+ (instancetype)serviceWithKey:(NSString *)key dictionary:(NSDictionary *)dict
{
	MHContentService *s = [[MHContentService alloc] init];
	s.key = key;
	s.displayName = key;
	s.status = @"unknown";
	s.detail = @"";

	if (![dict isKindOfClass:[NSDictionary class]]) {
		switch ([key isEqualToString:@"daily_job"] ? 1 : [key isEqualToString:@"llm"] ? 2 :
			[key isEqualToString:@"bilibili"] ? 3 : [key isEqualToString:@"briefing"] ? 4 : 5) {
			case 1: s.displayName = @"每日任务"; break;
			case 2: s.displayName = @"大模型"; break;
			case 3: s.displayName = @"B 站抓取"; break;
			case 4: s.displayName = @"早报生成"; break;
			default: s.displayName = @"语音合成"; break;
		}
		return s;
	}

	s.status = MHString(dict[@"status"]) ?: @"unknown";

	if ([key isEqualToString:@"daily_job"]) {
		s.displayName = @"每日任务";
		NSString *last = MHString(dict[@"last_success_at"]);
		id rawDur = dict[@"duration_sec"];
		BOOL hasDur = ([rawDur isKindOfClass:[NSNumber class]] || [rawDur isKindOfClass:[NSString class]]);
		double dur = MHNumber(rawDur, 0);
		NSString *mode = MHString(dict[@"mode"]) ?: @"";
		if ([last length] >= 16)
			s.detail = [NSString stringWithFormat:@"%@ · %@s", [last substringToIndex:16],
				hasDur ? [NSString stringWithFormat:@"%.0f", dur] : @"?"];
		else
			s.detail = mode;
	} else if ([key isEqualToString:@"llm"]) {
		s.displayName = @"大模型";
		NSString *model = MHString(dict[@"model"]) ?: @"";
		BOOL fb = [dict[@"fallback"] isKindOfClass:[NSNumber class]] ? [dict[@"fallback"] boolValue] : NO;
		s.detail = fb ? [NSString stringWithFormat:@"%@ · 已降级", model] : model;
	} else if ([key isEqualToString:@"bilibili"]) {
		s.displayName = @"B 站抓取";
		NSString *uname = MHString(dict[@"cookie_uname"]) ?: @"";
		NSInteger total = (NSInteger)MHNumber(dict[@"sources_total"], 0);
		NSInteger failed = (NSInteger)MHNumber(dict[@"sources_failed"], 0);
		if ([uname length] > 0)
			s.detail = [NSString stringWithFormat:@"%@ · %ld/%ld 源", uname,
				(long)MAX(0, total - failed), (long)total];
		else
			s.detail = [NSString stringWithFormat:@"%ld/%ld 源", (long)total, (long)failed];
		if (failed > 0 && ([s.status isEqualToString:@"unknown"] || [s.status length] == 0))
			s.status = @"warn";
	} else if ([key isEqualToString:@"briefing"]) {
		s.displayName = @"早报生成";
		NSString *latest = MHString(dict[@"latest_date"]) ?: @"";
		BOOL ready = [dict[@"audio_ready"] isKindOfClass:[NSNumber class]] ?
			[dict[@"audio_ready"] boolValue] : NO;
		s.detail = latest ? [NSString stringWithFormat:@"%@ · 音频%@", latest, ready ? @"就绪" : @"缺"] : @"";
	} else {
		s.displayName = @"语音合成";
		BOOL ok = [dict[@"ok"] isKindOfClass:[NSNumber class]] ? [dict[@"ok"] boolValue] : NO;
		NSString *err = MHString(dict[@"error"]) ?: @"";
		s.detail = [err length] > 0 ? err : (ok ? @"正常" : @"未知");
	}

	// 服务端 status 可能是 ok / warn / fail；bilibili 的 failed 计数另行标记。
	if ([s.status isEqualToString:@"ok"] && [key isEqualToString:@"bilibili"] &&
		[dict[@"cookie_valid"] isKindOfClass:[NSNumber class]] &&
		![dict[@"cookie_valid"] boolValue])
		s.status = @"warn";
	return s;
}

+ (NSArray *)contentServicesFromComponents:(NSDictionary *)components
{
	NSArray *keys = @[@"daily_job", @"llm", @"bilibili", @"briefing", @"tts"];
	NSMutableArray *out = [NSMutableArray array];
	for (NSString *k in keys) {
		id comp = [components isKindOfClass:[NSDictionary class]] ? components[k] : nil;
		[out addObject:[MHContentService serviceWithKey:k dictionary:
			([comp isKindOfClass:[NSDictionary class]] ? comp : nil)]];
	}
	return out;
}

- (BOOL)isHealthy
{
	return ([_status isEqualToString:@"ok"] || [_status isEqualToString:@"unknown"]);
}

@end

#pragma mark - MHServerSettings

@implementation MHServerSettings

+ (instancetype)settingsWithDictionary:(NSDictionary *)dict
{
	MHServerSettings *s = [[MHServerSettings alloc] init];
	s.ttsRate = @"+0%";
	s.disabledSources = @[];
	if (![dict isKindOfClass:[NSDictionary class]])
		return s;

	NSDictionary *weather = dict[@"weather"];
	if ([weather isKindOfClass:[NSDictionary class]]) {
		s.weatherCity = MHString(weather[@"city"]) ?: @"";
		s.weatherLatitude = MHNumber(weather[@"latitude"], 0);
		s.weatherLongitude = MHNumber(weather[@"longitude"], 0);
	}
	NSDictionary *briefing = dict[@"briefing"];
	if ([briefing isKindOfClass:[NSDictionary class]]) {
		NSString *rate = MHString(briefing[@"tts_rate"]);
		if ([rate length] > 0)
			s.ttsRate = rate;
	}
	NSDictionary *feeds = dict[@"feeds"];
	if ([feeds isKindOfClass:[NSDictionary class]]) {
		id ds = feeds[@"disabled_sources"];
		if ([ds isKindOfClass:[NSArray class]]) {
			NSMutableArray *cleanDS = [NSMutableArray array];
			for (id one in (NSArray *)ds) {
				NSString *s1 = MHString(one);
				if ([s1 length] > 0)
					[cleanDS addObject:s1];
			}
			s.disabledSources = cleanDS;
		}
	}
	return s;
}

- (NSDictionary *)patchDictionary
{
	NSMutableDictionary *d = [NSMutableDictionary dictionary];
	if ([_weatherCity length] > 0) {
		d[@"weather"] = @{@"city": _weatherCity};
	}
	d[@"briefing"] = @{@"tts_rate": _ttsRate ?: @"+0%"};
	d[@"feeds"] = @{@"disabled_sources": _disabledSources ?: @[]};
	return d;
}

@end

#pragma mark - MHCity

@implementation MHCity

+ (instancetype)cityWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *name = MHString(dict[@"name"]);
	if ([name length] == 0)
		return nil;
	MHCity *c = [[MHCity alloc] init];
	c.name = name;
	c.admin1 = MHString(dict[@"admin1"]) ?: @"";
	c.country = MHString(dict[@"country"]) ?: @"";
	c.latitude = MHNumber(dict[@"latitude"], 0);
	c.longitude = MHNumber(dict[@"longitude"], 0);
	return c;
}

- (NSString *)displayLine
{
	NSMutableArray *parts = [NSMutableArray array];
	if ([_name length] > 0) [parts addObject:_name];
	if ([_admin1 length] > 0 && ![_admin1 isEqualToString:_name]) [parts addObject:_admin1];
	if ([_country length] > 0) [parts addObject:_country];
	return [parts componentsJoinedByString:@" · "];
}

@end
