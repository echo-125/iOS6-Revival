#import "LMBackButton.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import <objc/runtime.h>

@interface LMBarActionTarget : NSObject
@property (nonatomic, copy) void (^block)(void);
- (void)fire;
@end

@implementation LMBarActionTarget
- (void)fire { if (self.block) self.block(); }
@end

@implementation LMBackButton

+ (UIBarButtonItem *)imageItem:(UIImage *)image accessibility:(NSString *)label
	target:(id)target action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = CGRectMake(0, 0, 34.0, 34.0);
	button.backgroundColor = LMColorBar();
	button.opaque = YES;
	[button setImage:image forState:UIControlStateNormal];
	[button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
	button.accessibilityLabel = label;
	UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithCustomView:button];
	return item;
}

+ (void)installItemOn:(UIViewController *)controller title:(NSString *)title block:(void (^)(void))block {
	LMBarActionTarget *target = [[LMBarActionTarget alloc] init];
	target.block = block;
	objc_setAssociatedObject(controller, @selector(installBackOn:), target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

	BOOL close = [title rangeOfString:@"关闭"].location != NSNotFound;
	UIImage *image = [LMIconFactory icon:(close ? LMIconClose : LMIconBack)
		color:LMColorTextPrimary() size:(close ? 18.0 : 22.0)];
	UIBarButtonItem *item = [self imageItem:image accessibility:title target:target action:@selector(fire)];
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