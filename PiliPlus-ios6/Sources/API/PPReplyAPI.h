#import <Foundation/Foundation.h>

@interface PPReplyItem : NSObject
@property (nonatomic, assign, readonly) long long rpid;
@property (nonatomic, copy, readonly) NSString *userName;
@property (nonatomic, copy, readonly) NSString *avatarURL;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, assign, readonly) long long likeCount;
@property (nonatomic, assign, readonly) NSInteger replyCount;
@property (nonatomic, assign, readonly) long long ctime;
@property (nonatomic, assign, readonly) long long rootRpid;
@end

@interface PPReplyResult : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, copy, readonly) NSString *endpointLabel;
@property (nonatomic, copy, readonly) NSArray *items;
@property (nonatomic, copy, readonly) NSString *nextCursor;
@property (nonatomic, copy, readonly) NSString *nextOffset;
@property (nonatomic, assign, readonly) BOOL vVoucherPresent;
@property (nonatomic, assign, readonly) BOOL riskBlocked;
@end

@interface PPReplyAPI : NSObject
+ (instancetype)sharedAPI;
- (PPReplyResult *)mainCommentsWithAid:(long long)aid error:(NSError **)error;
- (PPReplyResult *)legacyCommentsWithAid:(long long)aid error:(NSError **)error;
- (PPReplyResult *)wbiMainCommentsWithAid:(long long)aid error:(NSError **)error;
- (PPReplyResult *)repliesWithAid:(long long)aid root:(long long)rootRpid error:(NSError **)error;
- (PPReplyResult *)bestMainCommentsWithAid:(long long)aid wbiFallbackUsed:(BOOL *)wbiFallbackUsed error:(NSError **)error;
- (PPReplyResult *)mainCommentsWithAid:(long long)aid mode:(NSInteger)mode nextCursor:(NSString *)nextCursor error:(NSError **)error;
- (PPReplyResult *)mainCommentsWithAid:(long long)aid mode:(NSInteger)mode paginationOffset:(NSString *)offset error:(NSError **)error;
- (PPReplyResult *)legacyCommentsWithAid:(long long)aid sort:(NSInteger)sort page:(NSInteger)page size:(NSInteger)size error:(NSError **)error;
- (PPReplyResult *)wbiMainCommentsWithAid:(long long)aid pagination:(NSString *)pagination error:(NSError **)error;
- (PPReplyResult *)repliesWithAid:(long long)aid root:(long long)rootRpid page:(NSInteger)page size:(NSInteger)size error:(NSError **)error;
@end
