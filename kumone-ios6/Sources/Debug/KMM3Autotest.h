#import <Foundation/Foundation.h>

@class KMRootTabController;

// Scripted on-device acceptance driver, only activated when
// /var/mobile/km_autotest.trigger exists or via kumone://autotest.
@interface KMM3Autotest : NSObject

+ (instancetype)shared;

- (void)startWithRootController:(KMRootTabController *)root;
- (void)startScrollPassWithRootController:(KMRootTabController *)root;
- (void)startColdRestorePassWithRootController:(KMRootTabController *)root;
- (void)startUIPolishPassWithRootController:(KMRootTabController *)root;
- (void)startV110PassWithRootController:(KMRootTabController *)root;
- (void)startV120PassWithRootController:(KMRootTabController *)root;
- (void)startV130PassWithRootController:(KMRootTabController *)root;
- (void)startV131PassWithRootController:(KMRootTabController *)root;
- (void)startUnblockPassWithRootController:(KMRootTabController *)root;

@end
