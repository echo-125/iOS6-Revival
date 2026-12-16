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
@end

@interface PPAuthAPI : NSObject
+ (instancetype)sharedAPI;
- (PPAuthQRCodeResult *)requestTVQRCodeWithError:(NSError **)error;
- (PPAuthPollResult *)pollTVQRCode:(NSString *)authCode error:(NSError **)error;
@end
