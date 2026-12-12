#import "LMSourceManagerVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMBackButton.h"

@interface LMSourceManagerVC ()
@property (nonatomic, strong) NSArray *sources; // dicts: id, name, note
@end

@implementation LMSourceManagerVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"音源管理";
	[LMBackButton installBackOn:self];
	// P4 seeds the registry UI; P5 fills live probe results.
	self.sources = @[
		@{@"id": @"netease", @"name": @"网易云（官方）", @"note": @"官方 eapi，始终启用"},
		@{@"id": @"pyncmd", @"name": @"pyncmd", @"note": @"第三方解锁源（P5 探活）"},
		@{@"id": @"kuwo", @"name": @"酷我", @"note": @"第三方解锁源（P5 探活）"},
		@{@"id": @"kugou", @"name": @"酷狗", @"note": @"第三方解锁源（P5 探活）"},
	];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [self.sources count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return 64.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"src";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	UILabel *name = nil;
	UILabel *note = nil;
	UISwitch *toggle = nil;
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		name = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, 220, 20)];
		name.tag = 1;
		name.backgroundColor = LMColorBase();
		name.opaque = YES;
		name.font = LMFontBody();
		name.textColor = LMColorTextPrimary();
		[cell.contentView addSubview:name];
		note = [[UILabel alloc] initWithFrame:CGRectMake(16, 32, 230, 16)];
		note.tag = 2;
		note.backgroundColor = LMColorBase();
		note.opaque = YES;
		note.font = LMFontSub();
		note.textColor = LMColorTextTertiary();
		[cell.contentView addSubview:note];
		toggle = [[UISwitch alloc] initWithFrame:CGRectMake(248, 16, 51, 31)];
		toggle.tag = 3;
		[toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
		[cell.contentView addSubview:toggle];
	} else {
		name = (UILabel *)[cell.contentView viewWithTag:1];
		note = (UILabel *)[cell.contentView viewWithTag:2];
		toggle = (UISwitch *)[cell.contentView viewWithTag:3];
	}
	NSDictionary *source = [self.sources objectAtIndex:indexPath.row];
	NSString *sid = [source objectForKey:@"id"];
	name.text = [source objectForKey:@"name"];
	note.text = [source objectForKey:@"note"];
	toggle.tag = 1000 + indexPath.row;
	NSString *key = [NSString stringWithFormat:@"lumone.source.%@.enabled", sid];
	BOOL enabled = ([[NSUserDefaults standardUserDefaults] objectForKey:key] != nil)
		? [[NSUserDefaults standardUserDefaults] boolForKey:key] : [sid isEqualToString:@"netease"];
	toggle.on = enabled;
	toggle.enabled = ![sid isEqualToString:@"netease"];
	return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
	NSInteger row = sender.tag - 1000;
	if (row < 0 || row >= (NSInteger)[self.sources count]) return;
	NSString *sid = [[self.sources objectAtIndex:row] objectForKey:@"id"];
	NSString *key = [NSString stringWithFormat:@"lumone.source.%@.enabled", sid];
	[[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:key];
	[[NSUserDefaults standardUserDefaults] synchronize];
	[LMToast showMessage:[NSString stringWithFormat:@"%@ %@", sid, sender.on ? @"已启用" : @"已关闭"]];
}

@end
