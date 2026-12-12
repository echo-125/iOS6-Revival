#import "LMLyricView.h"
#import "LMTheme.h"
#import "LMLyricLine.h"
#import "LMLyricIndex.h"

static const CGFloat kLMLyricRowHeight = 44.0;
static const CGFloat kLMLyricTopInset = 68.0;
static const CGFloat kLMLyricBottomInset = 136.0;

// Owns its two labels. The previous version re-derived them with
// viewWithTag: on every configure; a dedicated subclass keeps the lookup
// cost at zero on the 2 Hz highlight path.
@interface LMLyricCell : UITableViewCell
@property (nonatomic, strong) UILabel *mainLabel;
@property (nonatomic, strong) UILabel *transLabel;
@end

@implementation LMLyricCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = LMColorSunken();
		self.contentView.backgroundColor = LMColorSunken();
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		CGFloat labelW = MAX(160.0, kLMScreenWidth - 32.0);
		_mainLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 3.0, labelW, 22.0)];
		_mainLabel.backgroundColor = LMColorSunken();
		_mainLabel.opaque = YES;
		_mainLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_mainLabel.textAlignment = NSTextAlignmentCenter;
		_mainLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_mainLabel];

		_transLabel = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 26.0, labelW, 14.0)];
		_transLabel.backgroundColor = LMColorSunken();
		_transLabel.opaque = YES;
		_transLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_transLabel.textAlignment = NSTextAlignmentCenter;
		_transLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_transLabel];
	}
	return self;
}

@end

@interface LMLyricView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) NSArray *lines;
@property (nonatomic, strong) LMLyricIndex *lyricIndex;
@property (nonatomic, assign) NSInteger currentIndex;
@end

@implementation LMLyricView

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame style:UITableViewStylePlain];
	if (self) {
		self.backgroundColor = LMColorSunken();
		self.opaque = YES;
		self.clipsToBounds = YES;
		self.separatorStyle = UITableViewCellSeparatorStyleNone;
		self.showsVerticalScrollIndicator = NO;
		self.dataSource = self;
		self.delegate = self;
		self.rowHeight = kLMLyricRowHeight;
		self.showTranslation = YES;
		// Top inset places the active line in the upper-middle golden zone while
		// letting up to 4 full rows fit cleanly inside the 248pt viewport.
		self.contentInset = UIEdgeInsetsMake(kLMLyricTopInset, 0.0, kLMLyricBottomInset, 0.0);
		self.scrollIndicatorInsets = self.contentInset;
		_lines = @[];
		self.lyricIndex = [[LMLyricIndex alloc] init];
		_currentIndex = -1;
	}
	return self;
}

- (BOOL)hasTranslation {
	return self.lyricIndex.hasTranslations;
}

- (void)setLines:(NSArray *)lines {
	_lines = [lines copy] ?: @[];
	// Build the sorted index once per track: the O(N) reverse scan it replaces
	// ran on every 500 ms tick.
	[self.lyricIndex setLines:_lines];
	_currentIndex = [_lines count] > 0 ? 0 : -1;
	self.contentOffset = CGPointMake(0, -self.contentInset.top);
	[self reloadData];
}

- (void)setShowTranslation:(BOOL)showTranslation {
	_showTranslation = showTranslation;
	[self reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return (NSInteger)[_lines count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
	return kLMLyricRowHeight;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"lyric";
	LMLyricCell *cell = (LMLyricCell *)[tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[LMLyricCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
	}
	LMLyricLine *line = [_lines objectAtIndex:indexPath.row];
	BOOL active = ((NSInteger)indexPath.row == _currentIndex);
	cell.mainLabel.text = line.text ?: @"";
	cell.mainLabel.font = active ? LMFontLyricCurrent() : LMFontLyricNormal();
	cell.mainLabel.textColor = active ? LMColorAccent() : LMColorLyricIdle();
	NSString *translation = (self.showTranslation && [line.translation length] > 0)
		? line.translation : @"";
	cell.transLabel.text = translation;
	cell.transLabel.font = LMFontLyricTranslation();
	cell.transLabel.textColor = active ? LMColorAccentTranslation() : LMColorTextSecondary();
	cell.transLabel.hidden = ([translation length] == 0);
	return cell;
}

- (void)updateToTimeMs:(NSInteger)timeMs {
	if ([_lines count] == 0) {
		_currentIndex = -1;
		return;
	}
	// Untimed plain lyrics (all timestamps 0 across multiple lines): keep readable
	// without forcing row 0 highlight or snapping scroll position back.
	if (self.lyricIndex.isUntimed) {
		if (_currentIndex != -1) {
			_currentIndex = -1;
			[self reloadData];
		}
		return;
	}
	NSUInteger foundIndex = [self.lyricIndex indexForTimeMs:timeMs];
	NSInteger found = (foundIndex == NSNotFound) ? 0 : (NSInteger)foundIndex;
	if (found == _currentIndex) return;
	NSInteger previous = _currentIndex;
	_currentIndex = found;

	NSInteger count = (NSInteger)[_lines count];
	NSMutableArray *rows = [NSMutableArray arrayWithCapacity:2];
	if (previous >= 0 && previous < count) {
		[rows addObject:[NSIndexPath indexPathForRow:previous inSection:0]];
	}
	if (found >= 0 && found < count) {
		[rows addObject:[NSIndexPath indexPathForRow:found inSection:0]];
	}
	// One batched reload instead of two sequential calls (each of which triggers
	// its own layout pass on a 4s).
	if ([rows count] > 0) {
		[self reloadRowsAtIndexPaths:rows withRowAnimation:UITableViewRowAnimationNone];
	}

	if (found >= 0 && found < count) {
		// Never fight a gesture in progress: snapping the offset mid-drag yanks
		// the table out from under the user's finger.
		if (self.dragging || self.decelerating) return;
		CGFloat targetY = (CGFloat)found * kLMLyricRowHeight - kLMLyricTopInset;
		CGFloat minY = -self.contentInset.top;
		CGFloat maxY = MAX(minY, self.contentSize.height + self.contentInset.bottom - self.bounds.size.height);
		if (targetY < minY) targetY = minY;
		if (targetY > maxY) targetY = maxY;
		if (fabs(self.contentOffset.y - targetY) < 0.5) return;
		[self setContentOffset:CGPointMake(0.0, targetY) animated:YES];
	}
}

@end
