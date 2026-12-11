#import <Foundation/Foundation.h>

@class LMRootTabController;

// P1 self-test driver. Writes PASS/FAIL lines plus a fixed summary and the
// "autotest: DONE" marker to the app log so the host can decide without a screen.
@interface LMAutotest : NSObject

+ (instancetype)shared;

// Modes: "p1" (full: local + network) and "ui" (local + UI layout only).
- (void)runWithMode:(NSString *)mode root:(LMRootTabController *)root;

@end
