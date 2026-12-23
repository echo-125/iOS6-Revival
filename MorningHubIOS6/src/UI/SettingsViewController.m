#import "SettingsViewController.h"

#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHFeedCache.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHQRScannerViewController.h"
#import "MHStyle.h"
#import "MHToast.h"

static NSString *MHMaskKeyPreview(NSString *key)
{
	if ([key length] == 0)
		return @"空";
	if ([key length] <= 8)
		return @"已识别";
	return [NSString stringWithFormat:@"%@…%@",
		[key substringToIndex:4],
		[key substringFromIndex:[key length] - 4]];
}

@class MHCitySearchViewController;
@class MHCloudFeedsViewController;

typedef NS_ENUM(NSInteger, MHSettingsAlertTag) {
	MHSettingsAlertClearAudio = 100,
	MHSettingsAlertClearFeeds = 101,
	MHSettingsAlertInputValue = 200,
	MHSettingsAlertConfirmQR  = 400,
	MHSettingsAlertInvalidQR  = 401
};

// 设置页：全暗黑。
// iOS 6 的 UITableViewStyleGrouped 默认是浅灰条纹 + 白底分组卡片，
// 只改 backgroundColor 压不掉那条浅灰条纹，必须同时：
//   1. tableView.backgroundView 换成深色块（MHStyle 里统一处理）
//   2. cell 底色 / 选中态用暗黑色板
//   3. section header/footer 文字显式设成 #94A3B8（系统默认是深灰，在深底上看不清）
@interface SettingsViewController () <UITableViewDataSource, UITableViewDelegate,
	UIAlertViewDelegate, UITextFieldDelegate, UIActionSheetDelegate, MHQRScannerDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *intervals;
@property (nonatomic, assign) NSInteger pendingAlert;   // 0=改地址 1=改 key 2=清缓存
@property (nonatomic, strong) UITextField *inputField;
@property (nonatomic, strong) NSDictionary *pendingQRConfig;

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
	return 4;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	if (section == 0)
		return 4;   // baseURL + apiKey + adminApiKey + 扫码导入 API Key
	if (section == 1)
		return 3;   // 天气城市 / 早报语速 / 云端订阅源
	if (section == 2)
		return [_intervals count];
	return 4;       // 清理音频缓存 + 清理订阅缓存 + 连通性自检 + 重新生成今日早报
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	if (section == 0)
		return @"服务器";
	if (section == 1)
		return @"云端设置";
	if (section == 2)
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

// 分组表头/表尾：统一走 MHStyle 的 iOS 6 原生样式（15pt Bold #4C566C +
// (0,1) 白色微投影；透明背景让 grouped 条纹透出来）。
- (void)tableView:(UITableView *)tableView
	willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section
{
	[MHStyle styleGroupedHeaderView:view];
}

- (void)tableView:(UITableView *)tableView
	willDisplayFooterView:(UIView *)view forSection:(NSInteger)section
{
	[MHStyle styleGroupedFooterView:view];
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
		// iOS 6「设置」的 Value1 右侧值统一是蓝灰 #385487。
		cell.detailTextLabel.textColor = MHColorValueBlue;
		// v1.2：删掉自绘分割线（tag 7001）—— 系统 grouped 表的原生 separator 已足够，
	}

	MHConfig *cfg = [MHConfig shared];
	cell.detailTextLabel.textColor = MHColorValueBlue;

	if (indexPath.section == 0) {
		if (indexPath.row == 0) {
			cell.textLabel.text = @"服务器地址";
			cell.detailTextLabel.text = cfg.baseURL;
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		} else if (indexPath.row == 1) {
			cell.textLabel.text = @"API Key";
			cell.detailTextLabel.text = [cfg maskedAPIKey];
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		} else if (indexPath.row == 2) {
			cell.textLabel.text = @"Admin Key";
			cell.detailTextLabel.text = [cfg maskedAdminKey];
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		} else {
			cell.textLabel.text = @"扫码导入 API Key";
			cell.detailTextLabel.text = @"相机";
			cell.detailTextLabel.textColor = MHColorAccent;
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		}
	} else if (indexPath.section == 1) {
		MHServerSettings *s = [MHDataStore shared].serverSettings;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		if (indexPath.row == 0) {
			cell.textLabel.text = @"天气城市";
			cell.detailTextLabel.text = [s.weatherCity length] > 0 ? s.weatherCity : @"深圳";
		} else if (indexPath.row == 1) {
			cell.textLabel.text = @"早报语速";
			cell.detailTextLabel.text = s.ttsRate ?: @"+0%";
		} else {
			cell.textLabel.text = @"云端订阅源";
			NSInteger disabled = (NSInteger)[s.disabledSources count];
			cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 源 · 禁用 %ld",
				(unsigned long)[[MHDataStore shared].feedSources count], (long)disabled];
		}
	} else if (indexPath.section == 2) {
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
			cell.textLabel.text = @"清理订阅缓存";
			long long bytes = [[MHFeedCache shared] totalCacheBytes];
			cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 个 · %@",
				(long)[[MHFeedCache shared] cachedFileCount], MHFormatBytes(bytes)];
		} else if (indexPath.row == 2) {
			cell.textLabel.text = @"连通性自检";
			cell.detailTextLabel.text = @"";
		} else {
			cell.textLabel.text = @"重新生成今日早报";
			cell.detailTextLabel.text = @"服务端异步 · 约 1-2 分钟";
		}
	}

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
		} else if (indexPath.row == 1) {
			_pendingAlert = 1;
			[self promptForValue:@"API Key"
				current:[MHConfig shared].apiKey
				hint:@"服务端 .env 里的 API_KEY（只读接口）"];
		} else if (indexPath.row == 2) {
			_pendingAlert = 3;
			[self promptForValue:@"Admin Key"
				current:[MHConfig shared].adminApiKey
				hint:@"写接口用；留空则回退 API Key"];
		} else {
			[self openQRScanner];
		}
		return;
	}

	if (indexPath.section == 1) {
		if (indexPath.row == 0) {
			[self openCitySearch];
		} else if (indexPath.row == 1) {
			[self chooseTTSRate];
		} else {
			[self openCloudFeeds];
		}
		return;
	}

	if (indexPath.section == 2) {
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
		long long bytes = [[MHFeedCache shared] totalCacheBytes];
		UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"清理订阅缓存"
			message:[NSString stringWithFormat:@"将删除全部已缓存订阅音频（%@）。",
				MHFormatBytes(bytes)]
			delegate:self cancelButtonTitle:@"取消" otherButtonTitles:@"清理", nil];
		alert.tag = 101;
		[alert show];
	} else if (indexPath.row == 2) {
		[self runConnectivityCheck];
	} else {
		[self confirmRebuild];
	}
}

#pragma mark - 扫码导入

- (void)openQRScanner
{
	MHQRScannerViewController *scanner = [[MHQRScannerViewController alloc] init];
	scanner.delegate = self;
	UINavigationController *nav = [[UINavigationController alloc]
		initWithRootViewController:scanner];
	[MHStyle applyDarkStyleToNavigationBar:nav.navigationBar];
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)qrScannerDidCancel:(MHQRScannerViewController *)scanner
{
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)qrScanner:(MHQRScannerViewController *)scanner didScanString:(NSString *)payload
{
	NSDictionary *parsed = [MHQRScannerViewController parseConfigPayload:payload];
	__weak SettingsViewController *weakSelf = self;
	[self dismissViewControllerAnimated:YES completion:^{
		SettingsViewController *ss = weakSelf;
		if (ss == nil)
			return;
		if (parsed == nil || [parsed[@"apiKey"] length] == 0) {
			UIAlertView *err = [[UIAlertView alloc] initWithTitle:@"未识别到 API Key"
				message:@"请扫描纯文本 API Key，或含 apiKey / api_key / API_KEY 的 JSON、URL、KEY=VALUE 二维码。"
				delegate:ss cancelButtonTitle:@"取消" otherButtonTitles:@"继续扫描", nil];
			err.tag = MHSettingsAlertInvalidQR;
			[err show];
			return;
		}
		NSString *baseURL = parsed[@"baseURL"];
		if ([baseURL length] > 0 && ![baseURL hasPrefix:@"https://"]) {
			UIAlertView *warn = [[UIAlertView alloc] initWithTitle:@"必须用 HTTPS"
				message:@"二维码中的服务器地址必须以 https:// 开头（契约要求全站 HTTPS）。"
				delegate:ss cancelButtonTitle:@"取消" otherButtonTitles:@"继续扫描", nil];
			warn.tag = MHSettingsAlertInvalidQR;
			[warn show];
			return;
		}

		ss.pendingQRConfig = parsed;
		NSMutableArray *lines = [NSMutableArray array];
		[lines addObject:[NSString stringWithFormat:@"API Key: %@",
			MHMaskKeyPreview(parsed[@"apiKey"])]];
		if ([parsed[@"adminApiKey"] length] > 0) {
			[lines addObject:[NSString stringWithFormat:@"Admin Key: %@",
				MHMaskKeyPreview(parsed[@"adminApiKey"])]];
		}
		if ([baseURL length] > 0) {
			[lines addObject:[NSString stringWithFormat:@"服务器: %@", baseURL]];
		}
		UIAlertView *confirm = [[UIAlertView alloc] initWithTitle:@"确认导入配置"
			message:[lines componentsJoinedByString:@"\n"]
			delegate:ss cancelButtonTitle:@"取消" otherButtonTitles:@"继续扫描", @"导入", nil];
		confirm.tag = MHSettingsAlertConfirmQR;
		[confirm show];
	}];
}

#pragma mark - 云端设置动作

- (void)openCitySearch
{
	UIViewController *vc = [(UIViewController *)[NSClassFromString(@"MHCitySearchViewController") alloc] init];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)chooseTTSRate
{
	NSArray *rates = @[@"-20%", @"-10%", @"+0%", @"+10%"];
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"早报语速"
		delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil
		otherButtonTitles:rates[0], rates[1], rates[2], rates[3], nil];
	sheet.tag = 900;
	[sheet showInView:self.view];
}

- (void)applyTTSRate:(NSString *)rate
{
	[MHDataStore shared].serverSettings.ttsRate = rate;
	NSDictionary *patch = @{@"briefing": @{@"tts_rate": rate}};
	__weak SettingsViewController *weakSelf = self;
	[[MHDataStore shared] patchSettings:patch completion:^(NSError *error) {
		SettingsViewController *ss = weakSelf;
		if (ss == nil)
			return;
		[ss.tableView reloadData];
		if (error != nil)
			MHLog(@"PATCH tts_rate 失败: %@", [MHAPI messageForError:error]);
	}];
}

- (void)openCloudFeeds
{
	UIViewController *vc = [(UIViewController *)[NSClassFromString(@"MHCloudFeedsViewController") alloc] init];
	[self.navigationController pushViewController:vc animated:YES];
}

#pragma mark - 自测可查（不依赖 cell 真的被渲染）

// 分组表在无窗口 / 未布局时不会真的调 cellForRowAtIndexPath:，
// 遍历 view 只会看到空表。所以给自测留两个直接查数据源的入口。
- (NSInteger)maintenanceRowCount
{
	return 4;   // 清理音频缓存 / 清理订阅缓存 / 连通性自检 / 重新生成今日早报
}

- (NSString *)maintenanceRowTitleAtIndex:(NSInteger)index
{
	switch (index) {
		case 0:  return @"清理音频缓存";
		case 1:  return @"清理订阅缓存";
		case 2:  return @"连通性自检";
		case 3:  return @"重新生成今日早报";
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
	if (actionSheet.tag == 900) {
		NSArray *rates = @[@"-20%", @"-10%", @"+0%", @"+10%"];
		if (buttonIndex >= 0 && buttonIndex < (NSInteger)[rates count])
			[self applyTTSRate:rates[buttonIndex]];
		return;
	}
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

		if (alertView.tag == 101) {
		if (buttonIndex == 0)
			return;
		NSFileManager *fm = [NSFileManager defaultManager];
		NSArray *names = [fm contentsOfDirectoryAtPath:MHFeedAudioCacheDirectory error:NULL];
		NSInteger removed = 0;
		for (NSString *name in names) {
			if ([fm removeItemAtPath:
				[MHFeedAudioCacheDirectory stringByAppendingPathComponent:name] error:NULL])
				removed++;
		}
		MHLog(@"设置页清空订阅缓存: %ld 个", (long)removed);
		[_tableView reloadData];
		UIAlertView *done = [[UIAlertView alloc] initWithTitle:@"已清理"
			message:[NSString stringWithFormat:@"删除 %ld 个订阅音频", (long)removed]
			delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
		[done show];
		return;
	}

	if (alertView.tag == 200) {
		if (buttonIndex == 0)
			return;

		NSString *value = [_inputField.text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if (_pendingAlert != 3 && [value length] == 0) {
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
		} else if (_pendingAlert == 1) {
			cfg.apiKey = value;
		} else if (_pendingAlert == 3) {
			cfg.adminApiKey = value;   // 允许留空 → 回退 apiKey
		}
		[cfg save];
		MHLog(@"设置已更新: baseURL=%@ apiKey=%@ adminKey=%@", cfg.baseURL,
			[cfg maskedAPIKey], [cfg maskedAdminKey]);
		[_tableView reloadData];

		// 配置变了，立刻重试一次连通性。
		[self runConnectivityCheck];
		return;
	}

	if (alertView.tag == MHSettingsAlertInvalidQR) {
		if (buttonIndex == 1)
			[self openQRScanner];
		return;
	}

	if (alertView.tag == MHSettingsAlertConfirmQR) {
		NSDictionary *parsed = _pendingQRConfig;
		_pendingQRConfig = nil;
		if (buttonIndex == 1) {
			[self openQRScanner];
			return;
		}
		if (buttonIndex != 2 || parsed == nil)
			return;

		MHConfig *cfg = [MHConfig shared];
		NSString *apiKey = parsed[@"apiKey"];
		if ([apiKey length] > 0)
			cfg.apiKey = apiKey;
		NSString *adminKey = parsed[@"adminApiKey"];
		if ([adminKey length] > 0)
			cfg.adminApiKey = adminKey;
		NSString *baseURL = parsed[@"baseURL"];
		if ([baseURL length] > 0 && [baseURL hasPrefix:@"https://"])
			cfg.baseURL = baseURL;
		[cfg save];
		MHLog(@"扫码导入配置成功: baseURL=%@ apiKey=%@ adminKey=%@",
			cfg.baseURL, [cfg maskedAPIKey], [cfg maskedAdminKey]);
		[_tableView reloadData];
		[MHToast show:@"API Key 已导入"];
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
		id upRaw = json[@"uptime_seconds"];
		if (![upRaw isKindOfClass:[NSNumber class]] && ![upRaw isKindOfClass:[NSString class]])
			upRaw = json[@"uptime_sec"];
		double uptimeSec = ([upRaw isKindOfClass:[NSNumber class]] || [upRaw isKindOfClass:[NSString class]])
			? [upRaw doubleValue] : 0.0;
		NSString *ver = [json[@"version"] isKindOfClass:[NSString class]] ? json[@"version"] : @"?";
		NSString *latest = [json[@"briefing_latest_date"] isKindOfClass:[NSString class]]
			? json[@"briefing_latest_date"] : @"—";
		UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"连接正常"
			message:[NSString stringWithFormat:
				@"服务版本 %@\n运行 %.0f 分钟\n最新早报 %@",
				ver, uptimeSec / 60.0, latest]
			delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
		[alert show];
	}];
}

@end

#pragma mark - 城市搜索页

@interface MHCitySearchViewController : UIViewController <UITableViewDataSource,
	UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) NSArray *cities;
// v1.0.1：400ms 防抖 + 请求序号防乱序
@property (nonatomic, copy) NSString *pendingQuery;
@end

@implementation MHCitySearchViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"天气城市";
	self.view.backgroundColor = MHColorPageDark;

	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;

	_field = [[UITextField alloc] initWithFrame:CGRectMake(12, 10, w - 24, 36)];
	_field.borderStyle = UITextBorderStyleRoundedRect;
	_field.placeholder = @"输入至少 2 个字，如 深圳 / 上海";
	_field.textColor = MHColorTextTitle;
	_field.backgroundColor = MHColorCardDark;
	_field.delegate = self;
	_field.returnKeyType = UIReturnKeySearch;
	_field.autocorrectionType = UITextAutocorrectionTypeNo;
	[_field addTarget:self action:@selector(textChanged:)
		forControlEvents:UIControlEventEditingChanged];
	[self.view addSubview:_field];

	_table = [[UITableView alloc] initWithFrame:CGRectMake(0, 54, w, h - 54)
		style:UITableViewStylePlain];
	_table.dataSource = self;
	_table.delegate = self;
	_table.rowHeight = 52;
	[MHStyle applyDarkThemeToTableView:_table grouped:NO];
	_table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_table];

	_hint = [[UILabel alloc] initWithFrame:CGRectMake(16, 64, w - 32, 44)];
	_hint.numberOfLines = 0;
	_hint.textAlignment = NSTextAlignmentCenter;
	_hint.font = [UIFont systemFontOfSize:13.5];
	_hint.textColor = MHColorTextMuted;
	_hint.backgroundColor = MHColorPageDark;
	_hint.opaque = YES;
	_hint.text = @"输入至少 2 个字，如 深圳 / 上海";
	[self.view addSubview:_hint];

	_cities = @[];
}

- (void)textChanged:(UITextField *)f
{
	NSString *q = [f.text stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];

	// 输入变化即取消尚未触发的延时请求（400ms 防抖）。
	[NSObject cancelPreviousPerformRequestsWithTarget:self
		selector:@selector(runPendingSearch) object:nil];

	if ([q length] < 2) {
		// 单字/空：直接给提示，不发请求（避免 0 条被误判为接口故障）。
		// 同时推进序号，让仍在飞的旧请求结果一律作废。
		[[MHDataStore shared] beginCitySearch];
		self.cities = @[];
		[self.table reloadData];
		self.hint.text = @"输入至少 2 个字，如 深圳 / 上海";
		self.hint.hidden = NO;
		return;
	}
	self.hint.hidden = YES;
	self.pendingQuery = q;
	[self performSelector:@selector(runPendingSearch) withObject:nil afterDelay:0.4];
}

- (void)runPendingSearch
{
	NSString *q = self.pendingQuery;
	if ([q length] < 2)
		return;
	// 每次真正发请求取一个递增序号；过期返回结果按序号丢弃。
	NSInteger token = [[MHDataStore shared] beginCitySearch];
	__weak MHCitySearchViewController *weakSelf = self;
	[[MHDataStore shared] searchCities:q completion:^(NSArray *cities, NSError *error) {
		MHCitySearchViewController *ss = weakSelf;
		if (ss == nil) return;
		if (![[MHDataStore shared] isCitySearchResultCurrent:token])
			return;   // 慢回的旧结果，丢弃
		ss.cities = cities ?: @[];
		[ss.table reloadData];
		ss.hint.text = [ss.cities count] > 0 ? @"" : @"未找到匹配城市，换个关键词试试";
		ss.hint.hidden = ([ss.cities count] > 0);
	}];
}

- (void)dealloc
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [_cities count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cid = @"MHCityCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];
	}
	MHCity *c = _cities[indexPath.row];
	cell.textLabel.text = [c displayLine];
	cell.accessoryType = UITableViewCellAccessoryNone;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.row < 0 || indexPath.row >= (NSInteger)[_cities count])
		return;
	MHCity *c = _cities[indexPath.row];
	NSDictionary *patch = @{@"weather": @{@"city": c.name ?: @""}};
	__weak MHCitySearchViewController *weakSelf = self;
	[[MHDataStore shared] patchSettings:patch completion:^(NSError *error) {
		MHCitySearchViewController *ss = weakSelf;
		if (ss == nil)
			return;
		if (error != nil) {
			UIAlertView *a = [[UIAlertView alloc] initWithTitle:@"设置失败"
				message:[MHAPI messageForError:error] delegate:nil
				cancelButtonTitle:@"好" otherButtonTitles:nil];
			[a show];
			return;
		}
		[MHToast show:@"天气城市已更新"];
		[ss.navigationController popViewControllerAnimated:YES];
	}];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField
{
	[textField resignFirstResponder];
	[self textChanged:textField];
	return YES;
}

@end

#pragma mark - 云端订阅源开关页

@interface MHCloudFeedsViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) NSArray *sources;
@end

@implementation MHCloudFeedsViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"云端订阅源";
	self.view.backgroundColor = MHColorPageDark;
	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;
	_table = [[UITableView alloc] initWithFrame:CGRectMake(0, 0, w, h) style:UITableViewStylePlain];
	_table.dataSource = self;
	_table.delegate = self;
	_table.rowHeight = 56;
	[MHStyle applyDarkThemeToTableView:_table grouped:NO];
	_table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_table];
	self.sources = [MHDataStore shared].feedSources ?: @[];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshList)
		name:MHFeedsDidUpdateNotification object:nil];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)refreshList
{
	self.sources = [MHDataStore shared].feedSources ?: @[];
	[_table reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [_sources count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cid = @"MHCloudFeedCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];
		UISwitch *sw = [[UISwitch alloc] init];
		[sw sizeToFit];
		[sw addTarget:self action:@selector(toggleSource:) forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = sw;
	}
	MHFeedSource *s = _sources[indexPath.row];
	NSArray *disabled = [MHDataStore shared].serverSettings.disabledSources ?: @[];
	cell.textLabel.text = s.name;
	UISwitch *sw = [cell.accessoryView isKindOfClass:[UISwitch class]]
		? (UISwitch *)cell.accessoryView : nil;
	if (sw != nil) {
		[sw setOn:![disabled containsObject:s.sourceId] animated:NO];
		sw.tag = indexPath.row;
	}
	return cell;
}

- (void)toggleSource:(UISwitch *)sw
{
	if (sw.tag < 0 || sw.tag >= (NSInteger)[_sources count])
		return;
	MHFeedSource *s = _sources[sw.tag];
	NSMutableArray *m = [[MHDataStore shared].serverSettings.disabledSources mutableCopy];
	if (m == nil)
		m = [NSMutableArray array];
	if (sw.isOn) {
		[m removeObject:s.sourceId];
	} else if (![m containsObject:s.sourceId]) {
		[m addObject:s.sourceId];
	}
	[MHDataStore shared].serverSettings.disabledSources = m;
	NSDictionary *patch = @{@"feeds": @{@"disabled_sources": m}};
	[[MHDataStore shared] patchSettings:patch completion:^(NSError *error) {
		if (error != nil)
			MHLog(@"PATCH disabled_sources 失败: %@", [MHAPI messageForError:error]);
	}];
}

@end
