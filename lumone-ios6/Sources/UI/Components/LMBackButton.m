#import "LMBackButton.h"
#import "LMTheme.h"
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

@interface LMBarActionTarget : NSObject
@property (nonatomic, copy) void (^block)(void);
- (void)fire;
@end

@implementation LMBarActionTarget
- (void)fire { if (self.block) self.block(); }
@end

@implementation LMBackButton

+ (void)installItemOn:(UIViewController *)controller title:(NSString *)title block:(void (^)(void))block {
	LMBarActionTarget *target = [[LMBarActionTarget alloc] init];
	target.block = block;
	objc_setAssociatedObject(controller, @selector(installBackOn:), target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

	UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithTitle:title
		style:UIBarButtonItemStyleBordered target:target action:@selector(fire)];
	@try {
		[item setTitleTextAttributes:@{UITextAttributeTextColor: LMColorAccent()}
			forState:UIControlStateNormal];
	} @catch (__unused id e) {}
	@try { item.tintColor = LMColorAccent(); } @catch (__unused id e) {}
	controller.navigationItem.leftBarButtonItem = item;
}

+ (void)installBackOn:(UIViewController *)controller {
	__weak UIViewController *weakVC = controller;
	[self installItemOn:controller title:@"‹ 返回" block:^{
		[weakVC.navigationController popViewControllerAnimated:YES];
	}];
}

+ (void)installCloseOn:(UIViewController *)controller {
	__weak UIViewController *weakVC = controller;
	[self installItemOn:controller title:@"关闭" block:^{
		[weakVC dismissViewControllerAnimated:YES completion:nil];
	}];
}

@end