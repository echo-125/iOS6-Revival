#import "LMLyricView.h"
#import "LMTheme.h"
#import "LMLyricLine.h"

static const CGFloat kLMLyricRowHeight = 44.0;

@interface LMLyricView () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) NSArray *lines;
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
		// (248 - 44) / 2: lets the current line, the first and the last all centre.
		self.contentInset = UIEdgeInsetsMake(102.0, 0.0, 102.0, 0.0);
		self.scrollIndicatorInsets = self.contentInset;
		_lines = @[];
		_currentIndex = -1;
	}
	return self;
}

- (BOOL)hasTranslation {
	for (LMLyricLine *line in _lines) {
		if ([line.translation length] > 0) return YES;
	}
	return NO;
}

- (void)setLines:(NSArray *)lines {
	_lines = [lines copy] ?: @[];
	_currentIndex = -1;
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
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	UILabel *main = nil;
	UILabel *trans = nil;
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorSunken();
		cell.contentView.backgroundColor = LMColorSunken();
		cell.contentView.opaque = YES;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		main = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 3.0, 288.0, 22.0)];
		main.tag = 1;
		main.backgroundColor = LMColorSunken();
		main.opaque = YES;
		main.textAlignment = NSTextAlignmentCenter;
		main.lineBreakMode = NSLineBreakByTruncatingTail;
		[cell.contentView addSubview:main];
		trans = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 26.0, 288.0, 14.0)];
		trans.tag = 2;
		trans.backgroundColor = LMColorSunken();
		trans.opaque = YES;
		trans.textAlignment = NSTextAlignmentCenter;
		trans.lineBreakMode = NSLineBreakByTruncatingTail;
		[cell.contentView addSubview:trans];
	} else {
		main = (UILabel *)[cell.contentView viewWithTag:1];
		trans = (UILabel *)[cell.contentView viewWithTag:2];
	}
	LMLyricLine *line = [_lines objectAtIndex:indexPath.row];
	BOOL active = ((NSInteger)indexPath.row == _currentIndex);
	main.text = line.text ?: @"";
	main.font = active ? LMFontLyricCurrent() : LMFontLyricNormal();
	main.textColor = active ? LMColorAccent() : LMColorLyricIdle();
	NSString *translation = (self.showTranslation && [line.translation length] > 0)
		? line.translation : @"";
	trans.text = translation;
	trans.font = LMFontLyricTranslation();
	trans.textColor = active ? LMColorAccentTranslation() : LMColorTextSecondary();
	trans.hidden = ([translation length] == 0);
	return cell;
}

- (void)updateToTimeMs:(NSInteger)timeMs {
	NSInteger found = -1;
	for (NSInteger i = (NSInteger)[_lines count] - 1; i >= 0; i--) {
		LMLyricLine *line = [_lines objectAtIndex:i];
		if (line.timeMs <= timeMs) {
			found = i;
			break;
		}
	}
	if (found == _currentIndex) return;
	NSInteger previous = _currentIndex;
	_currentIndex = found;

	// Update only the two affected rows: reloadData at 2 Hz stutters on a 4s.
	if (previous >= 0 && previous < (NSInteger)[_lines count]) {
		[self reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:previous inSection:0]]
			withRowAnimation:UITableViewRowAnimationNone];
	}
	if (found >= 0 && found < (NSInteger)[_lines count]) {
		[self reloadRowsAtIndexPaths:@[[NSIndexPath indexPathForRow:found inSection:0]]
			withRowAnimation:UITableViewRowAnimationNone];
		[self scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:found inSection:0]
			atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
	}
}

@end