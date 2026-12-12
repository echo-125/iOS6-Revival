#import "LMQueueVC.h"
#import "LMTheme.h"
#import "LMTrack.h"
#import "LMPlaybackCoordinator.h"
#import "LMBackButton.h"

@implementation LMQueueVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = [NSString stringWithFormat:@"播放队列 (%lu)",
		(unsigned long)[[[LMPlaybackCoordinator shared] queue] count]];
	[LMBackButton installCloseOn:self];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [[[LMPlaybackCoordinator shared] queue] count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return 50.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"queue";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	UILabel *title = nil;
	UILabel *sub = nil;
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		title = [[UILabel alloc] initWithFrame:CGRectMake(16, 6, 280, 20)];
		title.tag = 1;
		title.backgroundColor = LMColorBase();
		title.opaque = YES;
		title.font = LMFontBody();
		[cell.contentView addSubview:title];
		sub = [[UILabel alloc] initWithFrame:CGRectMake(16, 27, 280, 15)];
		sub.tag = 2;
		sub.backgroundColor = LMColorBase();
		sub.opaque = YES;
		sub.font = LMFontSub();
		sub.textColor = LMColorTextSecondary();
		[cell.contentView addSubview:sub];
	} else {
		title = (UILabel *)[cell.contentView viewWithTag:1];
		sub = (UILabel *)[cell.contentView viewWithTag:2];
	}
	LMTrack *track = [[[LMPlaybackCoordinator shared] queue] objectAtIndex:indexPath.row];
	title.text = track.name ?: @"";
	sub.text = track.artist ?: @"";
	BOOL current = ([[LMPlaybackCoordinator shared] currentIndex] == (NSInteger)indexPath.row);
	title.textColor = current ? LMColorAccent() : LMColorTextPrimary();
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[[LMPlaybackCoordinator shared] playTrackAtIndex:indexPath.row completion:nil];
	[self dismissViewControllerAnimated:YES completion:nil];
}

@end
