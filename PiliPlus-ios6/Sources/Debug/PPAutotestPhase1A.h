#ifdef ENABLE_AUTOTEST
#import <Foundation/Foundation.h>
#import "PPAutotestRunner.h"

@interface PPPhase1ATester : NSObject
+ (instancetype)sharedTester;
- (void)runWithRunner:(PPAutotestRunner *)runner;
@end
#endif
