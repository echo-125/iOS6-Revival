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

// v1.2.0: unread-notification support was removed (PPUnreadSummary and
// -unreadSummaryWithError: deleted); the app no longer calls /x/msgfeed/unread.

@interface PPPersonalAPI : NSObject
+ (instancetype)sharedAPI;
- (NSArray *)historyItemsWithError:(NSError **)error;
- (NSArray *)toViewItemsWithError:(NSError **)error;
// v1.2.1: watch-later with proper paging (GET /x/v2/history/toview/web, WBI signed
// params pn/ps/viewed/key/asc/need_split/web_location, cookie required). Returns
// an empty array on failure or when the account's list is genuinely empty; in
// the failure case *error is non-nil (use -toViewLastAPICode for the API code).
- (NSArray *)toViewItemsWithPage:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
- (NSInteger)toViewLastAPICode;
#ifdef ENABLE_AUTOTEST
+ (NSInteger)ppAutotestToViewRequestCount;
+ (void)ppAutotestResetToViewCounters;
// Test hook: the next `failCount` watch-later requests fail immediately with a
// synthetic error (no network) so the UI failure/retry state machine can be driven.
+ (void)ppAutotestSetToViewSyntheticFailures:(NSInteger)failCount;
#endif
- (NSArray *)favFoldersWithMid:(long long)mid error:(NSError **)error;
- (NSArray *)favResourcesInFolder:(long long)folderID page:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
- (NSDictionary *)validateCookieHeader:(NSString *)cookieHeader error:(NSError **)error;
- (NSTimeInterval)cloudProgressForBvid:(NSString *)bvid cid:(long long)cid error:(NSError **)error;
@end
