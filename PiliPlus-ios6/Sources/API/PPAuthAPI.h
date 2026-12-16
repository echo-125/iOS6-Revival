#import <Foundation/Foundation.h>

@interface PPAuthQRCodeResult : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, copy, readonly) NSString *authCode;
@property (nonatomic, copy, readonly) NSString *authCodePrefix;
@property (nonatomic, copy, readonly) NSString *qrURL;
@property (nonatomic, copy, readonly) NSString *qrURLHost;
@property (nonatomic, assign, readonly) NSInteger qrURLLength;
@end

@interface PPAuthPollResult : NSObject
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, copy, readonly) NSString *accessToken;
@property (nonatomic, copy, readonly) NSString *refreshToken;
@property (nonatomic, copy, readonly) NSString *mid;
@property (nonatomic, copy, readonly) NSString *uname;
@property (nonatomic, copy, readonly) NSString *face;
@property (nonatomic, copy, readonly) NSArray *cookies;
@end

@interface PPAuthAPI : NSObject
+ (instancetype)sharedAPI;
- (PPAuthQRCodeResult *)requestTVQRCodeWithError:(NSError **)error;
- (PPAuthPollResult *)pollTVQRCode:(NSString *)authCode error:(NSError **)error;
@end
