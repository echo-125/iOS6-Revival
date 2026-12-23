#import <Foundation/Foundation.h>

@interface PPFeedVideoItem : NSObject
@property (nonatomic, copy, readonly) NSString *bvid;
@property (nonatomic, assign, readonly) long long aid;
@property (nonatomic, assign, readonly) long long cid;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *pic;
@property (nonatomic, copy, readonly) NSString *ownerName;
@property (nonatomic, copy, readonly) NSString *ownerFace;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, assign, readonly) long long viewCount;
- (instancetype)initWithDictionary:(NSDictionary *)raw searchShape:(BOOL)searchShape;
@end

@interface PPFeedPageResult : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, assign, readonly) NSInteger itemCount;
@property (nonatomic, copy, readonly) NSArray *items;
@property (nonatomic, assign, readonly) BOOL vVoucherPresent;
@property (nonatomic, assign, readonly) BOOL riskBlocked;
@end

@interface PPSearchResult : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, assign, readonly) NSInteger itemCount;
@property (nonatomic, assign, readonly) NSInteger videoItemCount;
@property (nonatomic, copy, readonly) NSArray *items;
@property (nonatomic, assign, readonly) BOOL vVoucherPresent;
@property (nonatomic, assign, readonly) BOOL riskBlocked;
@property (nonatomic, copy, readonly) NSString *groupSummary;
@end

@interface PPSearchUserItem : NSObject
@property (nonatomic, assign, readonly) long long mid;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSString *face;
@property (nonatomic, copy, readonly) NSString *sign;
@property (nonatomic, assign, readonly) long long fans;
@property (nonatomic, assign, readonly) long long videoCount;
@property (nonatomic, assign, readonly) NSInteger level;
- (instancetype)initWithDictionary:(NSDictionary *)raw;
@end

// v1.2.1: hot-search ranking row (from /x/v2/search/trending/ranking) and
// search-discovery word (from app.bilibili.com/x/v2/search/recommend).
@interface PPFeedHotWord : NSObject
@property (nonatomic, assign, readonly) NSInteger rank;
@property (nonatomic, copy, readonly) NSString *keyword;   // real search keyword (keyword)
@property (nonatomic, copy, readonly) NSString *showName;  // display text (show_name || keyword)
@property (nonatomic, copy, readonly) NSString *tagText;   // optional "热"/reason text, may be empty
@property (nonatomic, assign, readonly) BOOL isTop;
@end

@interface PPFeedDiscoverWord : NSObject
@property (nonatomic, copy, readonly) NSString *keyword;   // real search keyword
@property (nonatomic, copy, readonly) NSString *showName;  // display text
@property (nonatomic, copy, readonly) NSString *reasonText;// optional, may be empty
@end

@interface PPWeeklySeriesItem : NSObject
@property (nonatomic, assign, readonly) NSInteger number;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSString *subject;
@end

@interface PPSpaceSeasonItem : NSObject
@property (nonatomic, assign, readonly) long long itemId;
@property (nonatomic, assign, readonly) long long mid;
@property (nonatomic, assign, readonly) BOOL isSeason;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *cover;
@property (nonatomic, assign, readonly) NSInteger total;
@end

@interface PPFeedAPI : NSObject
+ (instancetype)sharedAPI;
- (PPFeedPageResult *)recommendPageWithFreshIdx:(NSInteger)freshIdx
                                         brush:(NSInteger)brush
                                          error:(NSError **)error;
- (PPSearchResult *)searchVideosWithKeyword:(NSString *)keyword
                                       page:(NSInteger)page
                                      error:(NSError **)error;
- (PPSearchResult *)searchAllWithKeyword:(NSString *)keyword
                                    page:(NSInteger)page
                                   error:(NSError **)error;
- (PPSearchResult *)searchVideosWithKeyword:(NSString *)keyword
                                       page:(NSInteger)page
                                      order:(NSString *)order
                                   duration:(NSInteger)duration
                                      error:(NSError **)error;
- (PPSearchResult *)searchUsersWithKeyword:(NSString *)keyword
                                      page:(NSInteger)page
                                     error:(NSError **)error;
- (PPFeedPageResult *)hotPageWithIndex:(NSInteger)index error:(NSError **)error;
- (PPFeedPageResult *)rankingWithError:(NSError **)error;
- (PPFeedPageResult *)weeklyWithError:(NSError **)error;
- (NSArray *)weeklySeriesListWithError:(NSError **)error;
- (PPFeedPageResult *)weeklyEpisodeWithNumber:(NSInteger)number error:(NSError **)error;
- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page error:(NSError **)error;
// v1.2.1: order = @"pubdate" (最新发布) or @"click" (最多播放).
- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page order:(NSString *)order error:(NSError **)error;
- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page order:(NSString *)order keyword:(NSString *)keyword error:(NSError **)error;
- (PPFeedVideoItem *)topVideoForMid:(long long)mid error:(NSError **)error;
- (NSArray *)spaceSeasonsSeriesWithMid:(long long)mid page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
- (PPFeedPageResult *)spaceCollectionVideosWithMid:(long long)mid itemId:(long long)itemId isSeason:(BOOL)isSeason page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
- (NSDictionary *)cardDictionaryForMid:(long long)mid error:(NSError **)error;
- (NSArray *)suggestionsForKeyword:(NSString *)keyword error:(NSError **)error;
- (NSArray *)hotWordsWithError:(NSError **)error;
- (NSString *)defaultSearchKeywordWithError:(NSError **)error;
// v1.2.1: real query keyword preferred order name -> show_name -> word -> keyword.
- (NSString *)defaultSearchQueryKeywordWithError:(NSError **)error;
// v1.2.1: full / top hot-search ranking. GET api.bilibili.com/x/v2/search/trending/ranking?limit=N;
// includeTop merges data.top_list in front of data.list (like original PiliPlus).
- (NSArray *)hotSearchWordsWithLimit:(NSInteger)limit includeTop:(BOOL)includeTop error:(NSError **)error;
// v1.2.1: search discovery words. GET app.bilibili.com/x/v2/search/recommend (data.list).
- (NSArray *)discoverWordsWithError:(NSError **)error;
#ifdef ENABLE_AUTOTEST
+ (NSArray *)ppAutotestSpaceOrderLog;
+ (void)ppAutotestResetSpaceOrderLog;
#endif
@end
