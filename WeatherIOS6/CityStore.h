#import <Foundation/Foundation.h>

// 一个城市条目。同时保存两套后端需要的定位信息：
//   - Open-Meteo 用经纬度
//   - 中国天气网镜像用 citykey（9 位城市代码）
@interface City : NSObject <NSCoding>

@property (nonatomic, strong) NSString *name;      // 显示名，如 "北京" 或 "广州市 · 天河区"
@property (nonatomic, strong) NSString *cityKey;   // 如 "101010100"
@property (nonatomic, assign) double latitude;
@property (nonatomic, assign) double longitude;
@property (nonatomic, assign) BOOL isCurrentLocation;
// 精细地名：省 / 市 / 区县 / 街道，用于"尽量精细"的显示
@property (nonatomic, strong) NSString *provinceName;
@property (nonatomic, strong) NSString *cityName;
@property (nonatomic, strong) NSString *districtName;
@property (nonatomic, strong) NSString *streetName;

+ (City *)cityWithName:(NSString *)name
               cityKey:(NSString *)cityKey
              latitude:(double)lat
             longitude:(double)lon;

+ (City *)cityWithName:(NSString *)name
              latitude:(double)lat
             longitude:(double)lon;

// 二级标题：把"省 市 区 街道"按可用部分拼出来
- (NSString *)detailSubtitle;

@end

// 城市列表的持久化。存在 /var/mobile/Library/Application Support/ 下，
// 文件名带 App 前缀，避免和同机其他 App 互踩。
@interface CityStore : NSObject

+ (CityStore *)sharedStore;

@property (nonatomic, strong, readonly) NSArray *cities;      // NSArray<City *>
@property (nonatomic, assign, readonly) NSInteger selectedIndex;

- (void)addCity:(City *)city;
- (void)removeCityAtIndex:(NSInteger)index;
- (void)moveCityFrom:(NSInteger)from to:(NSInteger)to;
- (void)selectIndex:(NSInteger)index;
- (void)save;

@end
