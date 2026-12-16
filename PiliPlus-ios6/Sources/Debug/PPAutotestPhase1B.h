#ifdef ENABLE_AUTOTEST
#import <Foundation/Foundation.h>
#import "PPAutotestRunner.h"

@interface PPPhase1BTester : NSObject
+ (instancetype)sharedTester;
- (void)runWithRunner:(PPAutotestRunner *)runner;
@end
#endif
