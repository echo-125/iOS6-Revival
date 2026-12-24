#import <Foundation/Foundation.h>

extern NSString *const RRLogFilePath;

unsigned long long RRBytesRSS(void);
double RRMegabytesRSS(void);

@interface RRLogger : NSObject
+ (instancetype)sharedLogger;
- (void)logLine:(NSString *)line;
- (void)logFormat:(NSString *)fmt, ... NS_FORMAT_FUNCTION(1, 2);
@end
