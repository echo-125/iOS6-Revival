#import "LMTestSuite.h"
#import "LMAutotest.h"
#import "LMRootTabController.h"

@implementation LMTestSuite

+ (instancetype)shared {
	static LMTestSuite *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ shared = [[LMTestSuite alloc] init]; });
	return shared;
}

- (void)runMode:(NSString *)mode root:(LMRootTabController *)root {
	NSString *m = ([mode length] > 0) ? mode : @"all";
	[[LMAutotest shared] runWithMode:m root:root];
}

@end