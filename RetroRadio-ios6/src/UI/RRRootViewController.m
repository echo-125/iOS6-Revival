#import "RRRootViewController.h"
#import "RRLogger.h"

@implementation RRRootViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor colorWithRed:0.15 green:0.17 blue:0.20 alpha:1.0];

	CGRect b = self.view.bounds;
	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 140, b.size.width - 40, 40)];
	title.backgroundColor = [UIColor clearColor];
	title.opaque = NO;
	title.textAlignment = NSTextAlignmentCenter;
	title.font = [UIFont boldSystemFontOfSize:26.0];
	title.textColor = [UIColor whiteColor];
	title.text = @"RetroRadio";
	title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:title];

	UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(20, 190, b.size.width - 40, 24)];
	sub.backgroundColor = [UIColor clearColor];
	sub.opaque = NO;
	sub.textAlignment = NSTextAlignmentCenter;
	sub.font = [UIFont systemFontOfSize:13.0];
	sub.textColor = [UIColor colorWithWhite:0.75 alpha:1.0];
	sub.text = [NSString stringWithFormat:@"M0 Smoke · RSS %.1f MB", RRMegabytesRSS()];
	sub.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:sub];
}

@end
