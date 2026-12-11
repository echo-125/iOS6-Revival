#import "LMBaseTableVC.h"
#import "LMTheme.h"

@implementation LMBaseTableVC {
	UIActivityIndicatorView *_footerSpinner;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = LMColorBase();
	self.tableView.backgroundColor = LMColorBase();
	self.tableView.opaque = YES;
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	self.tableView.contentInset = UIEdgeInsetsMake(0, 0, kLMTabBarHeight + kLMMiniPlayerHeight, 0);
	self.tableView.scrollIndicatorInsets = self.tableView.contentInset;
	self.tableView.rowHeight = kLMRowHeight;

	_emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 120.0, kLMScreenWidth - 32.0, 40.0)];
	_emptyLabel.backgroundColor = LMColorBase();
	_emptyLabel.opaque = YES;
	_emptyLabel.textColor = LMColorTextTertiary();
	_emptyLabel.font = LMFontSub();
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.numberOfLines = 2;
	_emptyLabel.hidden = YES;
	[self.view addSubview:_emptyLabel];
}

- (void)showEmpty:(NSString *)text {
	_emptyLabel.text = text ?: @"";
	_emptyLabel.hidden = NO;
}

- (void)hideEmpty {
	_emptyLabel.hidden = YES;
}

- (void)setFooterLoading:(BOOL)loading {
	if (loading) {
		if (_footerSpinner == nil) {
			_footerSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
			_footerSpinner.frame = CGRectMake(0, 0, kLMScreenWidth, 40.0);
			_footerSpinner.backgroundColor = LMColorBase();
			_footerSpinner.opaque = YES;
		}
		self.tableView.tableFooterView = _footerSpinner;
		[_footerSpinner startAnimating];
	} else {
		[_footerSpinner stopAnimating];
		self.tableView.tableFooterView = nil;
	}
}

@end
