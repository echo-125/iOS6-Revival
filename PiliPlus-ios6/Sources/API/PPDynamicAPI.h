#import <Foundation/Foundation.h>

@interface PPDynamicItem : NSObject
@property (nonatomic, copy, readonly) NSString *dynamicID;
@property (nonatomic, copy, readonly) NSString *authorName;
@property (nonatomic, copy, readonly) NSString *text;
@property (nonatomic, assign, readonly) long long likeCount;
@property (nonatomic, assign, readonly) long long commentCount;
@property (nonatomic, assign, readonly) long long forwardCount;
@property (nonatomic, copy, readonly) NSString *bvid;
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
@end
