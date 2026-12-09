#import "RootViewController.h"

// 这台机器的逻辑分辨率是 320×480 pt。纯 frame + autoresizingMask，不做 Auto Layout
// （NSLayoutConstraint 是 iOS 7+，见 AGENT.md §3.1）。
@implementation RootViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor colorWithRed:0.94 green:0.95 blue:0.97 alpha:1.0];

	CGRect bounds = self.view.bounds;

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 80, bounds.size.width - 40, 40)];
	title.text = @"__APPNAME__";
	title.font = [UIFont boldSystemFontOfSize:26.0];
	title.textAlignment = NSTextAlignmentCenter;
	title.backgroundColor = [UIColor clearColor];
	title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:title];

	UIDevice *device = [UIDevice currentDevice];
	UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(20, 140, bounds.size.width - 40, 110)];
	status.text = [NSString stringWithFormat:@"设备: %@\n系统: %@ %@\n状态: 启动成功",
		device.model, device.systemName, device.systemVersion];
	status.font = [UIFont systemFontOfSize:16.0];
	status.textColor = [UIColor darkGrayColor];
	status.textAlignment = NSTextAlignmentCenter;
	status.numberOfLines = 0;
	status.backgroundColor = [UIColor clearColor];
	status.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	status.tag = 1001;
	[self.view addSubview:status];

	UIButton *button = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	button.frame = CGRectMake((bounds.size.width - 200) / 2.0, 280, 200, 44);
	[button setTitle:@"点我测试交互" forState:UIControlStateNormal];
	[button addTarget:self action:@selector(handleTap:) forControlEvents:UIControlEventTouchUpInside];
	button.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
	[self.view addSubview:button];
}

- (void)handleTap:(id)sender {
	// 用 tag 定位，不要遍历 subviews 按高度猜——加一个子视图就会猜错。
	UILabel *status = (UILabel *)[self.view viewWithTag:1001];
	status.text = @"交互正常";
}

@end
