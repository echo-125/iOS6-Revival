#import "LMMeVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMSessionStore.h"
#import "LMStoragePaths.h"
#import "LMLibraryService.h"
#import "LMNetEaseProvider.h"
#import "LMNetworkClient.h"
#import "LMAudioProxy.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import "LMQRLoginVC.h"
#import "LMSourceManagerVC.h"
#import "LMAlarmSettingsVC.h"

@interface LMMeVC ()
@property (nonatomic, strong) NSArray *sections;
@end

@implementation LMMeVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"我的";
	self.sections = @[
		@[@"account"],
		@[@"source", @"alarm"],
		@[@"quality", @"cache"],
		@[@"about", @"diag"],
	];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return [self.sections count]; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [[self.sections objectAtIndex:section] count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section { return 22.0; }

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
	UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 22)];
	v.backgroundColor = LMColorBase();
	v.opaque = YES;
	return v;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath { return 50.0; }

- (NSString *)keyForIndex:(NSIndexPath *)indexPath {
	return [[self.sections objectAtIndex:indexPath.section] objectAtIndex:indexPath.row];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"me";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.textLabel.backgroundColor = LMColorBase();
		cell.textLabel.textColor = LMColorTextPrimary();
		cell.textLabel.font = LMFontBody();
		cell.detailTextLabel.backgroundColor = LMColorBase();
		cell.detailTextLabel.textColor = LMColorTextSecondary();
		cell.detailTextLabel.font = LMFontSub();
	}
	NSString *key = [self keyForIndex:indexPath];
	NSString *title = @"";
	NSString *detail = @"";
	BOOL chevron = NO;
	if ([key isEqualToString:@"account"]) {
		LMSessionStore *s = [LMSessionStore shared];
		title = @"账号";
		if ([s loggedIn]) detail = ([s.nickname length] > 0 ? s.nickname : [NSString stringWithFormat:@"uid=%@", s.uid]);
		else detail = @"未登录 · 扫码登录";
		chevron = YES;
	} else if ([key isEqualToString:@"source"]) { title = @"音源管理"; detail = @"网易云 / 解锁源"; chevron = YES; }
	else if ([key isEqualToString:@"alarm"]) { title = @"闹钟设置"; detail = @"每日 / 仅一次"; chevron = YES; }
	else if ([key isEqualToString:@"quality"]) {
		BOOL fast = [[NSUserDefaults standardUserDefaults] integerForKey:@"lumone.audioQuality"] == 1;
		title = @"播放与音质"; detail = fast ? @"极速 64k" : @"标准 128k"; chevron = YES;
	} else if ([key isEqualToString:@"cache"]) { title = @"存储与缓存"; detail = @"清理缓存（保留登录）"; chevron = YES; }
	else if ([key isEqualToString:@"about"]) { title = @"关于 Lumone"; detail = LM_VERSION; }
	else if ([key isEqualToString:@"diag"]) {
		NSString *ca = [[[LMNetworkClient controlClient] caBundlePath] lastPathComponent];
		title = @"诊断";
		detail = [NSString stringWithFormat:@"RSS %.1fMB · 代理 %d:%u · CA %@",
			[[LMDiagnostics shared] residentMegabytes],
			[[LMAudioProxy shared] running] ? 1 : 0, (unsigned int)[[LMAudioProxy shared] port], ca];
	}
	cell.textLabel.text = title;
	cell.detailTextLabel.text = detail;
	cell.accessoryType = chevron ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	NSString *key = [self keyForIndex:indexPath];
	if ([key isEqualToString:@"account"]) {
		[self.navigationController pushViewController:[[LMQRLoginVC alloc] init] animated:YES];
	} else if ([key isEqualToString:@"source"]) {
		[self.navigationController pushViewController:[[LMSourceManagerVC alloc] init] animated:YES];
	} else if ([key isEqualToString:@"alarm"]) {
		[self.navigationController pushViewController:[[LMAlarmSettingsVC alloc] init] animated:YES];
	} else if ([key isEqualToString:@"quality"]) {
		NSInteger q = [[NSUserDefaults standardUserDefaults] integerForKey:@"lumone.audioQuality"];
		q = (q == 1) ? 0 : 1;
		[[NSUserDefaults standardUserDefaults] setInteger:q forKey:@"lumone.audioQuality"];
		[[NSUserDefaults standardUserDefaults] synchronize];
		[LMToast showMessage:(q == 1 ? @"音质：极速 64k" : @"音质：标准 128k")];
		[tableView reloadData];
	} else if ([key isEqualToString:@"cache"]) {
		[[LMLibraryService shared] clearAllCaches];
		NSFileManager *fm = [NSFileManager defaultManager];
		[fm removeItemAtPath:[[[LMStoragePaths shared] cachesDirectory] stringByAppendingPathComponent:@"lyrics"] error:NULL];
		[fm removeItemAtPath:[[[LMStoragePaths shared] cachesDirectory] stringByAppendingPathComponent:@"covers"] error:NULL];
		BOOL still = [[LMSessionStore shared] loggedIn];
		[LMToast showMessage:still ? @"缓存已清理，登录已保留" : @"缓存已清理"];
		[tableView reloadData];
	}
}

@end
