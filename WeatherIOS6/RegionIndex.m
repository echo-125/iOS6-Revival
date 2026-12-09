#import "RegionIndex.h"
#import "CityStore.h"

// 内部条目。用 C 结构存，2728 条不该每个都建 NSObject。
typedef struct {
	double lat;
	double lon;
} RegionCoord;

@implementation RegionIndex {
	NSArray *_names;       // NSString，区县名
	NSArray *_cities;      // NSString，所属市
	NSArray *_provs;       // NSString，所属省
	RegionCoord *_coords;  // C 数组，和 _names 同序
	NSInteger _count;
}

+ (RegionIndex *)shared {
	static RegionIndex *idx = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		idx = [[RegionIndex alloc] init];
		[idx load];
	});
	return idx;
}

- (void)load {
	// 数据随 App 一起打包成 district_coords.json（约 270KB，2728 条区县）
	NSString *path = [[NSBundle mainBundle] pathForResource:@"district_coords" ofType:@"json"];
	if (path == nil) {
		NSLog(@"[WeatherIOS6] 找不到 district_coords.json，区划搜索不可用");
		_names = @[]; _cities = @[]; _provs = @[];
		_count = 0;
		return;
	}

	NSData *data = [NSData dataWithContentsOfFile:path];
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
	if (![root isKindOfClass:[NSArray class]]) {
		NSLog(@"[WeatherIOS6] district_coords.json 格式错误");
		_names = @[]; _cities = @[]; _provs = @[];
		_count = 0;
		return;
	}

	NSMutableArray *names = [NSMutableArray arrayWithCapacity:[root count]];
	NSMutableArray *cities = [NSMutableArray arrayWithCapacity:[root count]];
	NSMutableArray *provs = [NSMutableArray arrayWithCapacity:[root count]];

	NSInteger n = (NSInteger)[root count];
	_coords = (RegionCoord *)calloc((size_t)n, sizeof(RegionCoord));
	_count = 0;

	for (NSDictionary *d in root) {
		if (![d isKindOfClass:[NSDictionary class]]) continue;
		NSString *name = [d objectForKey:@"n"];
		if (![name isKindOfClass:[NSString class]] || [name length] == 0) continue;

		double lat = [[d objectForKey:@"lat"] doubleValue];
		double lon = [[d objectForKey:@"lon"] doubleValue];
		// 粗略合法性：中国的经纬度范围
		if (lat < 15 || lat > 55 || lon < 70 || lon > 136) continue;

		[names addObject:name];

		NSString *c = [d objectForKey:@"c"];
		[cities addObject:[c isKindOfClass:[NSString class]] ? c : @""];

		NSString *p = [d objectForKey:@"p"];
		[provs addObject:[p isKindOfClass:[NSString class]] ? p : @""];

		_coords[_count].lat = lat;
		_coords[_count].lon = lon;
		_count++;
	}

	_names = names;
	_cities = cities;
	_provs = provs;
	NSLog(@"[WeatherIOS6] 区划索引加载 %ld 条", (long)_count);
}

- (NSInteger)regionCount {
	return _count;
}

#pragma mark - 搜索

// 打分：完全匹配 > 前缀匹配 > 包含匹配。
// 同一档里，名字更短（更精确）的排前面。
- (NSInteger)scoreForName:(NSString *)name keyword:(NSString *)kw {
	if ([name isEqualToString:kw]) return 1000;
	if ([name hasPrefix:kw]) return 900 - (NSInteger)[name length];
	NSRange r = [name rangeOfString:kw];
	if (r.location != NSNotFound) return 600 - (NSInteger)[name length];
	return 0;
}

- (NSArray *)search:(NSString *)keyword limit:(NSInteger)limit {
	if (_count == 0 || [keyword length] == 0) return @[];
	if (limit <= 0) limit = 20;

	NSString *kw = keyword;
	NSString *cityFilter = nil;

	// 「深圳宝安」这类输入：开头是市名，后面是区县。
	// 不能用固定两字——「石家庄长安」这类三字城市会被漏掉。
	// 城市名在数据里通常带后缀（「深圳市」），而用户会写「深圳宝安」，
	// 所以要按去掉行政后缀的词干做前缀匹配，再用完整城市名做过滤。
	NSString *bestCity = nil;
	NSUInteger bestStemLen = 0;
	for (NSInteger i = 0; i < _count; i++) {
		NSString *c = [_cities objectAtIndex:i];
		if (![c isKindOfClass:[NSString class]] || [c length] < 2) continue;
		NSString *stem = [c stringByReplacingOccurrencesOfString:@"市" withString:@""];
		stem = [stem stringByReplacingOccurrencesOfString:@"地区" withString:@""];
		stem = [stem stringByReplacingOccurrencesOfString:@"自治州" withString:@""];
		stem = [stem stringByReplacingOccurrencesOfString:@"盟" withString:@""];
		if ([stem length] < 2 || [stem length] >= [keyword length]) continue;
		if (![keyword hasPrefix:stem]) continue;
		// 取最长匹配，避免「西安」被「西」开头的城市抢先。
		if (bestCity == nil || [stem length] > bestStemLen) {
			bestCity = c;
			bestStemLen = [stem length];
		}
	}
	if (bestCity != nil) {
		cityFilter = bestCity;
		NSString *stem = [bestCity stringByReplacingOccurrencesOfString:@"市" withString:@""];
		stem = [stem stringByReplacingOccurrencesOfString:@"地区" withString:@""];
		stem = [stem stringByReplacingOccurrencesOfString:@"自治州" withString:@""];
		stem = [stem stringByReplacingOccurrencesOfString:@"盟" withString:@""];
		NSString *tail = [keyword substringFromIndex:[stem length]];
		if ([tail length] > 0) kw = tail;
	}
	NSMutableArray *hits = [NSMutableArray array];   // [score, index]
	for (NSInteger i = 0; i < _count; i++) {
		NSString *name = [_names objectAtIndex:i];
		NSInteger score = [self scoreForName:name keyword:kw];
		if (score <= 0) continue;

		if (cityFilter != nil) {
			NSString *c = [_cities objectAtIndex:i];
			if (![c hasPrefix:cityFilter]) continue;
			score += 500;   // 市名对上的优先
		}
		[hits addObject:@[ @(score), @(i) ]];
	}

	// 按分数降序
	[hits sortUsingComparator:^NSComparisonResult(id a, id b) {
		NSInteger sa = [[(NSArray *)a objectAtIndex:0] integerValue];
		NSInteger sb = [[(NSArray *)b objectAtIndex:0] integerValue];
		if (sa > sb) return NSOrderedAscending;
		if (sa < sb) return NSOrderedDescending;
		return NSOrderedSame;
	}];

	NSMutableArray *result = [NSMutableArray array];
	NSMutableSet *seenNames = [NSMutableSet set];   // 同名同市的去重
	for (NSArray *hit in hits) {
		if ((NSInteger)[result count] >= limit) break;
		NSInteger i = [[hit objectAtIndex:1] integerValue];

		NSString *name = [_names objectAtIndex:i];
		NSString *city = [_cities objectAtIndex:i];
		NSString *prov = [_provs objectAtIndex:i];

		// 同名同市只留一个（数据里偶有重复）
		NSString *key = [NSString stringWithFormat:@"%@|%@", name, city];
		if ([seenNames containsObject:key]) continue;
		[seenNames addObject:key];

		City *c = [City cityWithName:name
		                    latitude:_coords[i].lat
		                   longitude:_coords[i].lon];
		c.cityName = city;
		c.provinceName = prov;
		[result addObject:c];
	}

	// 把显示名改成「区县 · 市」便于区分，但保留 cityName 供详情用
	for (City *c in result) {
		if ([c.cityName length] > 0 && ![c.cityName isEqualToString:c.name]) {
			c.name = [NSString stringWithFormat:@"%@ · %@", c.name, c.cityName];
		}
	}

	return result;
}

#pragma mark - 按坐标找最近区县

// 球面距离（Haversine），返回公里
static double DistanceKm(double lat1, double lon1, double lat2, double lon2) {
	double R = 6371.0;
	double dLat = (lat2 - lat1) * M_PI / 180.0;
	double dLon = (lon2 - lon1) * M_PI / 180.0;
	double a = sin(dLat/2) * sin(dLat/2) +
	           cos(lat1 * M_PI/180.0) * cos(lat2 * M_PI/180.0) *
	           sin(dLon/2) * sin(dLon/2);
	double c = 2 * atan2(sqrt(a), sqrt(1-a));
	return R * c;
}

- (City *)nearestRegionForLatitude:(double)lat longitude:(double)lon
                        maxDistance:(double)km {
	if (_count == 0) return nil;

	NSInteger best = -1;
	double bestD = 1e9;
	for (NSInteger i = 0; i < _count; i++) {
		double d = DistanceKm(lat, lon, _coords[i].lat, _coords[i].lon);
		if (d < bestD) { bestD = d; best = i; }
	}
	if (best < 0) return nil;
	if (km > 0 && bestD > km) return nil;

	NSString *name = [_names objectAtIndex:best];
	NSString *city = [_cities objectAtIndex:best];
	City *c = [City cityWithName:name latitude:lat longitude:lon];
	c.cityName = city;
	c.provinceName = [_provs objectAtIndex:best];
	NSLog(@"[WeatherIOS6] 最近区县: %@ (%@) 距离 %.1fkm", name, city, bestD);
	return c;
}

@end
