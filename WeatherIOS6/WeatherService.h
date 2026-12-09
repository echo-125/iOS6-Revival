#import <Foundation/Foundation.h>
#import "WeatherModels.h"
#import "CityStore.h"

@class WeatherService;

@protocol WeatherServiceDelegate <NSObject>
- (void)weatherService:(WeatherService *)service
      didLoadReport:(WeatherReport *)report
            forCity:(City *)city;
- (void)weatherService:(WeatherService *)service
     didFailForCity:(City *)city
               error:(NSError *)error;
@optional
// 空气质量是晚到的补充数据（主源需要额外一次请求），
// 拿到后就地刷新对应城市的详情卡，不要整页重绘。
- (void)weatherService:(WeatherService *)service
  didUpdateAirQuality:(WeatherReport *)report
              forCity:(City *)city;
@end

// 天气数据获取。双源策略：
//   主源 Open-Meteo（HTTP，无跳转，有逐时数据）
//   备源 中国天气网镜像 t.weather.itboy.net（HTTP，中文，15 日预报）
//
// 为什么必须用 HTTP 而不是 HTTPS：
// iOS 6 的根证书库是 2013 年的快照。上面两个源的 HTTPS 证书链都基于
// Let's Encrypt / GTS 等后来才出现的根，iOS 6 不认识；且 Let's Encrypt 的
// 旧交叉签名已于 2021 年过期。iOS 6 又没有 ATS 强制，所以纯 HTTP 是唯一稳的路。
@interface WeatherService : NSObject

@property (nonatomic, weak) id<WeatherServiceDelegate> delegate;
@property (nonatomic, strong, readonly) NSString *lastSourceName;

- (void)loadWeatherForCity:(City *)city;
- (void)cancel;

// 只走备源（中国天气网镜像）请求一次。仅供真机自测用：
// 降级路径平时只在主源失败时才走到，无法自然覆盖，
// 而这条路里的中文数字解析（"低温 -7℃"）正是容易出错的地方。
- (void)loadWeatherFromFallbackForCity:(City *)city;

// 城市搜索（走 Open-Meteo geocoding，HTTP）。结果回调在主线程。
- (void)searchCitiesWithKeyword:(NSString *)keyword
                     completion:(void (^)(NSArray *results, NSError *error))completion;

@end
