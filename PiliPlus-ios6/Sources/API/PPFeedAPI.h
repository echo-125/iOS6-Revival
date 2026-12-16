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
- (PPFeedPageResult *)spaceVideosWithMid:(long long)mid page:(NSInteger)page error:(NSError **)error;
- (NSDictionary *)cardDictionaryForMid:(long long)mid error:(NSError **)error;
- (NSArray *)suggestionsForKeyword:(NSString *)keyword error:(NSError **)error;
- (NSArray *)hotWordsWithError:(NSError **)error;
- (NSString *)defaultSearchKeywordWithError:(NSError **)error;
@end
