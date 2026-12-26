#import <Foundation/Foundation.h>

@class RRStation;

extern NSString *const RRStationStoreDidChangeNotification;

@interface RRStationStore : NSObject

@property (nonatomic, readonly, strong) NSArray *seedStations;
@property (nonatomic, readonly, strong) NSArray *favorites;
@property (nonatomic, readonly, strong) NSArray *recents;
@property (nonatomic, readonly, strong) NSArray *customStations;
@property (nonatomic, readonly, strong) NSArray *chineseCatalog;
@property (nonatomic, readonly, strong) NSArray *chineseCategories;
@property (nonatomic, readonly, strong) NSArray *nationalStations;
@property (nonatomic, readonly, strong) NSArray *allProvinces;
@property (nonatomic, readonly, strong) NSArray *allRegions;
@property (nonatomic, readonly, strong) NSArray *importedM3UStations;
@property (nonatomic, readonly) BOOL worldStationsLoaded;

- (NSArray *)chineseStationsForCategory:(NSString *)category;
- (NSArray *)stationsForProvince:(NSString *)province;
- (NSArray *)stationsForRegion:(NSString *)region;
- (NSString *)regionForProvince:(NSString *)province;
- (NSArray *)worldFeaturedStations;
- (NSDictionary *)worldCountries;
- (NSArray *)worldStationsForCountryCode:(NSString *)countryCode;
- (void)unloadWorldStations;
+ (BOOL)isMainlandPinyinName:(NSString *)name province:(NSString *)province;
- (NSInteger)refreshCustomM3UImport;

+ (instancetype)sharedStore;

- (void)loadFromDisk;
- (void)saveToDisk;

- (BOOL)isFavorite:(RRStation *)station;
- (BOOL)addFavorite:(RRStation *)station;
- (void)removeFavorite:(RRStation *)station;
- (void)toggleFavorite:(RRStation *)station;
- (void)moveFavoriteFromIndex:(NSUInteger)fromIdx toIndex:(NSUInteger)toIdx;

- (void)recordRecent:(RRStation *)station;
- (void)removeRecentAtIndex:(NSUInteger)index;

- (NSInteger)importStations:(NSArray *)stations intoFavorites:(BOOL)intoFav;
- (void)clearAllUserData;

+ (NSArray *)deduplicateStations:(NSArray *)stations;

@end
