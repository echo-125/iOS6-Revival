#import <Foundation/Foundation.h>

// F068 lightweight cloud watch-progress heartbeat. Only sends when a real
// account is active; never logs cookies, CSRF values, or tokens.
@interface PPHeartbeatManager : NSObject
@property (nonatomic, assign, readonly) NSInteger lastHTTPStatus;
@property (nonatomic, assign, readonly) NSInteger lastAPICode;
@property (nonatomic, copy, readonly) NSString *lastEvent;
@property (nonatomic, assign, readonly) NSTimeInterval lastPlayedTime;
@property (nonatomic, assign, readonly) NSUInteger reportCount;

+ (instancetype)sharedManager;
+ (NSDictionary *)heartbeatParametersForAid:(long long)aid
                                        cid:(long long)cid
                                       bvid:(NSString *)bvid
                                 playedTime:(NSTimeInterval)playedTime
                                   realtime:(NSTimeInterval)realtime
                                    startTs:(long long)startTs
                                       csrf:(NSString *)csrf;

- (void)reportPosition:(NSTimeInterval)position
              duration:(NSTimeInterval)duration
                   aid:(long long)aid
                   cid:(long long)cid
                  bvid:(NSString *)bvid
                 event:(NSString *)event;
- (void)resetSessionForBvid:(NSString *)bvid cid:(long long)cid;
@end
