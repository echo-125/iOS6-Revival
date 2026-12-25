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
@property (nonatomic, readonly, strong) NSArray *importedM3UStations;

- (NSArray *)chineseStationsForCategory:(NSString *)category;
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
