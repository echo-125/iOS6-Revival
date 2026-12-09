#import "CityStore.h"

@implementation City

+ (City *)cityWithName:(NSString *)name
               cityKey:(NSString *)cityKey
              latitude:(double)lat
             longitude:(double)lon {
	City *c = [[City alloc] init];
	c.name = name;
	c.cityKey = cityKey;
	c.latitude = lat;
	c.longitude = lon;
	return c;
}

+ (City *)cityWithName:(NSString *)name latitude:(double)lat longitude:(double)lon {
	return [City cityWithName:name cityKey:nil latitude:lat longitude:lon];
}

#pragma mark - NSCoding

- (id)initWithCoder:(NSCoder *)decoder {
	self = [super init];
	if (self) {
		_name = [decoder decodeObjectForKey:@"name"];
		_cityKey = [decoder decodeObjectForKey:@"cityKey"];
		_latitude = [decoder decodeDoubleForKey:@"lat"];
		_longitude = [decoder decodeDoubleForKey:@"lon"];
		_isCurrentLocation = [decoder decodeBoolForKey:@"cur"];
		_provinceName = [decoder decodeObjectForKey:@"prov"];
		_cityName = [decoder decodeObjectForKey:@"city"];
		_districtName = [decoder decodeObjectForKey:@"dist"];
		_streetName = [decoder decodeObjectForKey:@"street"];
	}
	return self;
}

- (void)encodeWithCoder:(NSCoder *)encoder {
	[encoder encodeObject:_name forKey:@"name"];
	[encoder encodeObject:_cityKey forKey:@"cityKey"];
	[encoder encodeDouble:_latitude forKey:@"lat"];
	[encoder encodeDouble:_longitude forKey:@"lon"];
	[encoder encodeBool:_isCurrentLocation forKey:@"cur"];
	[encoder encodeObject:_provinceName forKey:@"prov"];
	[encoder encodeObject:_cityName forKey:@"city"];
	[encoder encodeObject:_districtName forKey:@"dist"];
	[encoder encodeObject:_streetName forKey:@"street"];
}

// 二级标题：把可用的精细地名拼起来（省 市 区 街道）
- (NSString *)detailSubtitle {
	NSMutableArray *parts = [NSMutableArray array];
	// 省份在"北京市"这类直辖市名里是重复的，跳过
	if ([self.provinceName length] > 0 && ![self.provinceName isEqualToString:self.cityName]) {
		[parts addObject:self.provinceName];
	}
	// name 里通常已经含城市名，避免重复
	BOOL nameHasCity = ([self.cityName length] > 0 &&
	                    [self.name rangeOfString:self.cityName].location != NSNotFound);
	if (!nameHasCity && [self.cityName length] > 0) {
		[parts addObject:self.cityName];
	}
	if ([self.districtName length] > 0 &&
	    [self.name rangeOfString:self.districtName].location == NSNotFound) {
		[parts addObject:self.districtName];
	}
	if ([self.streetName length] > 0) {
		[parts addObject:self.streetName];
	}
	if ([parts count] == 0) return nil;
	return [parts componentsJoinedByString:@" · "];
}

- (NSString *)description {
	return [NSString stringWithFormat:@"<City %@ key=%@ lat=%.3f lon=%.3f>",
		_name, _cityKey, _latitude, _longitude];
}

@end

#pragma mark -

@interface CityStore ()
@property (nonatomic, strong) NSMutableArray *mutableCities;
@property (nonatomic, assign) NSInteger selectedIndex;
@end

@implementation CityStore

+ (CityStore *)sharedStore {
	static CityStore *store = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		store = [[CityStore alloc] init];
	});
	return store;
}

- (id)init {
	self = [super init];
	if (self) {
		[self load];
	}
	return self;
}

- (NSString *)storePath {
	// NSHomeDirectory() 对 App 就是 /var/mobile。
	// 落到 Library/Application Support/，文件名带 App 前缀。
	NSString *base = [NSHomeDirectory() stringByAppendingPathComponent:
		@"Library/Application Support"];
	[[NSFileManager defaultManager] createDirectoryAtPath:base
	                          withIntermediateDirectories:YES
	                                           attributes:nil
	                                                error:NULL];
	return [base stringByAppendingPathComponent:@"WeatherIOS6.cities"];
}

- (void)load {
	NSString *path = [self storePath];
	NSData *data = [NSData dataWithContentsOfFile:path];
	NSArray *saved = nil;
	if (data) {
		@try {
			// iOS 6 没有 NSSecureCoding 的严格模式，用 unarchiveObjectWithData 即可。
			saved = [NSKeyedUnarchiver unarchiveObjectWithData:data];
		} @catch (NSException *e) {
			saved = nil;
		}
	}

	if ([saved isKindOfClass:[NSArray class]] && [saved count] > 0) {
		self.mutableCities = [NSMutableArray arrayWithArray:saved];
	} else {
		// 首次启动：给一组默认城市，用户一进来就有东西看。
		self.mutableCities = [NSMutableArray arrayWithObjects:
			[City cityWithName:@"北京" cityKey:@"101010100" latitude:39.9042 longitude:116.4074],
			[City cityWithName:@"上海" cityKey:@"101020100" latitude:31.2304 longitude:121.4737],
			[City cityWithName:@"广州" cityKey:@"101280101" latitude:23.1291 longitude:113.2644],
			[City cityWithName:@"深圳" cityKey:@"101280601" latitude:22.5431 longitude:114.0579],
			[City cityWithName:@"杭州" cityKey:@"101210101" latitude:30.2741 longitude:120.1551],
			nil];
	}
	// 选中的页面单独存 NSUserDefaults，避免改动已落盘城市列表的归档格式。
	NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
	NSInteger sel = [defs integerForKey:@"wios6.selectedCityIndex"];
	if (sel < 0 || sel >= (NSInteger)[self.mutableCities count]) sel = 0;
	self.selectedIndex = sel;
}

- (NSArray *)cities {
	return self.mutableCities;
}

- (void)addCity:(City *)city {
	if (city == nil) return;
	// 按名字去重，避免同一个城市被加两次。
	for (City *c in self.mutableCities) {
		if ([c.name isEqualToString:city.name]) return;
	}
	[self.mutableCities addObject:city];
	[self save];
}

- (void)removeCityAtIndex:(NSInteger)index {
	if (index < 0 || index >= (NSInteger)[self.mutableCities count]) return;
	if ([self.mutableCities count] <= 1) return; // 至少留一个
	[self.mutableCities removeObjectAtIndex:index];
	if (self.selectedIndex >= (NSInteger)[self.mutableCities count]) {
		self.selectedIndex = (NSInteger)[self.mutableCities count] - 1;
		[[NSUserDefaults standardUserDefaults] setInteger:self.selectedIndex
		                                          forKey:@"wios6.selectedCityIndex"];
	}
	[self save];
}

- (void)moveCityFrom:(NSInteger)from to:(NSInteger)to {
	NSInteger count = (NSInteger)[self.mutableCities count];
	if (from < 0 || from >= count || to < 0 || to >= count || from == to) return;
	id obj = [self.mutableCities objectAtIndex:from];
	[self.mutableCities removeObjectAtIndex:from];
	[self.mutableCities insertObject:obj atIndex:to];
	[self save];
}

- (void)selectIndex:(NSInteger)index {
	if (index < 0 || index >= (NSInteger)[self.mutableCities count]) return;
	self.selectedIndex = index;
	[[NSUserDefaults standardUserDefaults] setInteger:index
	                                          forKey:@"wios6.selectedCityIndex"];
}

- (void)save {
	NSString *path = [self storePath];
	NSData *data = nil;
	@try {
		data = [NSKeyedArchiver archivedDataWithRootObject:
			[NSArray arrayWithArray:self.mutableCities]];
	} @catch (NSException *e) {
		data = nil;
	}
	if (data) {
		[data writeToFile:path atomically:YES];
	}
}

@end
