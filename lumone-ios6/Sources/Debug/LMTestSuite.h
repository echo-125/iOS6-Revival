#import <Foundation/Foundation.h>

@class LMRootTabController;

// Thin orchestrator over LMAutotest; supports suite=all|p1|p2|p3|p4|p5.
@interface LMTestSuite : NSObject
+ (instancetype)shared;
- (void)runMode:(NSString *)mode root:(LMRootTabController *)root;
@end