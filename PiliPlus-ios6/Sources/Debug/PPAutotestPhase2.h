#ifdef ENABLE_AUTOTEST
#import <Foundation/Foundation.h>
#import "PPAutotestRunner.h"

@interface PPPhase2Tester : NSObject
+ (instancetype)sharedTester;
- (void)runWithRunner:(PPAutotestRunner *)runner;
@end
#endif
