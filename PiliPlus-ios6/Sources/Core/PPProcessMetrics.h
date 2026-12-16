#import <Foundation/Foundation.h>

@interface PPProcessMetrics : NSObject
+ (unsigned long long)residentBytes;
+ (double)residentMegabytes;
+ (double)cpuPercent;
@end
