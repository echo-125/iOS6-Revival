#import "LMNavController.h"
#import "LMTheme.h"

@interface LMNavController () <UINavigationControllerDelegate>
@property (nonatomic, strong) UILabel *lmTitleLabel;
@end

@implementation LMNavController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.delegate = self;
	self.view.backgroundColor = LMColorBase();
	LMApplyFlatNavBar(self.navigationBar);

	self.lmTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, kLMScreenWidth - 76, kLMNavBarHeight)];
	self.lmTitleLabel.tag = 9001;
	self.lmTitleLabel.backgroundColor = LMColorBar();
	self.lmTitleLabel.opaque = YES;
	self.lmTitleLabel.font = LMFontNavTitle();
	self.lmTitleLabel.textColor = LMColorTextPrimary();
	self.lmTitleLabel.textAlignment = NSTextAlignmentLeft;
	[self.navigationBar addSubview:self.lmTitleLabel];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	[self lm_layoutTitle];
}

- (void)lm_layoutTitle {
	UIViewController *vc = [self.viewControllers lastObject];
	if (vc == nil) {
		self.lmTitleLabel.hidden = YES;
		return;
	}
	self.lmTitleLabel.hidden = NO;
	BOOL hasLeft = ([self.viewControllers count] > 1 || vc.navigationItem.leftBarButtonItem != nil);
	CGFloat x = hasLeft ? 46.0 : 12.0;
	self.lmTitleLabel.frame = CGRectMake(x, 0, kLMScreenWidth - x - 96.0, kLMNavBarHeight);
	self.lmTitleLabel.text = vc.title ?: @"";
}

- (void)navigationController:(UINavigationController *)navigationController
	 willShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
	(void)navigationController;
	(void)animated;
	// Hide the centred native title; lmTitleLabel is the visible one.
	if (viewController.navigationItem.titleView == nil) {
		viewController.navigationItem.titleView = [[UIView alloc] initWithFrame:
			CGRectMake(0, 0, 1, 1)];
	}
	[self lm_layoutTitle];
}

@end