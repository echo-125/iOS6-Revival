#import <Foundation/Foundation.h>

@class City;

// 离线行政区划索引：省 / 市 / 区县 三级，每个区县带真实中心坐标。
//
// 为什么必须内置：
//   Open-Meteo 的 geocoding 搜不到中国的区县（实测「天河区」「海淀区」都返回 0 条），
//   搜到的同名地点还常在别的省（「朝阳区」→ 浙江「Zhaoyang」）。
//   自己做一份区县表 + 坐标，搜索才准，也不依赖网络。
//
// 数据来源：阿里 DataV 行政区划（公开），已转成本地 JSON 一并打包。
@interface RegionIndex : NSObject

+ (RegionIndex *)shared;

// 按关键字搜索区县/城市。支持：
//   - 中文区县名（"宝安"、"南山"）
//   - 带市名消歧（"深圳宝安"）
//   - 拼音首字母暂不支持
// 返回 City 数组，最多 limit 条。
- (NSArray *)search:(NSString *)keyword limit:(NSInteger)limit;

// 按坐标找最近的区县（用于把 IP 定位的坐标精确到区县）
- (City *)nearestRegionForLatitude:(double)lat longitude:(double)lon
                        maxDistance:(double)km;

@property (nonatomic, readonly) NSInteger regionCount;

@end
