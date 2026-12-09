#import "WeatherService.h"
#import "Settings.h"
#import "RegionIndex.h"
#import "LegacyNetworkKit.h"

static NSString *const kUserAgent = @"WeatherIOS6/1.0 (iPhone; iPhone OS 6_1_3)";

@interface WeatherService ()
@property (nonatomic, strong) NSURLConnection *connection;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic, strong) City *pendingCity;
@property (nonatomic, assign) BOOL tryingFallback;
@property (nonatomic, strong) NSString *lastSourceName;
// Which provider the in-flight request is for. The old boolean above only
// described "primary vs fallback"; the new HTTPS sources need a third axis.
@property (nonatomic, assign) DataSourcePreference activeSource;
// LegacyNetworkKit replaces NSURLConnection for the actual transfer.
@property (nonatomic, strong) LNKTask *task;
@property (nonatomic, strong) NSString *finalURL;
@property (nonatomic, assign) NSInteger statusCode;
// NWS answers in two steps; this remembers the first one already happened.
@property (nonatomic, assign) BOOL nwsForecastStageDone;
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
	if (_task) {
		[_task cancel];
		self.task = nil;
	}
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
		@"https://api.open-meteo.com/v1/forecast"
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
		@"https://t.weather.itboy.net/api/weather/city/%@", city.cityKey]];
}

// Open-Meteo 的预报接口不返回空气质量，需要单独打 air-quality 接口。
// MET Norway Locationforecast 2.0：全球覆盖、无需 key、逐时数据完整。
// 只接受一个 User-Agent 标识（对方要求带联系信息），已在 kUserAgent 里给。
- (NSURL *)metNorwayURLForCity:(City *)city {
	if (city == nil) return nil;
	NSString *fmt =
		@"https://api.met.no/weatherapi/locationforecast/2.0/compact"
		 "?lat=%.4f&lon=%.4f";
	return [NSURL URLWithString:[NSString stringWithFormat:fmt,
		city.latitude, city.longitude]];
}

// wttr.in 的 JSON 接口：全球覆盖、无需 key，字段是嵌套的英文键。
- (NSURL *)wttrInURLForCity:(City *)city {
	if (city == nil) return nil;
	NSString *fmt = @"https://wttr.in/%.4f,%.4f?format=j1&lang=zh";
	return [NSURL URLWithString:[NSString stringWithFormat:fmt,
		city.latitude, city.longitude]];
}

// NWS 只覆盖美国，且要两段式：先按坐标查网格，再拉该网格的预报。
// 这里只构造第一段；第二段在 handleResponse 里用 Location 头跟进。
- (NSURL *)nwsURLForCity:(City *)city {
	if (city == nil) return nil;
	if (!DataSourceIsUSOnly(DataSourcePreferenceNWS)) return nil;   // 保持对称
	// 经度纬度顺序：NWS 要求 lat,lon，超出美国范围直接不给 URL。
	if (city.latitude < 24.0 || city.latitude > 50.0) return nil;
	if (city.longitude < -125.0 || city.longitude > -66.0) return nil;
	NSString *fmt = @"https://api.weather.gov/points/%.4f,%.4f";
	return [NSURL URLWithString:[NSString stringWithFormat:fmt,
		city.latitude, city.longitude]];
}

- (NSURL *)airQualityURLForCity:(City *)city {
	NSString *fmt =
		@"https://air-quality-api.open-meteo.com/v1/air-quality"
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

	// 新增的 HTTPS 源各自有独立的 URL 与解析器，先于旧的二选一逻辑处理。
	if (pref == DataSourcePreferenceMetNorway) {
		NSURL *u = [self metNorwayURLForCity:city];
		if (u != nil) {
			self.activeSource = DataSourcePreferenceMetNorway;
			[self startRequestWithURL:u];
			return;
		}
		NSLog(@"[WeatherIOS6] MET Norway 地址构造失败，退回主源");
	}
	if (pref == DataSourcePreferenceWttrIn) {
		NSURL *u = [self wttrInURLForCity:city];
		if (u != nil) {
			self.activeSource = DataSourcePreferenceWttrIn;
			[self startRequestWithURL:u];
			return;
		}
		NSLog(@"[WeatherIOS6] wttr.in 地址构造失败，退回主源");
	}
	if (pref == DataSourcePreferenceNWS) {
		NSURL *u = [self nwsURLForCity:city];
		if (u != nil) {
			self.activeSource = DataSourcePreferenceNWS;
			[self startRequestWithURL:u];
			return;
		}
		// NWS 只覆盖美国；境外城市直接退回主源而不是报错。
		NSLog(@"[WeatherIOS6] NWS 不覆盖该城市，退回主源");
	}

	if (pref == DataSourcePreferenceChinaMirror) {
		// 强制备源
		NSURL *url = [self chinaWeatherURLForCity:city];
		if (url != nil) {
			self.tryingFallback = YES;
			self.activeSource = DataSourcePreferenceChinaMirror;
			[self startRequestWithURL:url];
			return;
		}
		// 没有 cityKey 就退回主源，否则会直接失败
		NSLog(@"[WeatherIOS6] 强制备源但城市无 cityKey，退回主源");
	}

	NSURL *url = [self openMeteoURLForCity:city];
	self.activeSource = DataSourcePreferenceOpenMeteo;
	if (url == nil) {
		url = [self chinaWeatherURLForCity:city];
		self.tryingFallback = YES;
		self.activeSource = DataSourcePreferenceChinaMirror;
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

- (void)startRequestWithURL:(NSURL *)url {
	if (url == nil) {
		[self failWithMessage:@"无法构造请求地址"];
		return;
	}

	// The system stack on iOS 6 has no TLS 1.2, so the request goes through
	// LegacyNetworkKit, which links its own OpenSSL 3.5.8 and libcurl.
	// The delegate callbacks below keep their old shape, so the parsing code
	// above them is untouched.
	LNKRequest *req = [LNKRequest requestWithURL:[url absoluteString]];
	req.timeout = 25.0;
	[req setHeader:kUserAgent forName:@"User-Agent"];

	self.buffer = [[NSMutableData alloc] init];

	// Diagnostics go to the app's own log file. Calling the delegate's
	// variadic -log: through the runtime trips ARC's performSelector warning,
	// and a one-line append here is simpler than widening the protocol.
	{
		NSString *line = [NSString stringWithFormat:@"[%@] lnk: send %@ ca=%d\n",
			[[NSDate date] description], [url absoluteString],
			(int)([[LNKClient sharedClient] caBundlePath] != nil)];
		NSData *ld = [line dataUsingEncoding:NSUTF8StringEncoding];
		NSString *lp = @"/var/mobile/WeatherIOS6.log";
		NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:lp];
		if (fh) {
			[fh seekToEndOfFile];
			[fh writeData:ld];
			[fh closeFile];
		}
	}

	__block WeatherService *strongSelf = self;
	self.task = [[LNKClient sharedClient] sendRequest:req
		completion:^(LNKResponse *response, NSData *data, NSError *error) {
			WeatherService *svc = strongSelf;
			strongSelf = nil;
			if (svc == nil)
				return;
			[svc handleResponse:response data:data error:error];
		}];
	if (self.task == nil) {
		[self failWithMessage:@"连接创建失败"];
	}
}

// Bridges the LNK completion back into the existing delegate-style flow, so
// connection:didReceiveData: and friends still do the parsing.
- (void)handleResponse:(LNKResponse *)response data:(NSData *)data error:(NSError *)error {
	if (error != nil) {
		NSLog(@"[WeatherIOS6] request failed: %@ (tls=%ld)",
			[error localizedDescription],
			(long)([[error userInfo] objectForKey:LNKTLSErrorCodeKey]
				? [[[error userInfo] objectForKey:LNKTLSErrorCodeKey] integerValue] : -1));
		// A fallback source may still work; the retry logic stays unchanged.
		if ([self retryWithFallback])
			return;
		[self notifyFailure:error];
		return;
	}

	self.finalURL = response.finalURL;
	self.statusCode = response.statusCode;

	// The NSURLConnection delegate path guards every callback with
	// -isCurrentConnection:, which requires a live connection object. There is
	// none on this path, so the status handling below is done here instead of
	// through connection:didReceiveResponse:.
	NSInteger code = response.statusCode;
	if (code >= 300 && code < 400) {
		if (![self retryWithFallback]) {
			[self failWithMessage:[NSString stringWithFormat:
				@"服务端返回跳转 (%ld)，未跟随", (long)code]];
		}
		return;
	}
	if (code == 403 || code == 429) {
		[self failWithMessage:@"数据源限流，请过几分钟再试"];
		return;
	}
	if (code >= 400) {
		if (![self retryWithFallback]) {
			[self failWithMessage:[NSString stringWithFormat:@"服务端返回 %ld", (long)code]];
		}
		return;
	}

	self.buffer = data ? [NSMutableData dataWithData:data] : [[NSMutableData alloc] init];

	// NWS is two-step: /points answers the forecast URL, which needs its own
	// request. Handled here so the state machine stays in one place.
	if (self.activeSource == DataSourcePreferenceNWS && !self.nwsForecastStageDone) {
		NSString *next = nil;
		NSError *e = nil;
		[self parseNWSPoints:self.buffer nextURL:&next error:&e];
		if ([next length] > 0) {
			NSURL *u = [NSURL URLWithString:next];
			if (u != nil) {
				self.nwsForecastStageDone = YES;
				[self startRequestWithURL:u];
				return;
			}
		}
		if (![self retryWithFallback]) {
			[self notifyFailure:e ?: [NSError errorWithDomain:@"WeatherIOS6" code:-54
				userInfo:@{NSLocalizedDescriptionKey: @"NWS 网格查询失败"}]];
		}
		return;
	}

	[self parseBufferAsResponse];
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
	[self parseBufferAsResponse];
}

// The parsing half of the old delegate flow, without the connection guard: the
// LegacyNetworkKit path has no NSURLConnection to compare against.
- (void)parseBufferAsResponse {
	WeatherReport *report = nil;
	NSError *parseError = nil;

	// The active provider decides the parser. tryingFallback still describes the
	// old primary/fallback pair so that code keeps working unchanged.
	switch (self.activeSource) {
	case DataSourcePreferenceMetNorway:
		report = [self parseMetNorway:self.buffer error:&parseError];
		break;
	case DataSourcePreferenceWttrIn:
		report = [self parseWttrIn:self.buffer error:&parseError];
		break;
	case DataSourcePreferenceNWS:
		report = [self parseNWSForecast:self.buffer error:&parseError];
		break;
	case DataSourcePreferenceChinaMirror:
		report = [self parseChinaWeather:self.buffer error:&parseError];
		break;
	case DataSourcePreferenceOpenMeteo:
	case DataSourcePreferenceAuto:
	default:
		report = self.tryingFallback
			? [self parseChinaWeather:self.buffer error:&parseError]
			: [self parseOpenMeteo:self.buffer error:&parseError];
		break;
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
	if ([report.sourceName length] == 0)
		report.sourceName = self.tryingFallback ? @"中国天气网" : @"Open-Meteo";
	self.lastSourceName = report.sourceName;

	City *city = self.pendingCity;
	id<WeatherServiceDelegate> d = self.delegate;
	self.connection = nil;
	self.buffer = [[NSMutableData alloc] init];
	if ([d respondsToSelector:@selector(weatherService:didLoadReport:forCity:)]) {
		[d weatherService:self didLoadReport:report forCity:city];
	}

	// Open-Meteo 主源没有空气质量，单独补一次 AQI 请求。
	// 新源（MET/wttr/NWS）不补，避免额外请求与不匹配的坐标系。
	// 这是"锦上添花"的数据：失败不影响主信息展示。
	if (!self.tryingFallback && self.activeSource == DataSourcePreferenceOpenMeteo) {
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

#pragma mark - 解析：MET Norway

// MET Norway 的 compact 格式：timeseries 里每项带 instant.details 与
// next_1_hours / next_6_hours。符号码是符号名称字符串（clearsky_day 等），
// 需要映射到本项目的 WeatherCondition。
- (WeatherCondition)conditionFromMetSymbol:(NSString *)symbol {
	if (symbol == nil) return WeatherConditionUnknown;
	NSString *s = [symbol lowercaseString];
	if ([s rangeOfString:@"thunder"].location != NSNotFound) return WeatherConditionThunderstorm;
	if ([s rangeOfString:@"snow"].location != NSNotFound) return WeatherConditionSnow;
	if ([s rangeOfString:@"sleet"].location != NSNotFound) return WeatherConditionSnow;
	if ([s rangeOfString:@"rain"].location != NSNotFound) return WeatherConditionRain;
	if ([s rangeOfString:@"drizzle"].location != NSNotFound) return WeatherConditionDrizzle;
	if ([s rangeOfString:@"fog"].location != NSNotFound) return WeatherConditionFog;
	if ([s rangeOfString:@"partlycloudy"].location != NSNotFound) return WeatherConditionPartlyCloudy;
	if ([s rangeOfString:@"cloudy"].location != NSNotFound) return WeatherConditionCloudy;
	if ([s rangeOfString:@"fair"].location != NSNotFound) return WeatherConditionPartlyCloudy;
	if ([s rangeOfString:@"clear"].location != NSNotFound) return WeatherConditionClear;
	return WeatherConditionUnknown;
}

- (WeatherReport *)parseMetNorway:(NSData *)data error:(NSError **)error {
	NSError *jsonError = nil;
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (error) *error = jsonError ?: [NSError errorWithDomain:@"WeatherIOS6" code:-30
			userInfo:@{NSLocalizedDescriptionKey: @"MET Norway 返回不是 JSON 对象"}];
		return nil;
	}

	NSDictionary *props = [root objectForKey:@"properties"];
	NSArray *series = [props objectForKey:@"timeseries"];
	if (![series isKindOfClass:[NSArray class]] || [series count] == 0) {
		if (error) *error = [NSError errorWithDomain:@"WeatherIOS6" code:-31
			userInfo:@{NSLocalizedDescriptionKey: @"MET Norway 缺少 timeseries"}];
		return nil;
	}

	WeatherReport *r = [[WeatherReport alloc] init];
	NSDictionary *now = [series objectAtIndex:0];
	NSDictionary *details = [[now objectForKey:@"data"] objectForKey:@"instant"];
	details = [details objectForKey:@"details"];

	r.temperature = SafeDouble([details objectForKey:@"air_temperature"], 0);
	r.humidity = SafeInt([details objectForKey:@"relative_humidity"], -1);
	r.windSpeed = SafeDouble([details objectForKey:@"wind_speed"], 0) * 3.6;  // m/s -> km/h
	r.windGusts = SafeDouble([details objectForKey:@"wind_speed_of_gust"], 0) * 3.6;
	r.pressure = SafeDouble([details objectForKey:@"air_pressure_at_sea_level"], 0);
	r.dewPoint = SafeDouble([details objectForKey:@"dew_point_temperature"], -999);
	r.visibility = SafeDouble([details objectForKey:@"visibility"], -1);

	// 体感没有直接字段，用风冷近似；没有风速时退化为气温。
	double feels = r.temperature;
	if (r.windSpeed > 4.8 && r.temperature < 10.0)
		feels = 13.12 + 0.6215 * r.temperature
			- 11.37 * pow(r.windSpeed, 0.16)
			+ 0.3965 * r.temperature * pow(r.windSpeed, 0.16);
	r.apparentTemperature = feels;

	// 当前符号与降水在 next_1_hours
	NSDictionary *next1 = [[now objectForKey:@"data"] objectForKey:@"next_1_hours"];
	NSDictionary *summary = [next1 objectForKey:@"summary"];
	NSString *symbol = [summary objectForKey:@"symbol_code"];
	r.condition = [self conditionFromMetSymbol:symbol];
	r.conditionText = [WeatherReport textForCondition:r.condition];
	r.isDay = ([symbol rangeOfString:@"_day"].location != NSNotFound);
	r.precipitation = SafeDouble([[next1 objectForKey:@"details"] objectForKey:@"precipitation_amount"], 0);

	r.windDirection = [self directionNameForDegrees:
		SafeDouble([details objectForKey:@"wind_from_direction"], 0)];
	r.updateTime = [self timeLabelFromISO:[now objectForKey:@"time"]];
	r.sourceName = @"MET Norway";

	// 逐时：12 条
	NSMutableArray *hours = [NSMutableArray array];
	for (NSUInteger i = 0; i < [series count] && [hours count] < 12; i++) {
		NSDictionary *entry = [series objectAtIndex:i];
		NSDictionary *d = [[entry objectForKey:@"data"] objectForKey:@"instant"];
		d = [d objectForKey:@"details"];
		WeatherHour *h = [[WeatherHour alloc] init];
		h.timeLabel = [self hourLabelFromISO:[entry objectForKey:@"time"]];
		h.temperature = SafeDouble([d objectForKey:@"air_temperature"], 0);
		h.apparentTemp = h.temperature;
		NSDictionary *n1 = [[entry objectForKey:@"data"] objectForKey:@"next_1_hours"];
		NSString *sym = [[n1 objectForKey:@"summary"] objectForKey:@"symbol_code"];
		h.condition = [self conditionFromMetSymbol:sym];
		h.isDay = ([sym rangeOfString:@"_day"].location != NSNotFound);
		h.precipAmount = SafeDouble([[n1 objectForKey:@"details"] objectForKey:@"precipitation_amount"], 0);
		h.precipChance = h.precipAmount > 0.1 ? 60 : 0;
		[hours addObject:h];
	}
	r.hourly = hours;

	// 逐日：按日期聚合 timeseries
	NSMutableArray *days = [NSMutableArray array];
	NSMutableDictionary *byDate = [NSMutableDictionary dictionary];
	NSMutableArray *dateOrder = [NSMutableArray array];
	for (NSDictionary *entry in series) {
		NSString *t = [entry objectForKey:@"time"];   // 2026-12-10T00:00:00Z
		if ([t length] < 10) continue;
		NSString *day = [t substringToIndex:10];
		NSMutableArray *bucket = [byDate objectForKey:day];
		if (bucket == nil) {
			bucket = [NSMutableArray array];
			[byDate setObject:bucket forKey:day];
			[dateOrder addObject:day];
		}
		[bucket addObject:entry];
	}
	for (NSUInteger di = 0; di < [dateOrder count] && [days count] < 7; di++) {
		NSString *day = [dateOrder objectAtIndex:di];
		NSArray *bucket = [byDate objectForKey:day];
		double tmin = 999, tmax = -999, precip = 0, windMax = 0;
		WeatherCondition cond = WeatherConditionUnknown;
		for (NSDictionary *entry in bucket) {
			NSDictionary *d = [[entry objectForKey:@"data"] objectForKey:@"instant"];
			d = [d objectForKey:@"details"];
			double tt = SafeDouble([d objectForKey:@"air_temperature"], 0);
			if (tt < tmin) tmin = tt;
			if (tt > tmax) tmax = tt;
			double ws = SafeDouble([d objectForKey:@"wind_speed"], 0) * 3.6;
			if (ws > windMax) windMax = ws;
			NSDictionary *n6 = [[entry objectForKey:@"data"] objectForKey:@"next_6_hours"];
			if (n6) {
				precip += SafeDouble([[n6 objectForKey:@"details"] objectForKey:@"precipitation_amount"], 0);
				if (cond == WeatherConditionUnknown)
					cond = [self conditionFromMetSymbol:
						[[n6 objectForKey:@"summary"] objectForKey:@"symbol_code"]];
			}
		}
		WeatherDay *dd = [[WeatherDay alloc] init];
		dd.dateLabel = [NSString stringWithFormat:@"%@/%@",
			[day substringWithRange:NSMakeRange(5, 2)],
			[day substringWithRange:NSMakeRange(8, 2)]];
		dd.dayLabel = [days count] == 0 ? @"今天" : [self weekdayLabelFromDate:day];
		dd.tempMax = tmax;
		dd.tempMin = tmin;
		dd.condition = cond;
		dd.conditionText = [WeatherReport textForCondition:cond];
		dd.precipAmount = precip;
		dd.precipChance = precip > 0.1 ? 60 : 0;
		dd.windSpeedMax = windMax;
		[days addObject:dd];
	}
	r.daily = days;

	return r;
}

#pragma mark - 解析：wttr.in

- (WeatherCondition)conditionFromWttrCode:(NSString *)code {
	NSInteger c = [code integerValue];
	if (c == 113) return WeatherConditionClear;
	if (c == 116) return WeatherConditionPartlyCloudy;
	if (c == 119 || c == 122) return WeatherConditionCloudy;
	if (c == 143 || c == 248 || c == 260) return WeatherConditionFog;
	if (c >= 176 && c <= 177) return WeatherConditionRain;
	if (c >= 179 && c <= 185) return WeatherConditionSnow;
	if (c >= 200 && c <= 233) return WeatherConditionThunderstorm;
	if (c >= 263 && c <= 284) return WeatherConditionDrizzle;
	if (c >= 293 && c <= 311) return WeatherConditionRain;
	if (c >= 313 && c <= 321) return WeatherConditionDrizzle;
	if (c >= 323 && c <= 338) return WeatherConditionSnow;
	if (c >= 350 && c <= 359) return WeatherConditionRain;
	if (c >= 362 && c <= 377) return WeatherConditionSnow;
	if (c >= 386 && c <= 395) return WeatherConditionThunderstorm;
	return WeatherConditionUnknown;
}

- (WeatherReport *)parseWttrIn:(NSData *)data error:(NSError **)error {
	NSError *jsonError = nil;
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (error) *error = jsonError ?: [NSError errorWithDomain:@"WeatherIOS6" code:-40
			userInfo:@{NSLocalizedDescriptionKey: @"wttr.in 返回不是 JSON 对象"}];
		return nil;
	}

	NSArray *cur = [root objectForKey:@"current_condition"];
	if (![cur isKindOfClass:[NSArray class]] || [cur count] == 0) {
		if (error) *error = [NSError errorWithDomain:@"WeatherIOS6" code:-41
			userInfo:@{NSLocalizedDescriptionKey: @"wttr.in 缺少 current_condition"}];
		return nil;
	}

	WeatherReport *r = [[WeatherReport alloc] init];
	NSDictionary *c = [cur objectAtIndex:0];
	r.temperature = SafeDouble([c objectForKey:@"temp_C"], 0);
	r.apparentTemperature = SafeDouble([c objectForKey:@"FeelsLikeC"], 0);
	r.humidity = SafeInt([c objectForKey:@"humidity"], -1);
	r.windSpeed = SafeDouble([c objectForKey:@"windspeedKmph"], 0);
	r.pressure = SafeDouble([c objectForKey:@"pressure"], 0);
	r.visibility = SafeDouble([c objectForKey:@"visibility"], -1);
	r.uvIndex = SafeDouble([c objectForKey:@"uvIndex"], -1);

	NSString *code = [c objectForKey:@"weatherCode"];
	r.condition = [self conditionFromWttrCode:code];
	r.conditionText = [WeatherReport textForCondition:r.condition];

	NSArray *desc = [c objectForKey:@"weatherDesc"];
	if ([desc isKindOfClass:[NSArray class]] && [desc count] > 0) {
		NSString *zh = [[desc objectAtIndex:0] objectForKey:@"value"];
		// wttr.in ignores lang=zh for several strings and answers English.
		// Keep the code-derived Chinese text unless the answer is Chinese,
		// which is cheaper than a translation table and never shows English
		// in a Chinese UI.
		BOOL hasCJK = NO;
		for (NSUInteger i = 0; i < [zh length]; i++) {
			unichar ch = [zh characterAtIndex:i];
			if (ch >= 0x4E00 && ch <= 0x9FFF) { hasCJK = YES; break; }
		}
		if (hasCJK) r.conditionText = zh;
	}

	NSString *windDir = [c objectForKey:@"winddir16Point"];
	if ([windDir isKindOfClass:[NSString class]])
		r.windDirection = windDir;

	r.isDay = YES;   // wttr.in 不给 is_day，按白天处理
	r.updateTime = [c objectForKey:@"localObsDateTime"];
	r.sourceName = @"wttr.in";

	// 逐时：weather 数组里每项 3 小时一档
	NSMutableArray *hours = [NSMutableArray array];
	NSArray *weather = [root objectForKey:@"weather"];
	if ([weather isKindOfClass:[NSArray class]] && [weather count] > 0) {
		NSArray *hourly = [[weather objectAtIndex:0] objectForKey:@"hourly"];
		if ([hourly isKindOfClass:[NSArray class]]) {
			for (NSDictionary *h in hourly) {
				if ([hours count] >= 12) break;
				WeatherHour *wh = [[WeatherHour alloc] init];
				NSString *tt = [h objectForKey:@"time"];   // "0".."2100"
				NSInteger v = [tt integerValue];
				wh.timeLabel = [NSString stringWithFormat:@"%ld时", (long)(v / 100)];
				wh.temperature = SafeDouble([h objectForKey:@"tempC"], 0);
				wh.apparentTemp = SafeDouble([h objectForKey:@"FeelsLikeC"], wh.temperature);
				NSString *hc = [h objectForKey:@"weatherCode"];
				wh.condition = [self conditionFromWttrCode:hc];
				wh.precipChance = SafeInt([h objectForKey:@"chanceofrain"], 0);
				wh.precipAmount = SafeDouble([h objectForKey:@"precipMM"], 0);
				wh.isDay = ([wh.timeLabel integerValue] >= 6 && [wh.timeLabel integerValue] < 18);
				[hours addObject:wh];
			}
		}
	}
	r.hourly = hours;

	// 逐日
	NSMutableArray *days = [NSMutableArray array];
	if ([weather isKindOfClass:[NSArray class]]) {
		for (NSUInteger i = 0; i < [weather count] && [days count] < 7; i++) {
			NSDictionary *w = [weather objectAtIndex:i];
			WeatherDay *d = [[WeatherDay alloc] init];
			NSString *date = [w objectForKey:@"date"];   // 2026-12-10
			d.dateLabel = [date length] == 10
				? [NSString stringWithFormat:@"%@/%@",
					[date substringWithRange:NSMakeRange(5, 2)],
					[date substringWithRange:NSMakeRange(8, 2)]]
				: date;
			d.dayLabel = i == 0 ? @"今天" : [self weekdayLabelFromDate:date];
			d.tempMax = SafeDouble([w objectForKey:@"maxtempC"], 0);
			d.tempMin = SafeDouble([w objectForKey:@"mintempC"], 0);
			NSArray *h = [w objectForKey:@"hourly"];
			NSString *hc = nil;
			if ([h isKindOfClass:[NSArray class]] && [h count] > 0)
				hc = [[h objectAtIndex:0] objectForKey:@"weatherCode"];
			d.condition = [self conditionFromWttrCode:hc];
			d.conditionText = [WeatherReport textForCondition:d.condition];
			[days addObject:d];
		}
	}
	r.daily = days;

	return r;
}

#pragma mark - 解析：NWS（美国）

// NWS 是两段式：第一段 /points 返回 forecast 地址，第二段才是预报。
- (WeatherReport *)parseNWSPoints:(NSData *)data nextURL:(NSString **)nextURL error:(NSError **)error {
	NSError *jsonError = nil;
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (error) *error = jsonError ?: [NSError errorWithDomain:@"WeatherIOS6" code:-50
			userInfo:@{NSLocalizedDescriptionKey: @"NWS points 返回不是 JSON 对象"}];
		return nil;
	}
	NSDictionary *props = [root objectForKey:@"properties"];
	NSString *forecast = [props objectForKey:@"forecast"];
	if (![forecast isKindOfClass:[NSString class]] || [forecast length] == 0) {
		if (error) *error = [NSError errorWithDomain:@"WeatherIOS6" code:-51
			userInfo:@{NSLocalizedDescriptionKey: @"NWS 未返回 forecast 地址"}];
		return nil;
	}
	if (nextURL) *nextURL = forecast;
	return nil;   // 第二段才产出报告
}

- (WeatherReport *)parseNWSForecast:(NSData *)data error:(NSError **)error {
	NSError *jsonError = nil;
	id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonError];
	if (![root isKindOfClass:[NSDictionary class]]) {
		if (error) *error = jsonError ?: [NSError errorWithDomain:@"WeatherIOS6" code:-52
			userInfo:@{NSLocalizedDescriptionKey: @"NWS forecast 返回不是 JSON 对象"}];
		return nil;
	}
	NSDictionary *props = [root objectForKey:@"properties"];
	NSArray *periods = [props objectForKey:@"periods"];
	if (![periods isKindOfClass:[NSArray class]] || [periods count] == 0) {
		if (error) *error = [NSError errorWithDomain:@"WeatherIOS6" code:-53
			userInfo:@{NSLocalizedDescriptionKey: @"NWS 缺少 periods"}];
		return nil;
	}

	WeatherReport *r = [[WeatherReport alloc] init];
	NSDictionary *first = [periods objectAtIndex:0];
	r.temperature = SafeDouble([first objectForKey:@"temperature"], 0);
	if ([[first objectForKey:@"temperatureUnit"] isEqualToString:@"F"])
		r.temperature = (r.temperature - 32.0) * 5.0 / 9.0;
	r.apparentTemperature = r.temperature;
	r.conditionText = [first objectForKey:@"shortForecast"];
	r.condition = [WeatherReport conditionFromChineseText:r.conditionText];
	r.isDay = [[first objectForKey:@"isDaytime"] boolValue];
	r.windSpeed = SafeDouble([first objectForKey:@"windSpeed"], 0);
	r.windDirection = [first objectForKey:@"windDirection"];
	r.updateTime = [first objectForKey:@"name"];
	r.sourceName = @"NWS";

	// NWS 的 periods 是昼夜交替，取每天的白天项作为该日的日值。
	NSMutableArray *days = [NSMutableArray array];
	NSMutableArray *dateOrder = [NSMutableArray array];
	NSMutableDictionary *byDate = [NSMutableDictionary dictionary];
	for (NSDictionary *p in periods) {
		NSString *st = [p objectForKey:@"startTime"];   // 2026-12-10T06:00:00-08:00
		if ([st length] < 10) continue;
		NSString *day = [st substringToIndex:10];
		NSMutableArray *b = [byDate objectForKey:day];
		if (b == nil) {
			b = [NSMutableArray array];
			[byDate setObject:b forKey:day];
			[dateOrder addObject:day];
		}
		[b addObject:p];
	}
	for (NSUInteger i = 0; i < [dateOrder count] && [days count] < 7; i++) {
		NSString *day = [dateOrder objectAtIndex:i];
		NSArray *b = [byDate objectForKey:day];
		double tmin = 999, tmax = -999;
		NSString *text = nil;
		BOOL isDay = NO;
		for (NSDictionary *p in b) {
			double t = SafeDouble([p objectForKey:@"temperature"], 0);
			if ([[p objectForKey:@"temperatureUnit"] isEqualToString:@"F"])
				t = (t - 32.0) * 5.0 / 9.0;
			if (t < tmin) tmin = t;
			if (t > tmax) tmax = t;
			if ([[p objectForKey:@"isDaytime"] boolValue]) {
				text = [p objectForKey:@"shortForecast"];
				isDay = YES;
			}
		}
		(void)isDay;
		WeatherDay *d = [[WeatherDay alloc] init];
		d.dateLabel = [NSString stringWithFormat:@"%@/%@",
			[day substringWithRange:NSMakeRange(5, 2)],
			[day substringWithRange:NSMakeRange(8, 2)]];
		d.dayLabel = i == 0 ? @"今天" : [self weekdayLabelFromDate:day];
		d.tempMax = tmax;
		d.tempMin = tmin;
		d.conditionText = text;
		d.condition = [WeatherReport conditionFromChineseText:text];
		[days addObject:d];
	}
	r.daily = days;
	r.hourly = [NSArray array];
	return r;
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

// "2026-12-10T14:00:00Z" -> "14时". The ISO strings the new sources return
// always carry the hour at offsets 11..12, so a substring is enough and avoids
// an NSDateFormatter per row.
// "2026-12-10" -> "周三"
- (NSString *)weekdayLabelFromDate:(NSString *)ymd {
	if (![ymd isKindOfClass:[NSString class]] || [ymd length] < 10)
		return @"";
	static NSString *names[7] = {@"周日", @"周一", @"周二", @"周三",
	                             @"周四", @"周五", @"周六"};
	static NSCalendar *cal = nil;
	if (cal == nil)
		cal = [NSCalendar currentCalendar];
	NSDateComponents *c = [[NSDateComponents alloc] init];
	[c setYear:[[ymd substringWithRange:NSMakeRange(0, 4)] integerValue]];
	[c setMonth:[[ymd substringWithRange:NSMakeRange(5, 2)] integerValue]];
	[c setDay:[[ymd substringWithRange:NSMakeRange(8, 2)] integerValue]];
	NSDate *d = [cal dateFromComponents:c];
	if (d == nil) return @"";
	NSInteger wd = [[cal components:NSWeekdayCalendarUnit fromDate:d] weekday] - 1;
	if (wd < 0 || wd > 6) return @"";
	return names[wd];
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
		@"https://geocoding-api.open-meteo.com/v1/search"
		 "?name=%@&count=8&language=zh&format=json", escaped];

	// 用同步语义放在后台队列：后台线程上泵 run loop 等 completion，
	// 与原来的 sendSynchronousRequest 用法等价，但走的是自带 OpenSSL 的堆栈。
	// 超时收紧到 12 秒——搜索是交互操作，卡太久不如早点报错。
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		LNKRequest *req = [LNKRequest requestWithURL:urlStr];
		req.timeout = 12.0;
		[req setHeader:kUserAgent forName:@"User-Agent"];

		__block BOOL done = NO;
		__block NSData *data = nil;
		__block NSError *err = nil;

		[[LNKClient sharedClient] sendRequest:req
			completion:^(LNKResponse *response, NSData *body, NSError *e) {
				data = body;
				err = e;
				done = YES;
			}];

		NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:14.0];
		while (!done && [deadline timeIntervalSinceNow] > 0) {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
			                         beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}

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
