#ifdef ENABLE_AUTOTEST
#import <Foundation/Foundation.h>
#import "PPAutotestRunner.h"

@interface PPBugfixTester : NSObject
+ (instancetype)sharedTester;
- (void)runWithRunner:(PPAutotestRunner *)runner;
- (void)runScreensWithRunner:(PPAutotestRunner *)runner;
- (void)runQn80WithRunner:(PPAutotestRunner *)runner;
- (void)runSwitch5WithRunner:(PPAutotestRunner *)runner;
- (void)runHotStartWithRunner:(PPAutotestRunner *)runner;
- (void)runFailoverWithRunner:(PPAutotestRunner *)runner;
- (void)runP1WithRunner:(PPAutotestRunner *)runner;
- (void)runV120WithRunner:(PPAutotestRunner *)runner;
- (void)runV121WithRunner:(PPAutotestRunner *)runner;
- (void)runV132WithRunner:(PPAutotestRunner *)runner;
@end
#endif
