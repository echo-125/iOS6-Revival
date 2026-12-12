#import "LMQueueVC.h"
#import "LMTheme.h"
#import "LMTrack.h"
#import "LMPlaybackCoordinator.h"
#import "LMBackButton.h"

@interface LMQueueCell : UITableViewCell
@property (nonatomic, strong) UIView *amberBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UIView *separator;
@end

@implementation LMQueueCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = LMColorBase();
		self.contentView.backgroundColor = LMColorBase();
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		_amberBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 3, 52)];
		_amberBar.backgroundColor = LMColorAccent();
		_amberBar.opaque = YES;
		[self.contentView addSubview:_amberBar];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 7, 288, 20)];
		_titleLabel.backgroundColor = LMColorBase();
		_titleLabel.opaque = YES;
		_titleLabel.font = LMFontBody();
		_titleLabel.textColor = LMColorTextPrimary();
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_titleLabel];

		_subLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 29, 288, 15)];
		_subLabel.backgroundColor = LMColorBase();
		_subLabel.opaque = YES;
		_subLabel.font = LMFontSub();
		_subLabel.textColor = LMColorTextSecondary();
		_subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_subLabel];

		_separator = LMSeparatorLine(292.0, LMColorLine());
		_separator.frame = CGRectMake(16, 52.0 - _separator.frame.size.height,
			292.0, _separator.frame.size.height);
		[self.contentView addSubview:_separator];
	}
	return self;
}

@end

@implementation LMQueueVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = [NSString stringWithFormat:@"播放队列 (%lu)",
		(unsigned long)[[[LMPlaybackCoordinator shared] queue] count]];
	[LMBackButton installCloseOn:self];
	self.tableView.rowHeight = 52.0;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return [[[LMPlaybackCoordinator shared] queue] count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
	return 52.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"queue";
	LMQueueCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) cell = [[LMQueueCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
	LMTrack *track = [[[LMPlaybackCoordinator shared] queue] objectAtIndex:indexPath.row];
	BOOL current = ([[LMPlaybackCoordinator shared] currentIndex] == (NSInteger)indexPath.row);
	cell.titleLabel.text = track.name ?: @"";
	cell.titleLabel.textColor = current ? LMColorAccent() : LMColorTextPrimary();
	cell.subLabel.text = track.artist ?: @"";
	cell.amberBar.hidden = !current;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	[[LMPlaybackCoordinator shared] playTrackAtIndex:indexPath.row completion:nil];
	[self dismissViewControllerAnimated:YES completion:nil];
}

@end