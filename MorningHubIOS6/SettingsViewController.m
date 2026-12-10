#import "SettingsViewController.h"

#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"

// 设置页：全暗黑。
// iOS 6 的 UITableViewStyleGrouped 默认是浅灰条纹 + 白底分组卡片，
// 只改 backgroundColor 压不掉那条浅灰条纹，必须同时：
//   1. tableView.backgroundView 换成深色块（MHStyle 里统一处理）
//   2. cell 底色 / 选中态用暗黑色板
//   3. section header/footer 文字显式设成 #94A3B8（系统默认是深灰，在深底上看不清）
@interface SettingsViewController () <UITableViewDataSource, UITableViewDelegate,
	UIAlertViewDelegate, UITextFieldDelegate, UIActionSheetDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *intervals;
@property (nonatomic, assign) NSInteger pendingAlert;   // 0=改地址 1=改 key 2=清缓存
@property (nonatomic, strong) UITextField *inputField;

@end

@implementation SettingsViewController

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"设置";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	_intervals = @[@15, @30, @60];

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self
		action:@selector(done:)];
	// 模态弹窗的导航栏默认是浅色半透明，和主界面深炭金属有色差。
	// 统一刷成与 RootViewController 一致的深炭渐变 + 深岩灰按钮。
	[MHStyle applyDarkStyleToNavigationBar:self.navigationController.navigationBar];

	_tableView = [[UITableView alloc] initWithFrame:self.view.bounds
		style:UITableViewStyleGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 46.0;   // 固定行高
	[MHStyle applyDarkThemeToTableView:_tableView grouped:YES];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];
}

- (void)done:(id)sender
{
	[self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
	return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	if (section == 0)
		return 2;   // baseURL + apiKey
	if (section == 1)
		return [_intervals count];
	return 3;       // 清理缓存 + 连通性自检 + 重新生成今日早报
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	if (section == 0)
		return @"服务器";
	if (section == 1)
		return @"监控轮询间隔";
	return @"维护";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
	if (section == 0) {
		return [NSString stringWithFormat:
			@"配置文件：\n%@\n\n也可用宿主机 scripts/push_config.sh 写入。",
			MHConfigPath];
	}
	if (section == 1)
		return @"仅在监控页可见或床头模式下轮询，切走或退后台自动暂停。";
	return [NSString stringWithFormat:
		@"本地只保留最近 %d 天的音频与早报缓存（最多 %d 份），"
		 "每次启动和新音频下载完成后自动清理更早的。",
		MHLocalCacheRetentionDays, MHLocalCacheRetentionCount];
}

// iOS 6 的分组表头/表尾是系统画的 UILabel，默认深灰在深底上几乎看不清，
// 这里用 willDisplayHeaderView / willDisplayFooterView 统一刷成 #94A3B8。
- (void)tableView:(UITableView *)tableView
	willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section
{
	if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
		UITableViewHeaderFooterView *h = (UITableViewHeaderFooterView *)view;
		h.contentView.backgroundColor = MHColorPageDark;
		h.textLabel.textColor = MHColorTextMuted;
		h.textLabel.font = [UIFont boldSystemFontOfSize:12.5];
	}
}

- (void)tableView:(UITableView *)tableView
	willDisplayFooterView:(UIView *)view forSection:(NSInteger)section
{
	if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
		UITableViewHeaderFooterView *f = (UITableViewHeaderFooterView *)view;
		f.contentView.backgroundColor = MHColorPageDark;
		f.textLabel.textColor = MHColorTextMuted;
	}
}

- (UITableViewCell *)tableView:(UITableView *)tableView
	cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cellId = @"MHSettingsCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
			reuseIdentifier:cellId];
		cell.textLabel.font = [UIFont systemFontOfSize:15.5];
		cell.detailTextLabel.font = [UIFont systemFontOfSize:13.5];
		[MHStyle applyDarkThemeToCell:cell];
		// 分组表里每行之间画一条 #293241 细线（系统 separator 已关）。
		UIView *rule = [[UIView alloc] initWithFrame:CGRectZero];
		rule.backgroundColor = MHColorBorderDark;
		rule.opaque = YES;
		rule.tag = 7001;
		[cell.contentView addSubview:rule];
	}

	MHConfig *cfg = [MHConfig shared];

	if (indexPath.section == 0) {
		if (indexPath.row == 0) {
			cell.textLabel.text = @"服务器地址";
			cell.detailTextLabel.text = cfg.baseURL;
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		} else {
			cell.textLabel.text = @"API Key";
			cell.detailTextLabel.text = [cfg maskedAPIKey];
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		}
	} else if (indexPath.section == 1) {
		NSInteger interval = [cfg monitorIntervalSec];
		NSNumber *value = _intervals[indexPath.row];
		cell.textLabel.text = [NSString stringWithFormat:@"%@ 秒", value];
		cell.detailTextLabel.text = ([value integerValue] == interval) ? @"✓" : @"";
		cell.detailTextLabel.textColor = MHColorGreenLight;
		cell.accessoryType = UITableViewCellAccessoryNone;
	} else {
		cell.accessoryType = UITableViewCellAccessoryNone;
		if (indexPath.row == 0) {
			cell.textLabel.text = @"清理音频缓存";
			long long bytes = [[MHAudioCache shared] totalCacheBytes];
			cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 个 · %@",
				(long)[[MHAudioCache shared] cachedFileCount], MHFormatBytes(bytes)];
		} else if (indexPath.row == 1) {
			cell.textLabel.text = @"连通性自检";
			cell.detailTextLabel.text = @"";
		} else {
			// 「重新生成今日早报」：本轮从早报首页搬到这里。
			cell.textLabel.text = @"重新生成今日早报";
			cell.detailTextLabel.text = @"服务端异步 · 约 1-2 分钟";
		}
	}

	// 分割线：最后一行不画。
	UIView *rule = [cell.contentView viewWithTag:7001];
	NSInteger rows = [self tableView:tableView numberOfRowsInSection:indexPath.section];
	rule.hidden = (indexPath.row == rows - 1);
	rule.frame = CGRectMake(14, cell.contentView.bounds.size.height - 1,
		cell.contentView.bounds.size.width - 14, 1);
	rule.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleTopMargin;

	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];

	if (indexPath.section == 0) {
		if (indexPath.row == 0) {
			_pendingAlert = 0;
			[self promptForValue:@"服务器地址"
				current:[MHConfig shared].baseURL
				hint:@"必须以 https:// 开头"];
		} else {
			_pendingAlert = 1;
			[self promptForValue:@"API Key"
				current:[MHConfig shared].apiKey
				hint:@"服务端 .env 里的 API_KEY"];
		}
		return;
	}

	if (indexPath.section == 1) {
		NSNumber *value = _intervals[indexPath.row];
		[MHConfig shared].monitorIntervalSec = [value integerValue];
		[[MHConfig shared] save];
		[_tableView reloadData];
		return;
	}

	if (indexPath.row == 0) {
		_pendingAlert = 2;
		long long bytes = [[MHAudioCache shared] totalCacheBytes];
		UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"清理音频缓存"
			message:[NSString stringWithFormat:@"将删除全部已缓存音频（%@）。",
				MHFormatBytes(bytes)]
			delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"清理", nil];
		alert.tag = 100;
		[alert show];
	} else if (indexPath.row == 1) {
		[self runConnectivityCheck];
	} else {
		// 「重新生成今日早报」：本轮从早报首页搬到设置页维护分组。
		[self confirmRebuild];
	}
}

#pragma mark - 自测可查（不依赖 cell 真的被渲染）

// 分组表在无窗口 / 未布局时不会真的调 cellForRowAtIndexPath:，
// 遍历 view 只会看到空表。所以给自测留两个直接查数据源的入口。
- (NSInteger)maintenanceRowCount
{
	return 3;   // 清理缓存 / 连通性自检 / 重新生成今日早报
}

- (NSString *)maintenanceRowTitleAtIndex:(NSInteger)index
{
	switch (index) {
		case 0:  return @"清理音频缓存";
		case 1:  return @"连通性自检";
		case 2:  return @"重新生成今日早报";
		default: return nil;
	}
}

#pragma mark - 重新生成（从首页迁移过来）

// 与首页原来的实现完全一致：二次确认 → POST /rebuild → MHToast 反馈。
// 服务端是异步的，接口会立刻返回 running，真正的重建要 1-2 分钟。
- (void)confirmRebuild
{
	UIActionSheet *sheet = [[UIActionSheet alloc]
		initWithTitle:@"重新生成今日早报？\n（服务端异步执行，约需 1-2 分钟）"
		delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil
		otherButtonTitles:@"开始重新生成", nil];
	[sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (buttonIndex != 0)
		return;

	MHLog(@"设置页触发重新生成今日早报");
	[[MHDataStore shared] rebuildTodayWithCompletion:^(NSString *message, NSError *error) {
		if (error != nil) {
			UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"重生成失败"
				message:[MHAPI messageForError:error] delegate:nil
				cancelButtonTitle:@"好" otherButtonTitles:nil];
			[alert show];
			return;
		}
		UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"已开始"
			message:message ?: @"服务端正在重新生成，约 1-2 分钟后可在早报页刷新查看。"
			delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
		[alert show];
	}];
}

#pragma mark - 输入

- (void)promptForValue:(NSString *)title current:(NSString *)current hint:(NSString *)hint
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title
		message:[NSString stringWithFormat:@"\n%@", hint]
		delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"保存", nil];
	alert.tag = 200;
	[alert show];

	// iOS 6 的 UIAlertView 支持 addSubview，但要等它上屏后才好定位。
	UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(16, 62, 240, 30)];
	field.borderStyle = UITextBorderStyleRoundedRect;
	field.autocapitalizationType = UITextAutocapitalizationTypeNone;
	field.autocorrectionType = UITextAutocorrectionTypeNo;
	field.keyboardType = UIKeyboardTypeURL;
	field.text = current;
	field.delegate = self;
	field.tag = 300;
	[alert addSubview:field];
	_inputField = field;
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (alertView.tag == 100) {
		if (buttonIndex == 0)
			return;
		// 清空整个音频目录（不只是按日期清理）。
		NSFileManager *fm = [NSFileManager defaultManager];
		NSArray *names = [fm contentsOfDirectoryAtPath:MHAudioCacheDirectory error:NULL];
		NSInteger removed = 0;
		for (NSString *name in names) {
			if ([fm removeItemAtPath:
				[MHAudioCacheDirectory stringByAppendingPathComponent:name] error:NULL])
				removed++;
		}
		MHLog(@"设置页清空音频缓存: %ld 个", (long)removed);
		[_tableView reloadData];
		UIAlertView *done = [[UIAlertView alloc] initWithTitle:@"已清理"
			message:[NSString stringWithFormat:@"删除 %ld 个文件", (long)removed]
			delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
		[done show];
		return;
	}

	if (alertView.tag == 200) {
		if (buttonIndex == 0)
			return;

		NSString *value = [_inputField.text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([value length] == 0) {
			UIAlertView *warn = [[UIAlertView alloc] initWithTitle:@"不能为空"
				message:nil delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
			[warn show];
			return;
		}

		MHConfig *cfg = [MHConfig shared];
		if (_pendingAlert == 0) {
			if (![value hasPrefix:@"https://"]) {
				UIAlertView *warn = [[UIAlertView alloc] initWithTitle:@"必须用 HTTPS"
					message:@"服务器地址必须以 https:// 开头（契约要求全站 HTTPS）。"
					delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
				[warn show];
				return;
			}
			cfg.baseURL = value;
		} else {
			cfg.apiKey = value;
		}
		[cfg save];
		MHLog(@"设置已更新: baseURL=%@ apiKey=%@", cfg.baseURL, [cfg maskedAPIKey]);
		[_tableView reloadData];

		// 配置变了，立刻重试一次连通性。
		[self runConnectivityCheck];
	}
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
	[textField resignFirstResponder];
	return YES;
}

#pragma mark - 自检

- (void)runConnectivityCheck
{
	[[MHAPI shared] fetchHealth:^(NSDictionary *json, NSError *error) {
		if (error != nil) {
			UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"连接失败"
				message:[MHAPI messageForError:error] delegate:nil
				cancelButtonTitle:@"好" otherButtonTitles:nil];
			[alert show];
			return;
		}
		UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"连接正常"
			message:[NSString stringWithFormat:
				@"服务版本 %@\n运行 %.0f 分钟\n最新早报 %@",
				json[@"version"] ?: @"?",
				[json[@"uptime_sec"] doubleValue] / 60.0,
				json[@"briefing_latest_date"] ?: @"—"]
			delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
		[alert show];
	}];
}

@end
