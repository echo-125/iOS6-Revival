#import <Foundation/Foundation.h>

@interface PPDynamicItem : NSObject
@property (nonatomic, copy, readonly) NSString *dynamicID;
@property (nonatomic, assign, readonly) long long authorMid;
@property (nonatomic, copy, readonly) NSString *authorName;
@property (nonatomic, copy, readonly) NSString *authorFace;
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, assign, readonly) long long likeCount;
@property (nonatomic, assign, readonly) long long commentCount;
@property (nonatomic, assign, readonly) long long forwardCount;
@property (nonatomic, copy, readonly) NSString *bvid;
@property (nonatomic, assign, readonly) long long aid;
@property (nonatomic, assign, readonly) long long cid;
@property (nonatomic, copy, readonly) NSString *cover;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, copy, readonly) NSString *pubTimeText;
@property (nonatomic, assign, readonly) long long pubTimestamp;
@property (nonatomic, copy, readonly) NSArray *imageURLs;
@property (nonatomic, assign, readonly) NSInteger kind; // 1 = video archive, 2 = image draw, 0 = other
@end

@interface PPDynamicFeedResult : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, copy, readonly) NSArray *items;
@property (nonatomic, copy, readonly) NSString *offset;
@property (nonatomic, assign, readonly) BOOL hasMore;
@property (nonatomic, assign, readonly) BOOL vVoucherPresent;
@property (nonatomic, assign, readonly) BOOL riskBlocked;
@end

@interface PPDynamicAPI : NSObject
+ (instancetype)sharedAPI;
- (PPDynamicFeedResult *)fetchFeedWithOffset:(NSString *)offset error:(NSError **)error;
- (PPDynamicFeedResult *)fetchFeedWithOffset:(NSString *)offset type:(NSString *)type error:(NSError **)error;
- (PPDynamicFeedResult *)fetchSpaceFeedWithMid:(long long)mid offset:(NSString *)offset error:(NSError **)error;
@end
