#import <Foundation/Foundation.h>

@interface PPUserVideoItem : NSObject
@property (nonatomic, copy, readonly) NSString *bvid;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *cover;
@property (nonatomic, copy, readonly) NSString *ownerName;
@property (nonatomic, assign, readonly) long long aid;
@property (nonatomic, assign, readonly) long long cid;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, assign, readonly) NSTimeInterval progress;
@property (nonatomic, assign, readonly) long long viewCount;
- (instancetype)initWithDictionary:(NSDictionary *)raw;
@end

@interface PPFavFolderItem : NSObject
@property (nonatomic, assign, readonly) long long folderID;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, assign, readonly) NSInteger mediaCount;
- (instancetype)initWithDictionary:(NSDictionary *)raw;
@end

@interface PPUnreadSummary : NSObject
@property (nonatomic, assign, readonly) NSInteger replyCount;
@property (nonatomic, assign, readonly) NSInteger mentionCount;
@property (nonatomic, assign, readonly) NSInteger likeCount;
@property (nonatomic, assign, readonly) NSInteger systemCount;
- (NSString *)summaryText;
- (instancetype)initWithData:(NSDictionary *)data;
@end

@interface PPPersonalAPI : NSObject
+ (instancetype)sharedAPI;
- (NSArray *)historyItemsWithError:(NSError **)error;
- (NSArray *)toViewItemsWithError:(NSError **)error;
- (NSArray *)favFoldersWithMid:(long long)mid error:(NSError **)error;
- (NSArray *)favResourcesInFolder:(long long)folderID page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
- (PPUnreadSummary *)unreadSummaryWithError:(NSError **)error;
- (NSDictionary *)validateCookieHeader:(NSString *)cookieHeader error:(NSError **)error;
- (NSTimeInterval)cloudProgressForBvid:(NSString *)bvid cid:(long long)cid error:(NSError **)error;
@end
