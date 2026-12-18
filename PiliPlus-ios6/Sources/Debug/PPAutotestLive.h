#ifdef ENABLE_AUTOTEST
#import <Foundation/Foundation.h>
#import "PPAutotestRunner.h"

@interface PPAutotestLive : NSObject
+ (instancetype)sharedLive;
- (void)runLiveProbeWithRunner:(PPAutotestRunner *)runner;
- (void)runLivePocWithRunner:(PPAutotestRunner *)runner;
- (void)runLiveUIModeWithRunner:(PPAutotestRunner *)runner;
- (void)runLiveHomeModeWithRunner:(PPAutotestRunner *)runner;
- (void)runLiveSettingsModeWithRunner:(PPAutotestRunner *)runner;
@end
#endif
