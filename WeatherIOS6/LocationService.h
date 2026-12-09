#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

@class LocationService;

@protocol LocationServiceDelegate <NSObject>
@optional
// 成功拿到位置。accuracy 用于决定显示"精确到街道"还是"仅到城市"。
- (void)locationService:(LocationService *)service
        didLocateWithName:(NSString *)name
                latitude:(double)lat
               longitude:(double)lon
                 precise:(BOOL)precise;
- (void)locationService:(LocationService *)service
        didFailWithError:(NSError *)error;
@end

// 定位服务。双路径：
//   1) CoreLocation：越狱 App 不在沙盒里，可能拿不到授权，但装好 TCC 记录后能用；
//      优先，因为它能给真实 GPS/WiFi 定位。
//   2) IP 定位：CoreLocation 失败时兜底。精度只到运营商出口城市（实测到广州）。
//
// 拿到坐标后，地名一律走反向地理编码（BigDataCloud），
// 这样不依赖"区县名 -> 坐标"的映射表，精度直接到区/街道。
@interface LocationService : NSObject <CLLocationManagerDelegate>

@property (nonatomic, weak) id<LocationServiceDelegate> delegate;
// 是否正在定位
@property (nonatomic, readonly) BOOL isLocating;

- (void)startLocating;
- (void)cancel;

// 反查坐标对应的中文地名（省/市/区/街道）。回调在主线程。
+ (void)reverseGeocodeLatitude:(double)lat
                     longitude:(double)lon
                    completion:(void (^)(NSString *displayName,
                                         NSString *districtName,
                                         NSString *cityName,
                                         NSString *provinceName))completion;

@end
