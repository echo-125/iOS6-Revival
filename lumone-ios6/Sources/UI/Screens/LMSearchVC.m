#import "LMSearchVC.h"
#import "LMTheme.h"
#import "LMSegmented.h"
#import "LMTrackRow.h"
#import "LMPlaylistRow.h"
#import "LMTrackListVC.h"
#import "LMNowPlayingVC.h"
#import "LMTrack.h"
#import "LMPlaylist.h"
#import "LMNetEaseProvider.h"
#import "LMPlaybackCoordinator.h"
#import "LMToast.h"
#import "LMIconFactory.h"

enum {
	LMTagSearchContainer = 5200,
	LMTagSearchField = 5201,
	LMTagSearchCancel = 5202,
	LMTagSearchSegmented = 5203,
	LMTagSearchClear = 5204,
};

@interface LMSearchVC () <UITextFieldDelegate>
@property (nonatomic, strong) UIView *searchContainer;
@property (nonatomic, strong) UIImageView *fieldBackground;
@property (nonatomic, strong) UIImageView *searchIcon;
@property (nonatomic, strong) UITextField *textField;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UIButton *clearButton;
@property (nonatomic, strong) UIButton *cancelButton;
@property (nonatomic, strong) LMSegmented *segmented;
@property (nonatomic, strong) NSArray *results;
@property (nonatomic, assign) NSInteger generation;
@property (nonatomic, assign) BOOL editing;
@end

@implementation LMSearchVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"搜索";
	self.results = @[];
	[self buildHeader];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 76.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;

	self.searchContainer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 44.0)];
	self.searchContainer.tag = LMTagSearchContainer;
	self.searchContainer.backgroundColor = LMColorBase();
	self.searchContainer.opaque = YES;
	[header addSubview:self.searchContainer];

	self.fieldBackground = [[UIImageView alloc] initWithFrame:CGRectMake(12, 5, 296, 34)];
	self.fieldBackground.image = LMImageCapsule(LMColorChip(), LMColorLineStrong(), 34.0);
	self.fieldBackground.opaque = YES;
	[self.searchContainer addSubview:self.fieldBackground];

	self.searchIcon = [[UIImageView alloc] initWithFrame:CGRectMake(22, 16, 14, 14)];
	self.searchIcon.image = [LMIconFactory icon:LMIconSearch color:LMColorTextMuted() size:14];
	self.searchIcon.backgroundColor = LMColorChip();
	self.searchIcon.opaque = YES;
	[self.searchContainer addSubview:self.searchIcon];

	self.textField = [[UITextField alloc] initWithFrame:CGRectMake(42, 7, 204, 30)];
	self.textField.tag = LMTagSearchField;
	self.textField.backgroundColor = LMColorChip();
	self.textField.opaque = YES;
	self.textField.font = LMFontBody();
	self.textField.textColor = LMColorTextPrimary();
	self.textField.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
	self.textField.keyboardAppearance = UIKeyboardAppearanceAlert;
	self.textField.returnKeyType = UIReturnKeySearch;
	self.textField.autocorrectionType = UITextAutocorrectionTypeNo;
	self.textField.autocapitalizationType = UITextAutocapitalizationTypeNone;
	self.textField.clearButtonMode = UITextFieldViewModeNever;
	self.textField.delegate = self;
	[self.textField addTarget:self action:@selector(textChanged)
		forControlEvents:UIControlEventEditingChanged];
	[self.searchContainer addSubview:self.textField];

	self.placeholderLabel = [[UILabel alloc] initWithFrame:CGRectMake(42, 13, 190, 18)];
	self.placeholderLabel.backgroundColor = LMColorChip();
	self.placeholderLabel.opaque = YES;
	self.placeholderLabel.font = LMFontBody();
	self.placeholderLabel.textColor = [UIColor colorWithRed:0x63/255.0 green:0x6A/255.0
		blue:0x7A/255.0 alpha:1.0];
	self.placeholderLabel.text = @"搜索歌曲 / 歌手 / 专辑 / 歌单";
	self.placeholderLabel.userInteractionEnabled = NO;
	[self.searchContainer addSubview:self.placeholderLabel];

	self.clearButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.clearButton.frame = CGRectMake(250, 11, 22, 22);
	self.clearButton.tag = LMTagSearchClear;
	self.clearButton.backgroundColor = LMColorChip();
	self.clearButton.opaque = YES;
	[self.clearButton setImage:[LMIconFactory icon:LMIconClose color:LMColorTextMuted() size:14]
		forState:UIControlStateNormal];
	[self.clearButton addTarget:self action:@selector(clearText)
		forControlEvents:UIControlEventTouchUpInside];
	self.clearButton.hidden = YES;
	[self.searchContainer addSubview:self.clearButton];

	self.cancelButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.cancelButton.frame = CGRectMake(262, 5, 48, 34);
	self.cancelButton.tag = LMTagSearchCancel;
	self.cancelButton.backgroundColor = LMColorBase();
	self.cancelButton.opaque = YES;
	[self.cancelButton setTitle:@"取消" forState:UIControlStateNormal];
	[self.cancelButton setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	self.cancelButton.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:14.0];
	[self.cancelButton addTarget:self action:@selector(cancelEditing)
		forControlEvents:UIControlEventTouchUpInside];
	self.cancelButton.hidden = YES;
	[self.searchContainer addSubview:self.cancelButton];

	self.segmented = [[LMSegmented alloc] initWithTitles:@[@"单曲", @"歌手", @"专辑", @"歌单"]];
	self.segmented.tag = LMTagSearchSegmented;
	self.segmented.frame = CGRectMake(0, 44.0, kLMScreenWidth, 32.0);
	__weak LMSearchVC *weakSelf = self;
	self.segmented.onSelect = ^(NSInteger index) {
		(void)index;
		[weakSelf performSearch];
	};
	[header addSubview:self.segmented];

	self.tableView.tableHeaderView = header;
}

- (void)setEditingLayout:(BOOL)editing {
	if (self.editing == editing) return;
	self.editing = editing;
	CGFloat bgWidth = editing ? 242.0 : 296.0;
	CGFloat fieldWidth = editing ? 160.0 : 204.0;
	CGFloat clearX = editing ? 196.0 : 250.0;
	[UIView animateWithDuration:0.18 animations:^{
		CGRect frame = self.fieldBackground.frame;
		frame.size.width = bgWidth;
		self.fieldBackground.frame = frame;
		frame = self.textField.frame;
		frame.size.width = fieldWidth;
		self.textField.frame = frame;
		frame = self.clearButton.frame;
		frame.origin.x = clearX;
		self.clearButton.frame = frame;
	}];
	self.cancelButton.hidden = !editing;
}

- (void)textChanged {
	BOOL empty = ([self.textField.text length] == 0);
	self.placeholderLabel.hidden = !empty;
	self.clearButton.hidden = empty;
	if (!self.editing) [self setEditingLayout:NO];
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
	(void)textField;
	[self setEditingLayout:YES];
	self.clearButton.hidden = ([self.textField.text length] == 0);
}

- (void)textFieldDidEndEditing:(UITextField *)textField {
	(void)textField;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	[textField resignFirstResponder];
	[self performSearch];
	return YES;
}

- (void)cancelEditing {
	[self.textField resignFirstResponder];
	[self setEditingLayout:NO];
	self.cancelButton.hidden = YES;
}

- (void)clearText {
	self.textField.text = @"";
	self.placeholderLabel.hidden = NO;
	self.clearButton.hidden = YES;
	[self performSearch];
}

- (void)searchForKeyword:(NSString *)keyword typeIndex:(NSInteger)typeIndex {
	(void)self.view;
	NSString *trimmed = [keyword stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
	if (typeIndex >= 0 && typeIndex <= 3) {
		self.segmented.selectedIndex = typeIndex;
	}
	[self.textField resignFirstResponder];
	[self setEditingLayout:NO];
	self.cancelButton.hidden = YES;
	self.textField.text = trimmed;
	[self textChanged];
	[self performSearch];
}

- (LMSearchType)currentType {
	switch (self.segmented.selectedIndex) {
		case 1: return LMSearchTypeArtist;
		case 2: return LMSearchTypeAlbum;
		case 3: return LMSearchTypePlaylist;
		default: return LMSearchTypeSong;
	}
}

- (void)performSearch {
	NSString *keyword = [self.textField.text stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([keyword length] == 0) {
		self.results = @[];
		[self.tableView reloadData];
		return;
	}
	self.generation += 1;
	NSInteger gen = self.generation;
	[self setFooterLoading:YES];
	__weak LMSearchVC *weakSelf = self;
	[[LMNetEaseProvider shared] searchWithKeywords:keyword type:[self currentType]
		limit:30 offset:0
		completion:^(NSArray *items, BOOL hasMore, NSError *error) {
			LMSearchVC *self_ = weakSelf;
			if (self_ == nil || self_.generation != gen) return;
			[self_ setFooterLoading:NO];
			self_.results = items ?: @[];
			if ([self_.results count] == 0) [self_ showEmpty:@"没有结果"];
			else [self_ hideEmpty];
			[self_.tableView reloadData];
		}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return [self.results count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
	if ([self currentType] == LMSearchTypeSong) return 56.0;
	if ([self currentType] == LMSearchTypePlaylist) return 64.0;
	return 52.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	id item = [self.results objectAtIndex:indexPath.row];
	if ([self currentType] == LMSearchTypeSong && [item isKindOfClass:[LMTrack class]]) {
		static NSString *ident = @"srchtrk";
		LMTrackRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
		if (cell == nil) cell = [[LMTrackRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		[cell configureWithTrack:item isCurrent:NO isPlaying:NO];
		return cell;
	}
	if ([self currentType] == LMSearchTypePlaylist && [item isKindOfClass:[LMPlaylist class]]) {
		static NSString *ident = @"srchpl";
		LMPlaylistRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
		if (cell == nil) cell = [[LMPlaylistRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		[cell configureWithPlaylist:item];
		return cell;
	}
	static NSString *ident = @"srchraw";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.textLabel.backgroundColor = LMColorBase();
		cell.textLabel.textColor = LMColorTextPrimary();
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	}
	NSString *name = ([item isKindOfClass:[NSDictionary class]]) ? [item objectForKey:@"name"] : @"";
	cell.textLabel.text = [name isKindOfClass:[NSString class]] ? name : @"";
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	id item = [self.results objectAtIndex:indexPath.row];
	if ([item isKindOfClass:[LMTrack class]]) {
		NSMutableArray *songs = [NSMutableArray array];
		for (id it in self.results) if ([it isKindOfClass:[LMTrack class]]) [songs addObject:it];
		NSInteger idx = [songs indexOfObject:item];
		[[LMPlaybackCoordinator shared] setQueue:songs startIndex:(idx == NSNotFound ? 0 : idx)];
		[LMPlaybackCoordinator shared].queueContext = nil;
		[[LMPlaybackCoordinator shared] play];
		[self presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
	} else if ([item isKindOfClass:[LMPlaylist class]]) {
		LMPlaylist *p = item;
		[self.navigationController pushViewController:
			[[LMTrackListVC alloc] initWithSource:LMTrackListSourcePlaylist
				identifier:p.playlistId title:p.name coverPath:p.coverPath]
			animated:YES];
	} else if ([item isKindOfClass:[NSDictionary class]]) {
		NSDictionary *dict = (NSDictionary *)item;
		id rawId = [dict objectForKey:@"id"];
		NSString *ident = [rawId respondsToSelector:@selector(longLongValue)]
			? [NSString stringWithFormat:@"%lld", [rawId longLongValue]] : @"";
		NSString *title = [dict objectForKey:@"name"];
		if (![title isKindOfClass:[NSString class]]) title = @"";
		if ([ident length] > 0) {
			LMSearchType t = [self currentType];
			if (t == LMSearchTypeArtist) {
				[self.navigationController pushViewController:
					[[LMTrackListVC alloc] initWithSource:LMTrackListSourceArtistHot
						identifier:ident title:title]
					animated:YES];
			} else if (t == LMSearchTypeAlbum) {
				NSString *pic = [dict objectForKey:@"picUrl"];
				if (![pic isKindOfClass:[NSString class]]) pic = nil;
				[self.navigationController pushViewController:
					[[LMTrackListVC alloc] initWithSource:LMTrackListSourceAlbum
						identifier:ident title:title coverPath:pic]
					animated:YES];
			}
		}
	}
}

@end