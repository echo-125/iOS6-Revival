#import "WeatherService.h"
#import "Settings.h"
#import "RegionIndex.h"

static NSString *const kUserAgent = @"WeatherIOS6/1.0 (iPhone; iPhone OS 6_1_3)";

@interface WeatherService ()
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, strong) City *pendingCity;
@property (nonatomic, assign) BOOL tryingFallback;
@property (nonatomic, strong) NSString *lastSourceName;
@end

@implementation WeatherService

- (id)init {
	self = [super init];
	if (self) {
		_buffer = [[NSMutableData alloc] init];
	}
	return self;
}

- (void)cancel {
	if (_connection) {
		[_connection cancel];
		self.connection = nil;
	}
	self.buffer = [[NSMutableData alloc] init];
	self.pendingCity = nil;
	self.tryingFallback = NO;
}

#pragma mark - 请求发起

- (NSURL *)openMeteoURLForCity:(City *)city {
	// 显式给 timezone，让 hourly 的时间就是当地小时，省掉宿主侧换算。
	NSString *fmt =
		@"http://api.open-meteo.com/v1/forecast"
		 "?latitude=%.4f&longitude=%.4f"
		 "&current=temperature_2m,relative_humidity_2m,apparent_temperature,is_day,"
		        "precipitation,weather_code,wind_speed_10m,wind_direction_10m,pressure_msl,"
		        "surface_pressure,visibility,dew_point_2m,uv_index,wind_gusts_10m"
		 "&hourly=temperature_2m,apparent_temperature,weather_code,"
		        "precipitation_probability,precipitation,is_day"
		 "&daily=weather_code,temperature_2m_max,temperature_2m_min,"
		        "precipitation_probability_max,sunrise,sunset,"
		        "uv_index_max,precipitation_sum,wind_speed_10m_max,wind_gusts_10m_max"
		 "&timezone=Asia%%2FShanghai"
		 "&forecast_days=7";
	NSString *url = [NSString stringWithFormat:fmt, city.latitude, city.longitude];
	return [NSURL URLWithString:url];
}

- (NSURL *)chinaWeatherURLForCity:(City *)city {
	// 备源必须有 citykey；没有就退化成 Open-Meteo 重试一次。
	if ([city.cityKey length] == 0) return nil;
	return [NSURL URLWithString:[NSString stringWithFormat:
		@"http://t.weather.itboy.net/api/weather/city/%@", city.cityKey]];
}

// Open-Meteo 的预报接口不返回空气质量，需要单独打 air-quality 接口。
- (NSURL *)airQualityURLForCity:(City *)city {
	NSString *fmt =
		@"http://air-quality-api.open-meteo.com/v1/air-quality"
		 "?latitude=%.4f&longitude=%.4f"
		 "&current=pm2_5,pm10,european_aqi,us_aqi"
		 "&timezone=Asia%%2FShanghai";
	return [NSURL URLWithString:[NSString stringWithFormat:fmt, city.latitude, city.longitude]];
}

- (void)loadWeatherForCity:(City *)city {
	[self cancel];
	if (city == nil) return;

	self.pendingCity = city;
	self.tryingFallback = NO;

	// 按设置里的数据源偏好决定先打哪个源
	DataSourcePreference pref = [Settings shared].dataSource;

	if (pref == DataSourcePreferenceChinaMirror) {
		// 强制备源
		NSURL *url = [self chinaWeatherURLForCity:city];
		if (url != nil) {
			self.tryingFallback = YES;
			[self startRequestWithURL:url];
			return;
		}
		// 没有 cityKey 就退回主源，否则会直接失败
		NSLog(@"[WeatherIOS6] 强制备源但城市无 cityKey，退回主源");
	}

	NSURL *url = [self openMeteoURLForCity:city];
	if (url == nil) {
		url = [self chinaWeatherURLForCity:city];
		self.tryingFallback = YES;
	}
	[self startRequestWithURL:url];
}

// 自测专用：跳过主源，直接打备源，覆盖降级解析路径。
- (void)loadWeatherFromFallbackForCity:(City *)city {
	[self cancel];
	if (city == nil) return;

	self.pendingCity = city;
	self.tryingFallback = YES;

	NSURL *url = [self chinaWeatherURLForCity:city];
	if (url == nil) {
		[self failWithMessage:[NSString stringWithFormat:
			@"城市 %@ 没有 cityKey，无法走备源", city.name]];
		return;
	}
	[self startRequestWithURL:url];
}

- (void)startRequestWithURL:(NSURL *)url {	if (url == nil) {
		[self failWithMessage:@"无法构造请求地址"];
		return;
	}

	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
	                                                   cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
	                                               timeoutInterval:25.0];
	[req setValue:kUserAgent forHTTPHeaderField:@"User-Agent"];

	self.buffer = [[NSMutableData alloc] init];
	self.connection = [NSURLConnection connectionWithRequest:req delegate:self];
	if (self.connection == nil) {
		[self failWithMessage:@"连接创建失败"];
	}
}

// 主源失败后用备源再试一次。两者都失败才算失败。
- (BOOL)retryWithFallback {
	if (self.tryingFallback) return NO;
	NSURL *url = [self chinaWeatherURLForCity:self.pendingCity];
	if (url == nil) return NO;
	self.tryingFallback = YES;
	[self startRequestWithURL:url];
	return YES;
}

- (void)failWithMessage:(NSString *)message {
	[self notifyFailure:[NSError errorWithDomain:@"WeatherIOS6"
	                                        code:-1
	                                    userInfo:@{NSLocalizedDescriptionKey: message}]];
}

- (void)notifyFailure:(NSError *)error {
	id<WeatherServiceDelegate> d = self.delegate;
	City *city = self.pendingCity;
	self.connection = nil;
	if ([d respondsToSelector:@selector(weatherService:didFailForCity:error:)]) {
		[d weatherService:self didFailForCity:city error:error];
	}
}

#pragma mark - NSURLConnection

// 回调可能已经被 NSURLConnection 排入主 run loop，即便随后 cancel 也会送达。
// 只处理"当前仍在用的那条连接"，丢弃过期连接的结果，避免 cancel 后旧城市的
// 数据渲染到新页面上（也避免 pendingCity 被清空后给 report.cityName 赋 nil）。
- (BOOL)isCurrentConnection:(NSURLConnection *)connection {
	return connection != nil && connection == self.connection;
}

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response {
	if (![self isCurrentConnection:connection]) return;
	[self.buffer setLength:0];

	if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
		NSInteger code = [(NSHTTPURLResponse *)response statusCode];
		// 3xx 在这里是危险信号：iOS 6 跟到 HTTPS 大概率握手失败。
		// 直接当失败处理，让上层看到明确原因，而不是干等超时。
		if (code >= 300 && code < 400) {
			[connection cancel];
			if (![self retryWithFallback]) {
				[self failWithMessage:[NSString stringWithFormat:
					@"服务端返回跳转 (%ld)，iOS 6 无法安全跟随", (long)code]];
			}
		} else if (code == 403 || code == 429) {
			// 备源（第三方镜像）有速率限制，实测会返回
			// {"code":"40310003","msg":"too many requests"}。
			// 这种情况不是网络坏了，等一会儿就好，要给出可操作的提示。
			[connection cancel];
			[self failWithMessage:@"数据源限流，请过几分钟再试"];
		} else if (code >= 400) {
			[connection cancel];
			if (![self retryWithFallback]) {
				[self failWithMessage:[NSString stringWithFormat:@"服务端返回 %ld", (long)code]];
			}
		}
	}
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data {
	if (![self isCurrentConnection:connection]) return;
	[self.buffer appendData:data];
	// 防御：天气 JSON 最多几十 KB，超过 2MB 一定是出了问题。
	if ([self.buffer length] > 2 * 1024 * 1024) {
		[connection cancel];
		[self failWithMessage:@"响应过大，已中止"];
	}
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
	if (![self isCurrentConnection:connection]) return;
	if ([self retryWithFallback]) return;
	[self notifyFailure:error];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
	if (![self isCurrentConnection:connection]) return;
	WeatherReport *report = nil;
	NSError *parseError = nil;

	if (self.tryingFallback) {
		report = [self parseChinaWeather:self.buffer error:&parseError];
	} else {
		report = [self parseOpenMeteo:self.buffer error:&parseError];
	}

	if (report == nil) {
		if ([self retryWithFallback]) return;
		[self notifyFailure:parseError ?: [NSError errorWithDomain:@"WeatherIOS6"
		                                                      code:-2
		                                                  userInfo:@{NSLocalizedDescriptionKey:
		                                                             @"数据解析失败"}]];
		return;
	}

	// 备份源没有逐时数据和经纬度回填，补上。
	report.cityName = self.pendingCity.name;
	report.latitude = self.pendingCity.latitude;
	report.longitude = self.pendingCity.longitude;
	report.sourceName = self.tryingFallback ? @"中国天气网" : @"Open-Meteo";
	self.lastSourceName = report.sourceName;

	City *city = self.pendingCity;
	id<WeatherServiceDelegate> d = self.delegate;
	self.connection = nil;
	self.buffer = [[NSMutableData alloc] init];
	if ([d respondsToSelector:@selector(weatherService:didLoadReport:forCity:)]) {
		[d weatherService:self didLoadReport:report forCity:city];
	}

	// 备源自带空气质量，主源没有 -> 主源时再补一次 AQI 请求。
	// 这是"锦上添花"的数据：失败不影响主信息展示，所以单独打、单独回调。
	if (!self.tryingFallback) {
		[self fetchAirQualityForCity:city report:report];
	}
}

#pragma mark - 空气质量补充请求

- (void)fetchAirQualityForCity:(City *)city report:(WeatherReport *)report {
	NSURL *url = [self airQualityURLForCity:city];
	if (url == nil) return;

	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
	                                                   cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
	                                               timeoutInterval:15.0];
	[req setValue:kUserAgent forHTTPHeaderField:@"User-Agent"];

	// 用同步请求放后台队列：这段逻辑独立，不值得再写一套 delegate 状态机。
	// 拿到的结果通过 delegate 的 AQI 回调送回，UI 局部刷新即可。
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSURLResponse *resp = nil;
		NSError *err = nil;
		NSData *data = [NSURLConnection sendSynchronousRequest:req
		                                     returningResponse:&resp
		                                                 error:&err];
		if (data == nil || err != nil) return;

		NSInteger aqi = -1;
		double pm25 = -1;
		id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if ([root isKindOfClass:[NSDictionary class]]) {
			NSDictionary *cur = [root objectForKey:@"current"];
			if ([cur isKindOfClass:[NSDictionary class]]) {
				// 优先用 us_aqi（和国内"优/良/轻度污染"的分档更接近用户直觉）
				aqi = SafeInt([cur objectForKey:@"us_aqi"], -1);
				if (aqi < 0) aqi = SafeInt([cur objectForKey:@"european_aqi"], -1);
				pm25 = SafeDouble([cur objectForKey:@"pm2_5"], -1);
			}
		}
		if (aqi < 0) return;

		dispatch_async(dispatch_get_main_queue(), ^{
			report.aqi = aqi;
			report.pm25 = pm25;
			report.airQualityText = [[self class] airQualityTextForAQI:aqi];
			id<WeatherServiceDelegate> dd = self.delegate;
			if ([dd respondsToSelector:@selector(weatherService:didUpdateAirQuality:forCity:)]) {
				[dd weatherService:self didUpdateAirQuality:report forCity:city];
			}
		});
	});
}

// AQI 分档（按 US AQI，与国内常用描述对齐）
+ (NSString *)airQualityTextForAQI:(NSInteger)aqi {
	if (aqi <= 50)  return @"优";
	if (aqi <= 100) return @"良";
	if (aqi <= 150) return @"轻度污染";
	if (aqi <= 200) return @"中度污染";
	if (aqi <= 300) return @"重度污染";
	return @"严重污染";
}

#pragma mark - 解析：Open-Meteo

- (WeatherReport *)parseOpenMeteo:(NSData *)data error:(NSError **)error {
	NSError *jsonError = nil;
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (error) *error = jsonError ?: [NSError errorWithDomain:@"WeatherIOS6" code:-3
		                                                 userInfo:@{NSLocalizedDescriptionKey:
		                                                            @"返回不是 JSON 对象"}];
		return nil;
	}

	NSDictionary *current = [root objectForKey:@"current"];
	if (![current isKindOfClass:[NSDictionary class]]) {
		if (error) *error = [NSError errorWithDomain:@"WeatherIOS6" code:-4
		                                    userInfo:@{NSLocalizedDescriptionKey:
		                                               @"缺少 current 字段"}];
		return nil;
	}

	WeatherReport *r = [[WeatherReport alloc] init];
	r.temperature = SafeDouble([current objectForKey:@"temperature_2m"], 0);
	r.apparentTemperature = SafeDouble([current objectForKey:@"apparent_temperature"], 0);
	r.humidity = SafeInt([current objectForKey:@"relative_humidity_2m"], -1);
	r.windSpeed = SafeDouble([current objectForKey:@"wind_speed_10m"], 0);
	r.pressure = SafeDouble([current objectForKey:@"pressure_msl"], 0);
	r.isDay = SafeInt([current objectForKey:@"is_day"], 1) != 0;
	// 以下四项是后来补的，用于详情面板扩充
	r.visibility = SafeDouble([current objectForKey:@"visibility"], -1);
	r.dewPoint = SafeDouble([current objectForKey:@"dew_point_2m"], -999);
	r.uvIndex = SafeDouble([current objectForKey:@"uv_index"], -1);
	r.windGusts = SafeDouble([current objectForKey:@"wind_gusts_10m"], -1);
	r.precipitation = SafeDouble([current objectForKey:@"precipitation"], 0);

	NSInteger wmo = SafeInt([current objectForKey:@"weather_code"], -1);
	r.condition = [WeatherReport conditionFromWMOCode:wmo];
	r.conditionText = [WeatherReport textForCondition:r.condition];
	r.windDirection = [self directionNameForDegrees:
		SafeDouble([current objectForKey:@"wind_direction_10m"], 0)];

	NSString *curTime = [current objectForKey:@"time"];
	r.updateTime = [self timeLabelFromISO:curTime];

	// 逐时：只取「现在之后」的 12 小时，避免把已经过去的小时塞给用户。
	NSDictionary *hourly = [root objectForKey:@"hourly"];
	NSArray *hours = [hourly objectForKey:@"time"];
	NSArray *temps = [hourly objectForKey:@"temperature_2m"];
	NSArray *feels = [hourly objectForKey:@"apparent_temperature"];
	NSArray *codes = [hourly objectForKey:@"weather_code"];
	NSArray *pops = [hourly objectForKey:@"precipitation_probability"];
	NSArray *amts = [hourly objectForKey:@"precipitation"];
	NSArray *hIsDay = [hourly objectForKey:@"is_day"];

	if ([hours isKindOfClass:[NSArray class]]) {
		NSMutableArray *list = [NSMutableArray array];
		NSInteger start = 0;
		// 找到第一个 >= 当前时间的索引。找不到（数据全在过去）就保持 0，
		// 不要退到最后一个元素——那只会拿到过去的数据。
		if ([curTime isKindOfClass:[NSString class]]) {
			NSInteger n = (NSInteger)[hours count];
			for (NSInteger i = 0; i < n; i++) {
				NSString *t = [hours objectAtIndex:i];
				if ([t isKindOfClass:[NSString class]] && [t compare:curTime] != NSOrderedAscending) {
					start = i;
					break;
				}
			}
		}
		// 取 24 小时：图表需要足够的点才能看出趋势
		NSInteger end = MIN(start + 24, (NSInteger)[hours count]);
		for (NSInteger i = start; i < end; i++) {
			WeatherHour *h = [[WeatherHour alloc] init];
			h.timeLabel = [self hourLabelFromISO:[hours objectAtIndex:i]];
			if (i < (NSInteger)[temps count]) {
				h.temperature = SafeDouble([temps objectAtIndex:i], 0);
			}
			if (i < (NSInteger)[feels count]) {
				h.apparentTemp = SafeDouble([feels objectAtIndex:i], 0);
			}
			if (i < (NSInteger)[codes count]) {
				h.condition = [WeatherReport conditionFromWMOCode:
					SafeInt([codes objectAtIndex:i], -1)];
			}
			if (i < (NSInteger)[pops count]) {
				h.precipChance = SafeInt([pops objectAtIndex:i], -1);
			}
			if (i < (NSInteger)[amts count]) {
				h.precipAmount = SafeDouble([amts objectAtIndex:i], 0);
			}
			if (i < (NSInteger)[hIsDay count]) {
				h.isDay = SafeInt([hIsDay objectAtIndex:i], 1) != 0;
			} else {
				h.isDay = r.isDay;
			}
			[list addObject:h];
		}
		r.hourly = list;
	}

	// 7 日预报
	NSDictionary *daily = [root objectForKey:@"daily"];
	NSArray *dTime = [daily objectForKey:@"time"];
	NSArray *dMax = [daily objectForKey:@"temperature_2m_max"];
	NSArray *dMin = [daily objectForKey:@"temperature_2m_min"];
	NSArray *dCode = [daily objectForKey:@"weather_code"];
	NSArray *dPop = [daily objectForKey:@"precipitation_probability_max"];
	NSArray *dSunrise = [daily objectForKey:@"sunrise"];
	NSArray *dSunset = [daily objectForKey:@"sunset"];
	NSArray *dUV = [daily objectForKey:@"uv_index_max"];
	NSArray *dSum = [daily objectForKey:@"precipitation_sum"];
	NSArray *dWMax = [daily objectForKey:@"wind_speed_10m_max"];
	NSArray *dGMax = [daily objectForKey:@"wind_gusts_10m_max"];

	if ([dTime isKindOfClass:[NSArray class]]) {
		NSMutableArray *list = [NSMutableArray array];
		NSInteger n = (NSInteger)[dTime count];
		for (NSInteger i = 0; i < n; i++) {
			WeatherDay *d = [[WeatherDay alloc] init];
			NSString *ymd = [dTime objectAtIndex:i];
			d.dayLabel = [self weekdayLabelForISO:ymd index:i];
			d.dateLabel = [self monthDayLabelFromISO:ymd];
			if (i < (NSInteger)[dMax count]) d.tempMax = SafeDouble([dMax objectAtIndex:i], 0);
			if (i < (NSInteger)[dMin count]) d.tempMin = SafeDouble([dMin objectAtIndex:i], 0);
			if (i < (NSInteger)[dCode count]) {
				d.condition = [WeatherReport conditionFromWMOCode:
					SafeInt([dCode objectAtIndex:i], -1)];
			}
			d.conditionText = [WeatherReport textForCondition:d.condition];
			if (i < (NSInteger)[dPop count]) {
				d.precipChance = SafeInt([dPop objectAtIndex:i], -1);
			}
			if (i < (NSInteger)[dUV count])  d.uvIndexMax = SafeDouble([dUV objectAtIndex:i], -1);
			if (i < (NSInteger)[dSum count]) d.precipAmount = SafeDouble([dSum objectAtIndex:i], 0);
			if (i < (NSInteger)[dWMax count]) d.windSpeedMax = SafeDouble([dWMax objectAtIndex:i], -1);
			if (i < (NSInteger)[dGMax count]) d.windGustsMax = SafeDouble([dGMax objectAtIndex:i], -1);
			if (i < (NSInteger)[dSunrise count]) d.sunrise = [self hourMinuteFromISO:[dSunrise objectAtIndex:i]];
			if (i < (NSInteger)[dSunset count])  d.sunset  = [self hourMinuteFromISO:[dSunset objectAtIndex:i]];

			if (i == 0) {
				r.sunrise = d.sunrise;
				r.sunset = d.sunset;
				// 日照时长：日落 - 日出（分钟）。用来画日出日落弧线。
				r.daylightMinutes = [self minutesBetween:r.sunrise and:r.sunset];
			}
			[list addObject:d];
		}
		r.daily = list;
	}

	return r;
}

#pragma mark - 解析：中国天气网镜像

- (WeatherReport *)parseChinaWeather:(NSData *)data error:(NSError **)error {
	NSError *jsonError = nil;
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (error) *error = jsonError ?: [NSError errorWithDomain:@"WeatherIOS6" code:-5
		                                                 userInfo:@{NSLocalizedDescriptionKey:
		                                                            @"返回不是 JSON 对象"}];
		return nil;
	}

	NSDictionary *dataDict = [root objectForKey:@"data"];
	NSDictionary *cityInfo = [root objectForKey:@"cityInfo"];
	if (![dataDict isKindOfClass:[NSDictionary class]]) {
		if (error) *error = [NSError errorWithDomain:@"WeatherIOS6" code:-6
		                                    userInfo:@{NSLocalizedDescriptionKey:
		                                               @"缺少 data 字段"}];
		return nil;
	}

	WeatherReport *r = [[WeatherReport alloc] init];

	// wendu 是当前温度，"53%" 形式的 shidu 是湿度字符串。
	r.temperature = SafeDouble([dataDict objectForKey:@"wendu"], 0);
	NSString *shidu = [dataDict objectForKey:@"shidu"];
	if ([shidu isKindOfClass:[NSString class]]) {
		NSScanner *sc = [NSScanner scannerWithString:shidu];
		NSInteger h = 0;
		if ([sc scanInteger:&h]) r.humidity = h;
	}

	r.pm25 = SafeDouble([dataDict objectForKey:@"pm25"], -1);
	NSString *quality = [dataDict objectForKey:@"quality"];
	if ([quality isKindOfClass:[NSString class]]) {
		r.airQualityText = quality;
	}
	// ganmao（感冒指数）暂不展示：小屏幕上塞不下，且不是天气核心信息。

	r.updateTime = [cityInfo objectForKey:@"updateTime"];
	// isDay 先给个默认，拿到日出日落后再用真实数据重算（见下方）。
	r.isDay = [self isDaytimeNow];

	NSArray *forecast = [dataDict objectForKey:@"forecast"];
	if ([forecast isKindOfClass:[NSArray class]] && [forecast count] > 0) {
		NSDictionary *today = [forecast objectAtIndex:0];
		NSString *type = [today objectForKey:@"type"];
		r.condition = [WeatherReport conditionFromChineseText:type];
		r.conditionText = type;
		r.sunrise = [today objectForKey:@"sunrise"];
		r.sunset = [today objectForKey:@"sunset"];

		NSString *fx = [today objectForKey:@"fx"];
		NSString *fl = [today objectForKey:@"fl"];
		if ([fx isKindOfClass:[NSString class]]) {
			r.windDirection = [fl isKindOfClass:[NSString class]]
				? [NSString stringWithFormat:@"%@ %@", fx, fl] : fx;
		}

		// 用真实日出日落重算 isDay，让主备两源判定口径一致
		// （主源用 Open-Meteo 的 is_day 字段，本身就是按日出日落算的）。
		r.isDay = [self isDaytimeWithSunrise:r.sunrise sunset:r.sunset];

		NSMutableArray *list = [NSMutableArray array];
		NSInteger n = MIN((NSInteger)[forecast count], 7);
		for (NSInteger i = 0; i < n; i++) {
			NSDictionary *f = [forecast objectAtIndex:i];
			WeatherDay *d = [[WeatherDay alloc] init];
			d.tempMax = [self valueFromHighLow:[f objectForKey:@"high"]];
			d.tempMin = [self valueFromHighLow:[f objectForKey:@"low"]];
			NSString *t = [f objectForKey:@"type"];
			d.condition = [WeatherReport conditionFromChineseText:t];
			d.conditionText = t;
			d.dayLabel = [self weekdayLabelFromCNWeek:[f objectForKey:@"week"] index:i];
			d.dateLabel = [self monthDayLabelFromISO:[f objectForKey:@"ymd"]];
			NSString *aqi = [f objectForKey:@"aqi"];
			if (i == 0) {
				r.aqi = SafeInt(aqi, -1);
			}
			[list addObject:d];
		}
		r.daily = list;

		// 备源没有逐时数据，用今天的最高/最低做一个平滑过渡曲线，
		// 保证 UI 结构一致（比留空更好，且明确标注来源）。
		r.hourly = [self synthesizedHoursFromDaily:r];
	}

	return r;
}

// 没有逐时数据时，按日内正弦曲线估一个温度走势，明确是"估算"。
- (NSArray *)synthesizedHoursFromDaily:(WeatherReport *)r {
	NSMutableArray *list = [NSMutableArray array];
	if ([r.daily count] == 0) return list;

	WeatherDay *today = [r.daily objectAtIndex:0];
	double hi = today.tempMax;
	double lo = today.tempMin;
	if (hi == 0 && lo == 0) {
		hi = r.temperature + 3;
		lo = r.temperature - 3;
	}

	NSCalendar *cal = [NSCalendar currentCalendar];
	// 注意：iOS 6 的常量名是 NSHourCalendarUnit，不是 NSHour（后者是新 SDK 才有的）。
	NSDateComponents *comp = [cal components:NSHourCalendarUnit fromDate:[NSDate date]];
	NSInteger curHour = [comp hour];

	for (NSInteger i = 0; i < 12; i++) {
		NSInteger h = (curHour + i) % 24;
		// 日最低在 5 点、最高在 15 点附近，用余弦近似。
		double phase = ((double)h - 15.0) / 24.0 * 2.0 * M_PI;
		double mid = (hi + lo) / 2.0;
		double amp = (hi - lo) / 2.0;
		double t = mid + amp * cos(phase);

		WeatherHour *wh = [[WeatherHour alloc] init];
		wh.timeLabel = [NSString stringWithFormat:@"%ld时", (long)h];
		wh.temperature = t;
		wh.condition = today.condition;
		wh.precipChance = -1;
		[list addObject:wh];
	}
	return list;
}

#pragma mark - 小工具

// JSON 里的 null 会变成 NSNull，对它调 integerValue/doubleValue 会抛异常崩掉。
// 所有数组取值都走这两个函数。
static double SafeDouble(id obj, double fallback) {
	if (obj == nil || obj == (id)[NSNull null]) return fallback;
	if ([obj isKindOfClass:[NSNumber class]]) return [obj doubleValue];
	if ([obj isKindOfClass:[NSString class]]) return [(NSString *)obj doubleValue];
	return fallback;
}

static NSInteger SafeInt(id obj, NSInteger fallback) {
	if (obj == nil || obj == (id)[NSNull null]) return fallback;
	if ([obj isKindOfClass:[NSNumber class]]) return [obj integerValue];
	if ([obj isKindOfClass:[NSString class]]) return [(NSString *)obj integerValue];
	return fallback;
}

- (double)valueFromHighLow:(NSString *)text {
	// "高温 0℃" / "低温 -7℃" -> 数字
	// 不能先 scanUpToCharactersFromSet:decimalDigitCharacterSet 再 scanDouble：
	// decimalDigitCharacterSet 只包含 0-9，负号会被跳过去，
	// 于是 "低温 -7℃" 会解析出 +7，冬季所有温度符号都错。
	// 正确做法是定位第一个数字字符，再把它的前一位（如果是 '-'）一起纳入扫描起点。
	if (![text isKindOfClass:[NSString class]] || [text length] == 0) return 0;

	NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
	NSRange digitRange = [text rangeOfCharacterFromSet:digits];
	if (digitRange.location == NSNotFound) return 0;

	NSUInteger start = digitRange.location;
	if (start > 0) {
		unichar prev = [text characterAtIndex:start - 1];
		// ASCII '-' 或 Unicode 减号 U+2212
		if (prev == '-' || prev == (unichar)0x2212) {
			start -= 1;
		}
	}

	NSString *numberPart = [text substringFromIndex:start];
	NSScanner *sc = [NSScanner scannerWithString:numberPart];
	double v = 0;
	if ([sc scanDouble:&v]) return v;
	return 0;
}

- (NSString *)directionNameForDegrees:(double)deg {
	static const char *names[] = {"北风", "东北风", "东风", "东南风",
	                              "南风", "西南风", "西风", "西北风"};
	NSInteger idx = (NSInteger)((deg + 22.5) / 45.0) % 8;
	if (idx < 0) idx = 0;
	return [NSString stringWithUTF8String:names[idx]];
}

// "07:23" 与 "16:49" 之间的分钟数（日落 - 日出）
- (NSInteger)minutesBetween:(NSString *)start and:(NSString *)end {
	if (![start isKindOfClass:[NSString class]] || ![end isKindOfClass:[NSString class]]) return -1;
	if ([start length] < 5 || [end length] < 5) return -1;

	NSInteger sh = [[start substringWithRange:NSMakeRange(0, 2)] integerValue];
	NSInteger sm = [[start substringWithRange:NSMakeRange(3, 2)] integerValue];
	NSInteger eh = [[end substringWithRange:NSMakeRange(0, 2)] integerValue];
	NSInteger em = [[end substringWithRange:NSMakeRange(3, 2)] integerValue];

	NSInteger minutes = (eh * 60 + em) - (sh * 60 + sm);
	return (minutes > 0) ? minutes : -1;
}

- (BOOL)isDaytimeNow {	NSInteger h = [[[NSCalendar currentCalendar]
		components:NSHourCalendarUnit fromDate:[NSDate date]] hour];
	return (h >= 6 && h < 19);
}

// 用真实的日出日落判断是否白天。传入的是 "07:23" / "16:49" 形式的字符串。
// 解析失败时回落到固定 6-19 点。
- (BOOL)isDaytimeWithSunrise:(NSString *)sunrise sunset:(NSString *)sunset {
	if ([sunrise isKindOfClass:[NSString class]] && [sunset isKindOfClass:[NSString class]] &&
	    [sunrise length] >= 5 && [sunset length] >= 5) {
		NSInteger riseH = [[sunrise substringWithRange:NSMakeRange(0, 2)] integerValue];
		NSInteger riseM = [[sunrise substringWithRange:NSMakeRange(3, 2)] integerValue];
		NSInteger setH = [[sunset substringWithRange:NSMakeRange(0, 2)] integerValue];
		NSInteger setM = [[sunset substringWithRange:NSMakeRange(3, 2)] integerValue];

		NSDateComponents *comp = [[NSCalendar currentCalendar]
			components:NSHourCalendarUnit | NSMinuteCalendarUnit
			   fromDate:[NSDate date]];
		NSInteger nowMin = [comp hour] * 60 + [comp minute];
		NSInteger riseMin = riseH * 60 + riseM;
		NSInteger setMin = setH * 60 + setM;

		if (riseMin < setMin) {
			return (nowMin >= riseMin && nowMin < setMin);
		}
		// 极端情况下日出晚于日落（极昼/极夜或数据异常），回落到固定判断
	}
	return [self isDaytimeNow];
}

// "2026-12-09T14:00" -> "14时"
- (NSString *)hourLabelFromISO:(NSString *)iso {
	if (![iso isKindOfClass:[NSString class]] || [iso length] < 13) return @"--";
	NSRange r = NSMakeRange(11, 2);
	NSString *hh = [iso substringWithRange:r];
	return [NSString stringWithFormat:@"%ld时", (long)[hh integerValue]];
}

// "2026-12-09T14:00" -> "14:00"
- (NSString *)timeLabelFromISO:(NSString *)iso {
	if (![iso isKindOfClass:[NSString class]] || [iso length] < 16) return @"--:--";
	return [iso substringWithRange:NSMakeRange(11, 5)];
}

// "2026-12-09T07:23" -> "07:23"
- (NSString *)hourMinuteFromISO:(NSString *)iso {
	if (![iso isKindOfClass:[NSString class]] || [iso length] < 16) return @"--:--";
	return [iso substringWithRange:NSMakeRange(11, 5)];
}

// "2026-12-09" -> "12/09"
- (NSString *)monthDayLabelFromISO:(NSString *)iso {
	if (![iso isKindOfClass:[NSString class]] || [iso length] < 10) return @"";
	NSString *m = [iso substringWithRange:NSMakeRange(5, 2)];
	NSString *d = [iso substringWithRange:NSMakeRange(8, 2)];
	return [NSString stringWithFormat:@"%@/%@", m, d];
}

- (NSString *)weekdayLabelForISO:(NSString *)iso index:(NSInteger)index {
	if (index == 0) return @"今天";
	if (index == 1) return @"明天";
	NSArray *names = @[@"周日", @"周一", @"周二", @"周三", @"周四", @"周五", @"周六"];
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd"];
	[df setTimeZone:[NSTimeZone timeZoneWithName:@"Asia/Shanghai"]];
	NSDate *date = [df dateFromString:iso];
	if (date == nil) return @"--";
	NSCalendar *cal = [NSCalendar currentCalendar];
	// iOS 6 常量名：NSWeekdayCalendarUnit
	NSInteger wd = [[cal components:NSWeekdayCalendarUnit fromDate:date] weekday];
	// weekday: 1=周日 … 7=周六
	if (wd >= 1 && wd <= 7) return [names objectAtIndex:(wd - 1)];
	return @"--";
}

- (NSString *)weekdayLabelFromCNWeek:(NSString *)week index:(NSInteger)index {
	if (index == 0) return @"今天";
	if (index == 1) return @"明天";
	if ([week isKindOfClass:[NSString class]] && [week length] > 0) {
		// "星期三" -> "周三"
		NSString *short_ = [week stringByReplacingOccurrencesOfString:@"星期" withString:@"周"];
		return short_;
	}
	return @"--";
}

#pragma mark - 城市搜索

- (void)searchCitiesWithKeyword:(NSString *)keyword
                     completion:(void (^)(NSArray *, NSError *))completion {
	if (completion == nil) return;

	NSString *trimmed = [keyword stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([trimmed length] == 0) {
		completion([NSArray array], nil);
		return;
	}

	// 先查离线区划库（2728 个区县，带真实中心坐标）。
	// 这是"能搜到宝安区"的关键：Open-Meteo 对中国的区县覆盖极差，
	// 实测「宝安」只返回重庆和四川的同名乡镇，深圳宝安区根本搜不到。
	NSArray *local = [[RegionIndex shared] search:trimmed limit:20];
	if ([local count] > 0) {
		completion(local, nil);
		return;
	}

	// 离线库没结果：再走 Open-Meteo（覆盖国外地点）
	NSString *escaped = [trimmed stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
	if (escaped == nil) {
		completion([NSArray array], nil);
		return;
	}

	NSString *urlStr = [NSString stringWithFormat:
		@"http://geocoding-api.open-meteo.com/v1/search"
		 "?name=%@&count=8&language=zh&format=json", escaped];

	// 用同步请求放在后台队列，避免再写一套 delegate 状态机。
	// 超时收紧到 12 秒——搜索是交互操作，卡太久不如早点报错。
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]
		                                                  cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
		                                              timeoutInterval:12.0];
		[req setValue:kUserAgent forHTTPHeaderField:@"User-Agent"];

		NSURLResponse *resp = nil;
		NSError *err = nil;
		NSData *data = [NSURLConnection sendSynchronousRequest:req
		                                     returningResponse:&resp
		                                                 error:&err];
		NSMutableArray *results = [NSMutableArray array];

		if (data && err == nil) {
			id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
			if ([root isKindOfClass:[NSDictionary class]]) {
				NSArray *items = [root objectForKey:@"results"];
				if ([items isKindOfClass:[NSArray class]]) {
					for (NSDictionary *it in items) {
						if (![it isKindOfClass:[NSDictionary class]]) continue;
						NSString *name = [it objectForKey:@"name"];
						NSNumber *lat = [it objectForKey:@"latitude"];
						NSNumber *lon = [it objectForKey:@"longitude"];
						if (name == nil || lat == nil || lon == nil) continue;

						// 把省份拼进显示名，避免同名城市分不清。
						NSString *admin1 = [it objectForKey:@"admin1"];
						NSString *display = name;
						if ([admin1 isKindOfClass:[NSString class]] &&
						    ![admin1 isEqualToString:name] && [admin1 length] > 0) {
							display = [NSString stringWithFormat:@"%@ %@", name, admin1];
						}
						[results addObject:
							[City cityWithName:display
							          latitude:[lat doubleValue]
							         longitude:[lon doubleValue]]];
					}
				}
			}
		}

		dispatch_async(dispatch_get_main_queue(), ^{
			completion(results, err);
		});
	});
}

@end
