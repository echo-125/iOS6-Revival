#import "RootViewController.h"
#import "lnk_smoke.h"

@implementation RootViewController

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.view.backgroundColor = [UIColor colorWithRed:0.10 green:0.12 blue:0.16 alpha:1.0];
	CGRect b = self.view.bounds;

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 40, b.size.width - 32, 30)];
	title.text = @"LegacyNetworkKit P0";
	title.textColor = [UIColor whiteColor];
	title.font = [UIFont boldSystemFontOfSize:20.0];
	title.backgroundColor = [UIColor clearColor];
	[self.view addSubview:title];

	UITextView *tv = [[UITextView alloc] initWithFrame:CGRectMake(12, 80, b.size.width - 24, b.size.height - 120)];
	tv.text = [NSString stringWithUTF8String:lnk_smoke_run()];
	tv.font = [UIFont fontWithName:@"Courier" size:12.0];
	tv.textColor = [UIColor colorWithRed:0.7 green:0.95 blue:0.75 alpha:1.0];
	tv.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.10 alpha:1.0];
	tv.editable = NO;
	tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:tv];
}

@end
