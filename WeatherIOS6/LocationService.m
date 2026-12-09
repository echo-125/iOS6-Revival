#import "LocationService.h"

static NSString *const kUserAgent = @"WeatherIOS6/1.0 (iPhone; iPhone OS 6_1_3)";

// BigDataCloud 即使传 localityLanguage=zh，部分地名仍是繁体（如"越秀區"）。
// 这里做常用字的繁转简，覆盖行政区划里高频出现的字。
// 不引入完整转换表：区划名里的繁体字集中在"區/縣/市/東/西/南/北/龙/门"这几类。
static NSString *SimplifyChinese(NSString *s) {
	if ([s length] == 0) return s;

	static NSDictionary *map = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		map = @{
			@"區": @"区", @"縣": @"县", @"鎮": @"镇", @"鄉": @"乡", @"東": @"东", @"灣": @"湾",
			@"龍": @"龙", @"門": @"门", @"島": @"岛", @"陽": @"阳", @"陰": @"阴", @"華": @"华",
			@"寧": @"宁", @"廈": @"厦", @"廣": @"广", @"貴": @"贵", @"雲": @"云", @"遼": @"辽",
			@"陝": @"陕", @"肅": @"肃", @"瓊": @"琼", @"蘇": @"苏", @"浙": @"浙", @"義": @"义",
			@"興": @"兴", @"慶": @"庆", @"濟": @"济", @"瀘": @"泸", @"臺": @"台", @"萬": @"万",
			@"豐": @"丰", @"順": @"顺", @"臨": @"临", @"週": @"周", @"運": @"运", @"連": @"连",
			@"錦": @"锦", @"鐵": @"铁", @"長": @"长", @"張": @"张", @"嶽": @"岳", @"瀾": @"澜",
			@"灤": @"滦", @"灃": @"沣", @"鶴": @"鹤", @"鷹": @"鹰", @"鳳": @"凤", @"龜": @"龟",
			@"頭": @"头", @"腳": @"脚", @"橋": @"桥", @"莊": @"庄", @"營": @"营", @"園": @"园",
			@"圓": @"圆", @"國": @"国", @"圖": @"图", @"團": @"团", @"場": @"场", @"學": @"学",
			@"宮": @"宫", @"館": @"馆", @"廠": @"厂", @"廳": @"厅", @"麼": @"么", @"黃": @"黄",
			@"蘭": @"兰", @"葉": @"叶", @"藥": @"药", @"號": @"号", @"稱": @"称", @"種": @"种",
			@"綫": @"线", @"線": @"线", @"廟": @"庙", @"後": @"后", @"樓": @"楼", @"樹": @"树",
			@"壇": @"坛", @"墳": @"坟", @"墻": @"墙", @"壩": @"坝", @"變": @"变", @"溝": @"沟",
			@"漁": @"渔", @"澤": @"泽", @"濃": @"浓", @"澗": @"涧", @"澮": @"浍", @"濱": @"滨",
			@"灘": @"滩", @"煙": @"烟", @"熱": @"热", @"燈": @"灯", @"靈": @"灵", @"爐": @"炉",
			@"爾": @"尔", @"牆": @"墙", @"獎": @"奖", @"獸": @"兽", @"獻": @"献", @"瑪": @"玛",
			@"環": @"环", @"產": @"产", @"畫": @"画", @"當": @"当", @"疇": @"畴", @"療": @"疗",
			@"鹽": @"盐", @"監": @"监", @"盡": @"尽", @"礦": @"矿", @"碼": @"码", @"礎": @"础",
			@"禮": @"礼", @"穩": @"稳", @"窮": @"穷", @"競": @"竞", @"筆": @"笔", @"節": @"节",
			@"範": @"范", @"築": @"筑", @"簡": @"简", @"籃": @"篮", @"糧": @"粮", @"紀": @"纪",
			@"紅": @"红", @"級": @"级", @"純": @"纯", @"紹": @"绍", @"終": @"终", @"組": @"组",
			@"結": @"结", @"給": @"给", @"統": @"统", @"絲": @"丝", @"經": @"经", @"綠": @"绿",
			@"維": @"维", @"綱": @"纲", @"網": @"网", @"緊": @"紧", @"緒": @"绪", @"練": @"练",
			@"縮": @"缩", @"總": @"总", @"績": @"绩", @"織": @"织", @"繼": @"继", @"續": @"续",
			@"纜": @"缆", @"罷": @"罢", @"羅": @"罗", @"聯": @"联", @"聰": @"聪", @"聲": @"声",
			@"職": @"职", @"聽": @"听", @"脅": @"胁", @"腦": @"脑", @"臉": @"脸", @"舉": @"举",
			@"舊": @"旧", @"艙": @"舱", @"艦": @"舰", @"藝": @"艺", @"處": @"处", @"蟲": @"虫",
			@"衛": @"卫", @"衝": @"冲", @"補": @"补", @"裏": @"里", @"裡": @"里", @"裝": @"装",
			@"製": @"制", @"複": @"复", @"見": @"见", @"規": @"规", @"視": @"视", @"親": @"亲",
			@"覺": @"觉", @"觀": @"观", @"觸": @"触", @"計": @"计", @"訂": @"订", @"認": @"认",
			@"討": @"讨", @"讓": @"让", @"訓": @"训", @"議": @"议", @"訊": @"讯", @"記": @"记",
			@"講": @"讲", @"許": @"许", @"論": @"论", @"設": @"设", @"訪": @"访", @"證": @"证",
			@"評": @"评", @"識": @"识", @"譯": @"译", @"護": @"护", @"讀": @"读", @"讎": @"仇",
			@"貝": @"贝", @"負": @"负", @"財": @"财", @"貢": @"贡", @"貨": @"货", @"販": @"贩",
			@"貧": @"贫", @"購": @"购", @"賽": @"赛", @"贊": @"赞", @"贈": @"赠", @"趕": @"赶",
			@"趙": @"赵", @"躍": @"跃", @"車": @"车", @"軌": @"轨", @"軍": @"军", @"軒": @"轩",
			@"軟": @"软", @"軸": @"轴", @"較": @"较", @"載": @"载", @"輕": @"轻", @"輛": @"辆",
			@"輝": @"辉", @"輪": @"轮", @"輸": @"输", @"轉": @"转", @"辦": @"办", @"農": @"农",
			@"迴": @"回", @"這": @"这", @"進": @"进", @"遊": @"游", @"過": @"过", @"達": @"达",
			@"違": @"违", @"遠": @"远", @"遜": @"逊", @"適": @"适", @"選": @"选", @"遺": @"遗",
			@"郵": @"邮", @"鄰": @"邻", @"醞": @"酝", @"釋": @"释", @"針": @"针", @"鈴": @"铃",
			@"鉛": @"铅", @"銀": @"银", @"銅": @"铜", @"鋼": @"钢", @"錄": @"录", @"錢": @"钱",
			@"錫": @"锡", @"鍵": @"键", @"鏡": @"镜", @"鐘": @"钟", @"鑄": @"铸", @"鑒": @"鉴",
			@"閃": @"闪", @"閉": @"闭", @"開": @"开", @"閏": @"闰", @"閑": @"闲", @"間": @"间",
			@"閘": @"闸", @"閱": @"阅", @"闊": @"阔", @"闆": @"板", @"關": @"关", @"陸": @"陆",
			@"隊": @"队", @"階": @"阶", @"際": @"际", @"隨": @"随", @"險": @"险", @"隱": @"隐",
			@"雙": @"双", @"雜": @"杂", @"雞": @"鸡", @"離": @"离", @"難": @"难", @"電": @"电",
			@"靜": @"静", @"韻": @"韵", @"頁": @"页", @"頂": @"顶", @"項": @"项", @"須": @"须",
			@"預": @"预", @"頌": @"颂", @"領": @"领", @"頗": @"颇", @"頸": @"颈", @"頻": @"频",
			@"顆": @"颗", @"題": @"题", @"顏": @"颜", @"願": @"愿", @"類": @"类", @"顧": @"顾",
			@"顯": @"显", @"風": @"风", @"飛": @"飞", @"餐": @"餐", @"飯": @"饭", @"飲": @"饮",
			@"飼": @"饲", @"餘": @"余", @"馬": @"马", @"駐": @"驻", @"駕": @"驾", @"騎": @"骑",
			@"騰": @"腾", @"驅": @"驱", @"驗": @"验", @"髏": @"髅", @"髮": @"发", @"鬥": @"斗",
			@"魚": @"鱼", @"鮮": @"鲜", @"鯉": @"鲤", @"鯨": @"鲸", @"鱗": @"鳞", @"鳥": @"鸟",
			@"鳴": @"鸣", @"鴻": @"鸿", @"鵝": @"鹅", @"鸚": @"鹦", @"鹵": @"卤", @"麥": @"麦",
			@"點": @"点", @"黨": @"党", @"鼓": @"鼓", @"鼠": @"鼠", @"齒": @"齿", @"齡": @"龄",
		};
	});

	NSMutableString *out = [NSMutableString stringWithCapacity:[s length]];
	for (NSUInteger i = 0; i < [s length]; i++) {
		unichar c = [s characterAtIndex:i];
		NSString *ch = [NSString stringWithCharacters:&c length:1];
		NSString *sim = [map objectForKey:ch];
		[out appendString:sim ?: ch];
	}
	return out;
}

@interface LocationService ()
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, assign) BOOL isLocating;
@property (nonatomic, assign) BOOL coreLocationFailed;
@property (nonatomic, assign) BOOL finished;
@end

@implementation LocationService

- (id)init {
	self = [super init];
	if (self) {
		_isLocating = NO;
		_coreLocationFailed = NO;
		_finished = NO;
	}
	return self;
}

- (void)cancel {
	_finished = YES;
	_isLocating = NO;
	if (_manager) {
		[_manager stopUpdatingLocation];
		_manager.delegate = nil;
		self.manager = nil;
	}
}

- (void)startLocating {
	[self cancel];
	_finished = NO;
	_isLocating = YES;
	_coreLocationFailed = NO;

	// 越狱设备上 CoreLocation 需要授权。若没有 TCC 记录会静默失败，
	// 所以给一个短超时，超时就转 IP 定位。
	if ([CLLocationManager locationServicesEnabled] == NO) {
		[self fallbackToIP];
		return;
	}

	self.manager = [[CLLocationManager alloc] init];
	self.manager.delegate = self;
	// iOS 6 没有 requestWhenInUseAuthorization，直接 startUpdatingLocation
	self.manager.desiredAccuracy = kCLLocationAccuracyKilometer;
	self.manager.distanceFilter = 500.0;
	[self.manager startUpdatingLocation];

	// 8 秒拿不到就转 IP 定位（越狱 App 常见：无授权、无提示、永远不回调）
	[self performSelector:@selector(locationTimeout)
	           withObject:nil
	           afterDelay:8.0];
}

- (void)locationTimeout {
	if (_finished) return;
	_coreLocationFailed = YES;
	[self fallbackToIP];
}

#pragma mark - CoreLocation 回调

- (void)locationManager:(CLLocationManager *)manager
    didUpdateToLocation:(CLLocation *)newLocation
           fromLocation:(CLLocation *)oldLocation {
	// iOS 6 用这个旧回调（didUpdateLocations: 是 iOS 6 才加的，但签名不同）
	if (_finished) return;
	_finished = YES;
	_isLocating = NO;
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(locationTimeout)
	                                           object:nil];
	[manager stopUpdatingLocation];

	CLLocationCoordinate2D c = newLocation.coordinate;
	// 精度判断：水平精度小于 2km 视为可靠
	BOOL precise = (newLocation.horizontalAccuracy > 0 &&
	                newLocation.horizontalAccuracy <= 2000.0);

	NSLog(@"[WeatherIOS6] CoreLocation 成功: (%.4f, %.4f) 精度=%.0fm",
	      c.latitude, c.longitude, newLocation.horizontalAccuracy);

	// 先反查地名，再回调
	[[self class] reverseGeocodeLatitude:c.latitude longitude:c.longitude
	                          completion:^(NSString *display, NSString *district,
	                                       NSString *city, NSString *province) {
		LocationService *strongSelf = self;
		if (strongSelf == nil) return;
		NSString *name = display;
		if ([name length] == 0) {
			name = precise ? @"当前位置" : @"附近";
		}
		id<LocationServiceDelegate> d = strongSelf.delegate;
		if ([d respondsToSelector:@selector(locationService:didLocateWithName:latitude:longitude:precise:)]) {
			[d locationService:strongSelf didLocateWithName:name
			          latitude:c.latitude longitude:c.longitude precise:precise];
		}
	}];
}

- (void)locationManager:(CLLocationManager *)manager
       didFailWithError:(NSError *)error {
	if (_finished) return;
	_finished = YES;
	_isLocating = NO;
	[NSObject cancelPreviousPerformRequestsWithTarget:self
	                                         selector:@selector(locationTimeout)
	                                           object:nil];
	[manager stopUpdatingLocation];

	NSLog(@"[WeatherIOS6] CoreLocation 失败: %@ -> 转 IP 定位",
	      [error localizedDescription]);
	_coreLocationFailed = YES;

	// CoreLocation 失败不直接报错，先试 IP 定位
	_finished = NO;
	[self fallbackToIP];
}

#pragma mark - IP 定位兜底

- (void)fallbackToIP {
	[self.manager stopUpdatingLocation];
	self.manager.delegate = nil;
	self.manager = nil;

	NSLog(@"[WeatherIOS6] 使用 IP 定位");

	// ip-api.com 免费、无需 key、支持 HTTP（iOS 6 必须 HTTP）
	NSString *urlStr = @"http://ip-api.com/json/?fields=status,country,regionName,"
	                   @"city,district,lat,lon,isp,query";
	NSURL *url = [NSURL URLWithString:urlStr];
	if (url == nil) {
		[self notifyFailure:@"无法构造定位请求"];
		return;
	}

	NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
	                                                   cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
	                                               timeoutInterval:15.0];
	[req setValue:kUserAgent forHTTPHeaderField:@"User-Agent"];

	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSURLResponse *resp = nil;
		NSError *err = nil;
		NSData *data = [NSURLConnection sendSynchronousRequest:req
		                                     returningResponse:&resp
		                                                 error:&err];
		if (data == nil || err != nil) {
			dispatch_async(dispatch_get_main_queue(), ^{
				[self notifyFailure:[err localizedDescription] ?: @"IP 定位失败"];
			});
			return;
		}

		NSString *city = nil;
		NSString *region = nil;
		double lat = 0, lon = 0;
		BOOL ok = NO;

		id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if ([root isKindOfClass:[NSDictionary class]]) {
			NSString *status = [root objectForKey:@"status"];
			if ([status isEqualToString:@"success"]) {
				id cityRaw = [root objectForKey:@"city"];
				city = [cityRaw isKindOfClass:[NSString class]]
				     ? SimplifyChinese(cityRaw) : nil;
				id regionRaw = [root objectForKey:@"regionName"];
				region = [regionRaw isKindOfClass:[NSString class]] ? regionRaw : nil;
				NSNumber *latN = [root objectForKey:@"lat"];
				NSNumber *lonN = [root objectForKey:@"lon"];
				if (latN && lonN) {
					lat = [latN doubleValue];
					lon = [lonN doubleValue];
					ok = YES;
				}
			}
		}

		if (!ok) {
			dispatch_async(dispatch_get_main_queue(), ^{
				[self notifyFailure:@"IP 定位未返回坐标"];
			});
			return;
		}

		NSLog(@"[WeatherIOS6] IP 定位: %@ %@ (%.3f, %.3f)", region, city, lat, lon);

		// IP 定位只到城市级，再反查一次能补出区县名
		[[self class] reverseGeocodeLatitude:lat longitude:lon
		                          completion:^(NSString *display, NSString *district,
		                                       NSString *cityName, NSString *province) {
			LocationService *strongSelf = self;
			if (strongSelf == nil) return;

			NSString *name = display;
			if ([name length] == 0) {
				name = city ?: @"当前位置";
			}
			id<LocationServiceDelegate> d = strongSelf.delegate;
			if ([d respondsToSelector:@selector(locationService:didLocateWithName:latitude:longitude:precise:)]) {
				// IP 定位不精确，precise = NO
				[d locationService:strongSelf didLocateWithName:name
				          latitude:lat longitude:lon precise:NO];
			}
		}];
	});
}

- (void)notifyFailure:(NSString *)msg {
	_isLocating = NO;
	id<LocationServiceDelegate> d = self.delegate;
	NSError *e = [NSError errorWithDomain:@"WeatherIOS6Location"
	                                 code:-1
	                             userInfo:@{NSLocalizedDescriptionKey:
	                                        msg ?: @"定位失败"}];
	if ([d respondsToSelector:@selector(locationService:didFailWithError:)]) {
		[d locationService:self didFailWithError:e];
	}
}

#pragma mark - 反向地理编码

+ (void)reverseGeocodeLatitude:(double)lat
                     longitude:(double)lon
                    completion:(void (^)(NSString *, NSString *, NSString *, NSString *))completion {
	if (completion == nil) return;

	// BigDataCloud 免费、无需 key、支持 HTTP。
	// localityLanguage=zh 返回简体中文（注意：部分结果可能仍是繁体）。
	NSString *urlStr = [NSString stringWithFormat:
		@"http://api.bigdatacloud.net/data/reverse-geocode-client"
		 "?latitude=%.5f&longitude=%.5f&localityLanguage=zh", lat, lon];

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

		NSString *display = nil;
		NSString *district = nil;
		NSString *city = nil;
		NSString *province = nil;

		if (data && err == nil) {
			id root = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
			if ([root isKindOfClass:[NSDictionary class]]) {
				// NSJSONSerialization 把 JSON null 变成 NSNull；SimplifyChinese
				// 首行就调 [s length]，直接传 NSNull 会抛异常崩溃。
				id cityRaw = [root objectForKey:@"city"];
				city = [cityRaw isKindOfClass:[NSString class]]
				     ? SimplifyChinese(cityRaw) : nil;

				// administrative 数组按 order 从小到大 = 大区划到小区划
				NSDictionary *li = [root objectForKey:@"localityInfo"];
				NSArray *admin = [li objectForKey:@"administrative"];
				if ([admin isKindOfClass:[NSArray class]]) {
					// 按 order 排序，取最细两级
					NSArray *sorted = [admin sortedArrayUsingComparator:
						^NSComparisonResult(id a, id b) {
							NSInteger oa = [[(NSDictionary *)a objectForKey:@"order"] integerValue];
							NSInteger ob = [[(NSDictionary *)b objectForKey:@"order"] integerValue];
							if (oa < ob) return NSOrderedAscending;
							if (oa > ob) return NSOrderedDescending;
							return NSOrderedSame;
						}];
					NSMutableArray *names = [NSMutableArray array];
					for (NSDictionary *a in sorted) {
						NSString *n = [a objectForKey:@"name"];
						if ([n isKindOfClass:[NSString class]] && [n length] > 0) {
							[names addObject:n];
						}
					}
					// names 形如: 中华人民共和国 > 广东省 > 广州市 > 越秀区 > 某街道
					// BigDataCloud 有的返回繁体，统一转简体
					NSMutableArray *simplified = [NSMutableArray array];
					for (NSString *n in names) {
						[simplified addObject:SimplifyChinese(n)];
					}
					names = simplified;

					if ([names count] >= 3) {
						province = [names objectAtIndex:1];
					}
					if ([names count] >= 4) {
						NSString *candidate = [names objectAtIndex:[names count] - 1];
						// 最后一级通常是街道，倒数第二级是区县
						if ([candidate hasSuffix:@"道"] || [candidate hasSuffix:@"镇"] ||
						    [candidate hasSuffix:@"乡"]) {
							district = [names objectAtIndex:[names count] - 2];
						} else {
							district = candidate;
						}
					}
					// 展示名：区县 + 街道（有街道就带上，这是"尽量精细"）
					NSMutableArray *disp = [NSMutableArray array];
					if (city && [city length] > 0) [disp addObject:city];
					if (district && [district length] > 0 &&
					    ![district isEqualToString:city]) {
						[disp addObject:district];
					}
					if ([names count] >= 5) {
						NSString *last = [names lastObject];
						if ([last hasSuffix:@"道"] || [last hasSuffix:@"镇"] ||
						    [last hasSuffix:@"乡"]) {
							[disp addObject:last];
						}
					}
					if ([disp count] > 0) {
						display = [disp componentsJoinedByString:@" · "];
					}
				}
			}
		}

		dispatch_async(dispatch_get_main_queue(), ^{
			completion(display, district, city, province);
		});
	});
}

@end
