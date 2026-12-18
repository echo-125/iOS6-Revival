#ifdef ENABLE_AUTOTEST
#import <Foundation/Foundation.h>
#import "PPAutotestRunner.h"

#ifdef __cplusplus
extern "C" {
#endif
void PPPerfTraceBegin(NSString *label);
void PPPerfTraceMark(NSString *stage, NSString *detail);
void PPPerfTraceEnd(void);
#ifdef __cplusplus
}
#endif

@interface PPAutotestPerf : NSObject
+ (instancetype)sharedPerf;
- (void)runWithRunner:(PPAutotestRunner *)runner;
- (void)runNetworkProbeWithRunner:(PPAutotestRunner *)runner;
- (void)runHostProbeWithRunner:(PPAutotestRunner *)runner;
@end
#endif