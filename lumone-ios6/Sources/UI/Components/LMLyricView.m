#import "LMLyricView.h"
#import "LMTheme.h"
#import "LMLyricLine.h"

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
		self.separatorStyle = UITableViewCellSeparatorStyleNone;
		self.dataSource = self;
		self.delegate = self;
		self.rowHeight = 56.0;
		self.showTranslation = YES;
		_lines = @[];
		_currentIndex = -1;
	}
	return self;
}

- (void)setLines:(NSArray *)lines {
	_lines = [lines copy] ?: @[];
	_currentIndex = -1;
	[self reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [_lines count];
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
		main = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 8.0, kLMScreenWidth - 32.0, 24.0)];
		main.tag = 1;
		main.backgroundColor = LMColorSunken();
		main.opaque = YES;
		main.font = LMFontBody();
		main.textAlignment = NSTextAlignmentCenter;
		[cell.contentView addSubview:main];
		trans = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 32.0, kLMScreenWidth - 32.0, 18.0)];
		trans.tag = 2;
		trans.backgroundColor = LMColorSunken();
		trans.opaque = YES;
		trans.font = LMFontSub();
		trans.textAlignment = NSTextAlignmentCenter;
		[cell.contentView addSubview:trans];
	} else {
		main = (UILabel *)[cell.contentView viewWithTag:1];
		trans = (UILabel *)[cell.contentView viewWithTag:2];
	}
	LMLyricLine *line = [_lines objectAtIndex:indexPath.row];
	main.text = line.text ?: @"";
	trans.text = (self.showTranslation && [line.translation length] > 0) ? line.translation : @"";
	BOOL active = ((NSInteger)indexPath.row == _currentIndex);
	main.textColor = active ? LMColorAccent() : LMColorTextPrimary();
	trans.textColor = active ? LMColorAccentDim() : LMColorTextSecondary();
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
	_currentIndex = found;
	[self reloadData];
	if (found >= 0) {
		[self scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:found inSection:0]
			atScrollPosition:UITableViewScrollPositionMiddle animated:YES];
	}
}

@end
