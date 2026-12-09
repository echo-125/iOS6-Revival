#import "KMTableViewController.h"

#import "KMTrackCell.h"
#import "KMUITheme.h"

@implementation KMTableViewController

- (instancetype)initWithStyle:(UITableViewStyle)style {
	self = [super initWithStyle:style];
	if (self) {
		_emptyMessage = @"";
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];

	BOOL grouped = (self.tableView.style == UITableViewStyleGrouped);
	self.view.opaque = YES;
	self.tableView.opaque = YES;
	self.tableView.rowHeight = kKMRowHeight;
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
	if (!grouped) {
		self.view.backgroundColor = KMColorBackground();
		self.tableView.backgroundColor = KMColorBackground();
		self.tableView.separatorColor = KMColorSeparator();
		// Prevent UITableViewStylePlain from rendering stray separator lines
		// below short or empty lists.
		self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	} else {
		self.view.backgroundColor = [UIColor groupTableViewBackgroundColor];
	}
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

	_emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 0.0, kKMScreenWidth - 32.0, 80.0)];
	_emptyLabel.opaque = YES;
	_emptyLabel.backgroundColor = grouped ? [UIColor groupTableViewBackgroundColor] : KMColorBackground();
	_emptyLabel.font = [UIFont systemFontOfSize:14.0];
	_emptyLabel.textColor = KMColorSubText();
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.lineBreakMode = NSLineBreakByWordWrapping;
	_emptyLabel.hidden = YES;
	[self.tableView addSubview:_emptyLabel];

	_loadingSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	_loadingSpinner.hidesWhenStopped = YES;
	[self.tableView addSubview:_loadingSpinner];

	[self applyBottomInset];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyBottomInset];
}

- (CGFloat)bottomReservedHeight {
	return kKMMiniPlayerHeight + 6.0;
}

- (CGFloat)effectiveBottomReservedHeight {
	CGFloat base = [self bottomReservedHeight];
	if (base <= 0.0) {
		return 0.0;
	}
	if (self.tableView.window != nil && self.tabBarController != nil) {
		CGRect tvInWin = [self.tableView convertRect:self.tableView.bounds toView:self.tableView.window];
		CGFloat tabH = self.tabBarController.tabBar ? self.tabBarController.tabBar.frame.size.height : 49.0;
		CGFloat miniTop = self.tableView.window.bounds.size.height - tabH - kKMMiniPlayerHeight;
		CGFloat overlap = MAX(0.0, CGRectGetMaxY(tvInWin) - miniTop);
		if (overlap > 0.0) {
			return overlap + 6.0;
		}
	}
	return base;
}

- (void)applyBottomInset {
	CGFloat reserved = [self effectiveBottomReservedHeight];
	UIEdgeInsets inset = self.tableView.contentInset;
	if (fabs(inset.bottom - reserved) > 0.5) {
		inset.bottom = reserved;
		self.tableView.contentInset = inset;
		self.tableView.scrollIndicatorInsets = inset;
	}
}

- (void)layoutEmptyLabel {
	CGFloat headerHeight = self.tableView.tableHeaderView
		? self.tableView.tableHeaderView.frame.size.height : 0.0;
	CGFloat reserved = [self effectiveBottomReservedHeight];
	CGFloat visibleHeight = MAX(44.0, self.tableView.bounds.size.height - headerHeight - reserved);
	CGFloat labelHeight = MIN(80.0, visibleHeight);
	CGFloat labelTop = headerHeight + MAX(0.0, (visibleHeight - labelHeight) / 2.0);
	if (self.showsLoadingSpinner) {
		labelTop += 14.0;
	}
	self.emptyLabel.frame = CGRectMake(16.0,
									   labelTop,
									   self.tableView.bounds.size.width - 32.0,
									   labelHeight);
	self.loadingSpinner.center = CGPointMake(floor(self.tableView.bounds.size.width / 2.0),
											 MAX(headerHeight + 18.0, labelTop - 10.0));
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	[self applyBottomInset];
	[self layoutEmptyLabel];
}

- (void)setEmptyMessage:(NSString *)emptyMessage {
	_emptyMessage = [emptyMessage copy];
	[self updateEmptyState];
}

- (void)setShowsLoadingSpinner:(BOOL)showsLoadingSpinner {
	_showsLoadingSpinner = showsLoadingSpinner;
	[self updateEmptyState];
}

- (void)updateEmptyState {
	NSInteger rows = 0;
	for (NSInteger section = 0; section < [self.tableView numberOfSections]; section++) {
		rows += [self.tableView numberOfRowsInSection:section];
	}
	self.emptyLabel.hidden = (rows > 0 || [self.emptyMessage length] == 0);
	self.emptyLabel.text = self.emptyMessage ?: @"";
	if (rows == 0 && self.showsLoadingSpinner) {
		[self layoutEmptyLabel];
		[self.loadingSpinner startAnimating];
		[self.tableView bringSubviewToFront:self.loadingSpinner];
	} else {
		[self.loadingSpinner stopAnimating];
	}
	if (!self.emptyLabel.hidden) {
		[self layoutEmptyLabel];
		[self.tableView bringSubviewToFront:self.emptyLabel];
	}
}

- (void)retryVisibleCovers {
	for (UITableViewCell *cell in [self.tableView visibleCells]) {
		if ([cell isKindOfClass:[KMTrackCell class]]) {
			[(KMTrackCell *)cell retryCover];
		}
	}
}

@end
