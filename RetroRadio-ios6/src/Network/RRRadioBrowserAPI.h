#import <Foundation/Foundation.h>

@interface RRRadioBrowserAPI : NSObject

@property (nonatomic, readonly, strong) NSArray *nodes;
@property (nonatomic, readonly, copy) NSString *activeNode;
@property (nonatomic, readonly, strong) NSArray *discoveredNodes;

- (NSArray *)candidateNodes;
- (void)discoverNodesWithCompletion:(void (^)(NSArray *nodes))completion;
- (void)probeNodes:(NSArray *)nodes completion:(void (^)(NSArray *results))completion;
- (void)selectNode:(NSString *)nodeBaseURL;
- (void)fetchChineseStationsByCategory:(NSString *)category limit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion;

+ (instancetype)sharedAPI;

- (void)fetchFeaturedWithCompletion:(void (^)(NSArray *stations, NSError *error))completion;
- (void)fetchChineseStationsWithLimit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion;
- (void)fetchTopStationsWithLimit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion;
- (void)fetchStationsByTag:(NSString *)tag limit:(NSInteger)limit offset:(NSInteger)offset completion:(void (^)(NSArray *stations, NSError *error))completion;
- (void)searchStationsWithQuery:(NSString *)query
                        country:(NSString *)countryCode
                            tag:(NSString *)tag
                         offset:(NSInteger)offset
                          limit:(NSInteger)limit
                     completion:(void (^)(NSArray *stations, NSError *error))completion;

- (void)reportClickForStationUUID:(NSString *)uuid;
- (void)probeNode:(NSString *)nodeBaseURL completion:(void (^)(BOOL ok, NSTimeInterval latencyMs))completion;

@end
