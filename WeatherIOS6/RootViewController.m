#import "RootViewController.h"
#import "CityPagerController.h"
#import "WeatherStyle.h"

@interface RootViewController ()
@property (nonatomic, strong) CityPagerController *pager;
@property (nonatomic, strong) UIImageView *linen;
@end

@implementation RootViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];

	// iOS 6 标志性亚麻底：先从平铺图起，上面的天气页会盖住大部分。
	_linen = [[UIImageView alloc] initWithImage:[WeatherStyle linenImage]];
	_linen.frame = self.view.bounds;
	_linen.contentMode = UIViewContentModeScaleAspectFill;
	_linen.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_linen];

	_pager = [[CityPagerController alloc] init];
	_pager.root = self;
	_pager.view.frame = self.view.bounds;
	_pager.view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self addChildViewController:_pager];
	[self.view addSubview:_pager.view];
}

// iOS 6 只有旧的旋转 API（shouldAutorotateToInterfaceOrientation:）。
// preferredStatusBarStyle 是 iOS 7 的，这里不实现——状态栏样式由
// AppDelegate 里的 setStatusBarStyle:animated: 控制。
- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)toInterfaceOrientation {
	return (toInterfaceOrientation == UIInterfaceOrientationPortrait);
}

@end
