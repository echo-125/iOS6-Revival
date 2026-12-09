#import "SettingsViewController.h"
#import "Settings.h"
#import "HomeCityPickerController.h"

@interface SettingsViewController () <UIActionSheetDelegate>
@end

@implementation SettingsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"设置";

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemDone
		                     target:self
		                     action:@selector(close)];

	// 允许重排模块顺序
	self.tableView.editing = NO;
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemEdit
		                     target:self
		                     action:@selector(toggleEditing)];
}

- (void)close {
	self.tableView.editing = NO;
	[[Settings shared] save];
	if (self.onClose) self.onClose();
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)toggleEditing {
	BOOL now = !self.tableView.editing;
	[self.tableView setEditing:now animated:YES];
	// 进入编辑态时按钮显示"完成"，退出时显示"编辑"
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:(now ? UIBarButtonSystemItemDone : UIBarButtonSystemItemEdit)
		                     target:self
		                     action:@selector(toggleEditing)];
}

// 供外部（didSelectRow）复用一个更新按钮的方法，避免两处逻辑不一致
- (void)enterEditingMode {
	if (self.tableView.editing) return;
	[self.tableView setEditing:YES animated:YES];
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemDone
		                     target:self
		                     action:@selector(toggleEditing)];
}

#pragma mark - 分区结构

// 0: 数据源  1: 单位  2: 首页定位  3: 模块顺序  4: 隐藏模块  5: 刷新
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return 6;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	switch (section) {
		case 0: return @"数据源";
		case 1: return @"单位";
		case 2: return @"首页";
		case 3: return @"模块顺序";
		case 4: return @"显示的模块";
		case 5: return @"刷新";
	}
	return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	if (section == 0) {
		return @"自动：优先 Open-Meteo（数据更全），失败时降级到中国天气网。"
		        "\n注意：iOS 6 不支持 TLS 1.2，只能用 HTTP 源。";
	}
	if (section == 3) {
		return @"点左上角「编辑」后，拖动右侧三横线手柄调整顺序；完成后点「完成」保存。";
	}
	return nil;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	Settings *s = [Settings shared];
	switch (section) {
		case 0: return 6;                       // 自动 + 5 个具体数据源
		case 1: return 2;                       // 摄氏/华氏
		case 2: return 2;                       // 定位开关 + 手动指定首页城市
		case 3: return (NSInteger)[s.moduleOrder count];
		case 4: return (NSInteger)[[Settings allModuleIdentifiers] count];
		case 5: return 1;                       // 刷新间隔
	}
	return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"SettingsCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
		                               reuseIdentifier:ident];
	}
	cell.accessoryType = UITableViewCellAccessoryNone;
	cell.selectionStyle = UITableViewCellSelectionStyleBlue;
	cell.textLabel.textColor = [UIColor blackColor];

	Settings *s = [Settings shared];

	switch (indexPath.section) {
		case 0: {
			NSArray *names = @[
				@"自动（主源失败用备源）",
				@"Open-Meteo（HTTPS 主源）",
				@"中国天气网（HTTPS 备源）",
				@"MET Norway（HTTPS 全球）",
				@"wttr.in（HTTPS 全球）",
				@"美国国家气象局（仅美国）"
			];
			NSInteger i = indexPath.row;
			cell.textLabel.text = [names objectAtIndex:i];
			cell.accessoryType = (s.dataSource == i)
				? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
			break;
		}
		case 1: {
			NSArray *names = @[@"摄氏度 ℃", @"华氏度 ℉"];
			cell.textLabel.text = [names objectAtIndex:indexPath.row];
			cell.accessoryType = (s.temperatureUnit == indexPath.row)
				? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
			break;
		}
		case 2: {
			if (indexPath.row == 0) {
				cell.textLabel.text = @"首页显示当前定位";
				cell.detailTextLabel.text = s.showCurrentLocationFirst ? @"开" : @"关";
			} else {
				cell.textLabel.text = @"首页城市";
				if (s.useManualHomeCity && [s.manualHomeCityName length] > 0) {
					cell.detailTextLabel.text = s.manualHomeCityName;
				} else {
					cell.detailTextLabel.text = @"自动定位";
				}
				cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
			}
			cell.selectionStyle = UITableViewCellSelectionStyleBlue;
			break;
		}
		case 3: {
			NSString *mod = [s.moduleOrder objectAtIndex:indexPath.row];
			cell.textLabel.text = [Settings displayNameForModule:mod];
			cell.detailTextLabel.text = [s isModuleHidden:mod] ? @"已隐藏" : nil;
			cell.textLabel.textColor = [s isModuleHidden:mod]
				? [UIColor grayColor] : [UIColor blackColor];
			cell.showsReorderControl = YES;
			break;
		}
		case 4: {
			NSArray *all = [Settings allModuleIdentifiers];
			NSString *mod = [all objectAtIndex:indexPath.row];
			cell.textLabel.text = [Settings displayNameForModule:mod];
			// 用对勾表示"显示中"
			cell.accessoryType = [s isModuleHidden:mod]
				? UITableViewCellAccessoryNone : UITableViewCellAccessoryCheckmark;
			cell.detailTextLabel.text = nil;
			break;
		}
		case 5: {
			cell.textLabel.text = @"自动刷新间隔";
			NSInteger m = s.autoRefreshMinutes;
			cell.detailTextLabel.text = (m <= 0) ? @"关闭"
				: [NSString stringWithFormat:@"%ld 分钟", (long)m];
			break;
		}
	}

	return cell;
}

#pragma mark - 选择

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	Settings *s = [Settings shared];

	// 模块顺序分区：点行进入编辑态（此时才显示拖动手柄）
	if (indexPath.section == 3) {
		if (!tableView.editing) {
			[self enterEditingMode];
			return;
		}
	}

	switch (indexPath.section) {
		case 0:
			s.dataSource = (DataSourcePreference)indexPath.row;
			break;
		case 1:
			s.temperatureUnit = (TemperatureUnit)indexPath.row;
			break;
		case 2:
			if (indexPath.row == 0) {
				s.showCurrentLocationFirst = !s.showCurrentLocationFirst;
			} else {
				// 手动指定首页城市：进城市选择页
				[self showHomeCityPicker];
				return;   // 选择页会自己处理刷新
			}
			break;
		case 3:
		case 4: {
			// 切换该模块显示/隐藏
			NSString *mod = (indexPath.section == 3)
				? [s.moduleOrder objectAtIndex:indexPath.row]
				: [[Settings allModuleIdentifiers] objectAtIndex:indexPath.row];
			[s setModule:mod hidden:![s isModuleHidden:mod]];
			break;
		}
		case 5: {
			// 刷新间隔：用 ActionSheet 选（iOS 6 没有 Picker in cell 的简洁做法）
			UIActionSheet *sheet = [[UIActionSheet alloc]
				initWithTitle:@"自动刷新间隔"
				     delegate:self
		    cancelButtonTitle:@"取消"
		       destructiveButtonTitle:nil
		            otherButtonTitles:@"关闭", @"15 分钟", @"30 分钟", @"1 小时", @"2 小时", nil];
			[sheet showInView:self.view];
			break;
		}
	}

	[tableView reloadData];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
	NSArray *mins = @[@0, @15, @30, @60, @120];
	if (buttonIndex >= 0 && buttonIndex < (NSInteger)[mins count]) {
		[Settings shared].autoRefreshMinutes = [[mins objectAtIndex:buttonIndex] integerValue];
		[self.tableView reloadData];
	}
}

#pragma mark - 重排与编辑

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
	return (indexPath.section == 3);
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return (indexPath.section == 3);
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView
           editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	// 模块顺序分区只允许移动，不允许删除
	if (indexPath.section == 3) return UITableViewCellEditingStyleNone;
	return UITableViewCellEditingStyleNone;
}

- (NSIndexPath *)tableView:(UITableView *)tableView
targetIndexPathForMoveFromRowAtIndexPath:(NSIndexPath *)sourceIndexPath
       toProposedIndexPath:(NSIndexPath *)proposedDestinationIndexPath {
	// 限制只能在本分区内移动
	if (proposedDestinationIndexPath.section != sourceIndexPath.section) {
		return sourceIndexPath;
	}
	return proposedDestinationIndexPath;
}

- (void)tableView:(UITableView *)tableView
 moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath
        toIndexPath:(NSIndexPath *)destinationIndexPath {
	[[Settings shared] moveModuleFrom:sourceIndexPath.row to:destinationIndexPath.row];
}

#pragma mark - 首页城市选择

- (void)showHomeCityPicker {
	HomeCityPickerController *vc = [[HomeCityPickerController alloc]
		initWithStyle:UITableViewStyleGrouped];
	__weak SettingsViewController *weakSelf = self;
	vc.onPicked = ^{
		// 选完刷新设置页，让「首页城市」那一行显示新值
		[weakSelf.tableView reloadData];
	};
	[self.navigationController pushViewController:vc animated:YES];
}

@end
