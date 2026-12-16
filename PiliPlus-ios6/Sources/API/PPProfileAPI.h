#import <Foundation/Foundation.h>

@interface PPUserProfile : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, assign, readonly) BOOL isLogin;
@property (nonatomic, assign, readonly) long long mid;
@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, copy, readonly) NSString *face;
@property (nonatomic, assign, readonly) NSInteger level;
@property (nonatomic, assign, readonly) long long coins;
@property (nonatomic, copy, readonly) NSString *vipLabel;
@end

@interface PPProfileAPI : NSObject
+ (instancetype)sharedAPI;
- (PPUserProfile *)fetchProfileWithError:(NSError **)error;
@end
