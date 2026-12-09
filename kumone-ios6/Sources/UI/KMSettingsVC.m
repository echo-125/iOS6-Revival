#import "KMSettingsVC.h"

#import "KMAlarmManager.h"
#import "KMAlarmSettingsVC.h"
#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#import "KMLocalMusicService.h"
#import "KMPlayerManager.h"
#import "KMQRLoginVC.h"
#import "KMSessionStore.h"
#import "KMToast.h"
#import "KMUITheme.h"

static const NSInteger kKMSectionAccount = 0;
static const NSInteger kKMSectionPlayback = 1;
static const NSInteger kKMSectionMaintenance = 2;
static const NSInteger kKMSectionCount = 3;

static const NSInteger kKMRowAccountStatus = 0;
static const NSInteger kKMRowAccountLogin = 1;
static const NSInteger kKMRowAccountLogout = 2;
static const NSInteger kKMRowAccountCount = 3;

static const NSInteger kKMRowPlaybackQuality = 0;
static const NSInteger kKMRowPlaybackTranslation = 1;
static const NSInteger kKMRowPlaybackScanLocal = 2;
static const NSInteger kKMRowPlaybackAlarm = 3;
static const NSInteger kKMRowPlaybackCount = 4;

static const NSInteger kKMRowMaintTest = 0;
static const NSInteger kKMRowMaintClearImg = 1;
static const NSInteger kKMRowMaintClearQueue = 2;
static const NSInteger kKMRowMaintClearDisk = 3;
static const NSInteger kKMRowMaintRSS = 4;
static const NSInteger kKMRowMaintImgCost = 5;
static const NSInteger kKMRowMaintVersion = 6;
static const NSInteger kKMRowMaintCount = 7;

@interface KMSettingsVC () <UIAlertViewDelegate>
@property (nonatomic, assign) BOOL loggedIn;
@property (nonatomic, assign) BOOL sessionExpired;
@property (nonatomic, copy) NSString *uid;
@property (nonatomic, copy) NSString *nickname;
@property (nonatomic, copy) NSString *connectionStatus;
@property (nonatomic, assign) BOOL testing;
@property (nonatomic, assign) BOOL scanningLocal;
@property (nonatomic, strong) UISegmentedControl *qualityControl;
@property (nonatomic, strong) UISwitch *translationSwitch;
@end

@implementation KMSettingsVC

- (instancetype)initWithStyle:(UITableViewStyle)style {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self) {
		self.title = @"设置";
		_loggedIn = [[KMSessionStore shared] loggedIn];
		_uid = [[KMSessionStore shared] uid];
		_nickname = [[KMSessionStore shared] nickname];
		_connectionStatus = @"未测试";
		_testing = NO;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.emptyMessage = @"";

	self.qualityControl = [[UISegmentedControl alloc] initWithItems:@[@"标准 128k", @"最低 省流"]];
	self.qualityControl.frame = CGRectMake(0.0, 0.0, 160.0, 28.0);
	self.qualityControl.segmentedControlStyle = UISegmentedControlStyleBar;
	self.qualityControl.opaque = YES;
	self.qualityControl.backgroundColor = [UIColor whiteColor];
	[self.qualityControl addTarget:self
							action:@selector(qualityChanged:)
				  forControlEvents:UIControlEventValueChanged];

	self.translationSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
	self.translationSwitch.opaque = YES;
	self.translationSwitch.backgroundColor = [UIColor whiteColor];
	[self.translationSwitch addTarget:self
							   action:@selector(translationSwitchChanged:)
					 forControlEvents:UIControlEventValueChanged];

	[self syncControlsFromDefaults];
	[self refresh];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleAlarmSettingsChange:)
												 name:kKMAlarmSettingsDidChangeNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleSessionExpireChange:)
												 name:kKMSessionDidExpireNotification
											   object:nil];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)handleAlarmSettingsChange:(NSNotification *)notification {
	(void)notification;
	[self.tableView reloadData];
}

- (void)handleSessionExpireChange:(NSNotification *)notification {
	(void)notification;
	[self refresh];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self syncControlsFromDefaults];
	[self refresh];
}

- (void)syncControlsFromDefaults {
	KMAPIClient *client = [KMAPIClient sharedClient];
	self.qualityControl.selectedSegmentIndex = (client.audioQuality == KMAudioQualityLowest) ? 1 : 0;
	self.translationSwitch.on = client.showLyricTranslation;
}

#pragma mark - State

- (void)refresh {
	KMSessionStore *store = [KMSessionStore shared];
	self.loggedIn = store.loggedIn;
	self.sessionExpired = store.sessionExpired;
	self.uid = store.uid;
	self.nickname = store.nickname;
	[self.tableView reloadData];
	[self updateEmptyState];
}

- (void)testConnection {
	if (self.testing) {
		return;
	}
	self.testing = YES;
	self.connectionStatus = @"测试中…";
	[self.tableView reloadData];

	__weak KMSettingsVC *weakSelf = self;
	[[KMAPIClient sharedClient] checkHealth:^(BOOL ok, BOOL loggedIn, NSString *uid, NSError *error) {
		KMSettingsVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		strongSelf.testing = NO;
		if (error != nil) {
			strongSelf.connectionStatus = (error.code == 301)
				? @"登录已过期"
				: [NSString stringWithFormat:@"连接失败：%@", [error localizedDescription]];
		} else {
			strongSelf.connectionStatus = ok ? @"直连正常" : @"接口异常";
		}
		KMSessionStore *store = [KMSessionStore shared];
		strongSelf.loggedIn = loggedIn;
		strongSelf.sessionExpired = store.sessionExpired;
		strongSelf.uid = uid ?: @"";
		strongSelf.nickname = store.nickname;
		[[KMDiagnostics shared] log:@"settings: direct test -> %@", strongSelf.connectionStatus];
		[strongSelf.tableView reloadData];
	}];
}

#pragma mark - Control handlers

- (void)qualityChanged:(UISegmentedControl *)sender {
	KMAudioQuality q = (sender.selectedSegmentIndex == 1)
		? KMAudioQualityLowest : KMAudioQualityStandard;
	[[KMAPIClient sharedClient] setAudioQuality:q];
	[[KMDiagnostics shared] log:@"settings: audioQuality -> %ld", (long)q];
	[KMToast showMessage:(q == KMAudioQualityLowest ? @"已切换为最低省流音质" : @"已切换为标准 128k 音质")];
}

- (void)translationSwitchChanged:(UISwitch *)sender {
	[[KMAPIClient sharedClient] setShowLyricTranslation:sender.on];
	[[KMDiagnostics shared] log:@"settings: showLyricTranslation -> %d", sender.on ? 1 : 0];
	[KMToast showMessage:(sender.on ? @"已开启歌词译文" : @"已关闭歌词译文")];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return kKMSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	switch (section) {
		case kKMSectionAccount: return kKMRowAccountCount;
		case kKMSectionPlayback: return kKMRowPlaybackCount;
		case kKMSectionMaintenance: return kKMRowMaintCount;
		default: return 0;
	}
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	switch (section) {
		case kKMSectionAccount: return @"账号（独立直连）";
		case kKMSectionPlayback: return @"播放与歌词";
		case kKMSectionMaintenance: return @"维护与诊断";
		default: return nil;
	}
}

- (UITableViewCell *)plainCellForTableView:(UITableView *)tableView {
	static NSString *identifier = @"KMSettingsCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
									  reuseIdentifier:identifier];
		cell.opaque = YES;
		cell.backgroundColor = [UIColor whiteColor];
		cell.contentView.opaque = YES;
		cell.contentView.backgroundColor = [UIColor whiteColor];
		cell.selectionStyle = UITableViewCellSelectionStyleBlue;
		cell.textLabel.font = [UIFont systemFontOfSize:14.0];
		cell.textLabel.textColor = KMColorText();
		cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
		cell.detailTextLabel.textColor = KMColorSubText();
		cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingMiddle;
	}
	cell.textLabel.text = nil;
	cell.textLabel.textColor = KMColorText();
	cell.detailTextLabel.text = nil;
	cell.detailTextLabel.textColor = KMColorSubText();
	cell.accessoryType = UITableViewCellAccessoryNone;
	cell.accessoryView = nil;
	cell.selectionStyle = UITableViewCellSelectionStyleBlue;
	return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	UITableViewCell *cell = [self plainCellForTableView:tableView];
	NSInteger row = indexPath.row;

	if (indexPath.section == kKMSectionAccount) {
		if (row == kKMRowAccountStatus) {
			cell.textLabel.text = @"登录状态";
			if (self.loggedIn && self.sessionExpired) {
				cell.detailTextLabel.text = @"登录已过期（点此重新扫码）";
				cell.detailTextLabel.textColor = KMColorHeart();
				cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
				cell.selectionStyle = UITableViewCellSelectionStyleBlue;
			} else if (self.loggedIn) {
				cell.selectionStyle = UITableViewCellSelectionStyleNone;
				cell.detailTextLabel.text = ([self.nickname length] > 0)
					? [NSString stringWithFormat:@"%@ (%@)", self.nickname, self.uid]
					: [NSString stringWithFormat:@"uid %@", self.uid];
			} else {
				cell.selectionStyle = UITableViewCellSelectionStyleNone;
				cell.detailTextLabel.text = @"未登录";
			}
		} else if (row == kKMRowAccountLogin) {
			cell.textLabel.text = @"扫码登录";
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		} else {
			cell.textLabel.text = @"退出登录";
			cell.textLabel.textColor = self.loggedIn ? KMColorHeart() : KMColorSubText();
			if (!self.loggedIn) {
				cell.selectionStyle = UITableViewCellSelectionStyleNone;
			}
		}
	} else if (indexPath.section == kKMSectionPlayback) {
		if (row == kKMRowPlaybackQuality) {
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
			cell.textLabel.text = @"音质档位";
			cell.accessoryView = self.qualityControl;
		} else if (row == kKMRowPlaybackTranslation) {
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
			cell.textLabel.text = @"显示歌词译文";
			cell.accessoryView = self.translationSwitch;
		} else if (row == kKMRowPlaybackScanLocal) {
			cell.textLabel.text = @"扫描本地音乐";
			KMLocalMusicService *lms = [KMLocalMusicService shared];
			if (self.scanningLocal) {
				cell.selectionStyle = UITableViewCellSelectionStyleNone;
				cell.detailTextLabel.text = @"扫描中…";
			} else if ([lms hasLocalMusicCache]) {
				cell.detailTextLabel.text = [NSString stringWithFormat:@"已缓存 %lu 首",
					(unsigned long)[lms cachedLocalTrackCount]];
			} else {
				cell.detailTextLabel.text = @"未扫描";
			}
		} else {
			cell.textLabel.text = @"音乐闹钟";
			cell.detailTextLabel.text = [[KMAlarmManager shared] summaryText];
			cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
		}
	} else {
		if (row == kKMRowMaintTest) {
			cell.textLabel.text = @"网络直连自检";
			cell.detailTextLabel.text = self.connectionStatus;
		} else if (row == kKMRowMaintClearImg) {
			cell.textLabel.text = @"清理图片内存缓存";
		} else if (row == kKMRowMaintClearQueue) {
			cell.textLabel.text = @"清空上次播放队列记录";
		} else if (row == kKMRowMaintClearDisk) {
			cell.textLabel.text = @"清理本地磁盘缓存";
		} else if (row == kKMRowMaintRSS) {
			cell.textLabel.text = @"进程内存 (RSS)";
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
			cell.detailTextLabel.text =
				[NSString stringWithFormat:@"%.2f MB", [[KMDiagnostics shared] residentMegabytes]];
		} else if (row == kKMRowMaintImgCost) {
			cell.textLabel.text = @"图片缓存";
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
			NSUInteger cost = [[KMImageLoader shared] currentCost];
			cell.detailTextLabel.text =
				[NSString stringWithFormat:@"%.2f MB / 8.00 MB",
				 (double)cost / (1024.0 * 1024.0)];
		} else if (row == kKMRowMaintVersion) {
			cell.textLabel.text = @"应用版本";
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
			NSString *ver = [[[NSBundle mainBundle] infoDictionary] objectForKey:@"CFBundleShortVersionString"];
			cell.detailTextLabel.text = [NSString stringWithFormat:@"v%@", ([ver length] > 0) ? ver : @"1.3.1"];
		}
	}
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	NSInteger row = indexPath.row;

	if (indexPath.section == kKMSectionAccount) {
		if ((row == kKMRowAccountStatus && self.loggedIn && self.sessionExpired) ||
			row == kKMRowAccountLogin) {
			KMQRLoginVC *controller = [[KMQRLoginVC alloc] init];
			__weak KMSettingsVC *weakSelf = self;
			controller.loginCompletion = ^{
				[weakSelf refresh];
			};
			[self.navigationController pushViewController:controller animated:YES];
		} else if (row == kKMRowAccountLogout) {
			[self confirmLogout];
		}
	} else if (indexPath.section == kKMSectionPlayback) {
		if (row == kKMRowPlaybackScanLocal) {
			[self scanLocalMusic];
		} else if (row == kKMRowPlaybackAlarm) {
			KMAlarmSettingsVC *alarmVC = [[KMAlarmSettingsVC alloc] initWithStyle:UITableViewStyleGrouped];
			[self.navigationController pushViewController:alarmVC animated:YES];
		}
	} else if (indexPath.section == kKMSectionMaintenance) {
		if (row == kKMRowMaintTest) {
			[self testConnection];
		} else if (row == kKMRowMaintClearImg) {
			[[KMImageLoader shared] clearMemoryCache];
			[[KMDiagnostics shared] log:@"settings: image cache cleared by user"];
			[self.tableView reloadData];
			[KMToast showMessage:@"图片缓存已清理"];
		} else if (row == kKMRowMaintClearQueue) {
			[[KMPlayerManager shared] clearSavedQueue];
			[KMToast showMessage:@"已清空播放队列记录"];
		} else if (row == kKMRowMaintClearDisk) {
			[[KMAPIClient sharedClient] clearPlaylistsCache];
			[[KMAPIClient sharedClient] clearCloudCache];
			[[KMLocalMusicService shared] clearLocalMusicCache];
			[[KMLocalMusicService shared] clearLocalLyricsCache];
			[[KMDiagnostics shared] log:@"settings: local disk caches cleared (session preserved)"];
			[self.tableView reloadData];
			[KMToast showMessage:@"本地缓存已清理"];
		} else {
			[self.tableView reloadData];
		}
	}
}

#pragma mark - Actions

- (void)scanLocalMusic {
	if (self.scanningLocal) {
		return;
	}
	self.scanningLocal = YES;
	[self.tableView reloadData];
	__weak KMSettingsVC *weakSelf = self;
	[[KMLocalMusicService shared] scanAndCacheLocalTracksWithCompletion:^(NSArray *tracks, NSError *error) {
		(void)error;
		KMSettingsVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		strongSelf.scanningLocal = NO;
		[strongSelf.tableView reloadData];
		[KMToast showMessage:[NSString stringWithFormat:@"已扫描并缓存 %lu 首本地歌曲",
			(unsigned long)[tracks count]]];
	}];
}

- (void)confirmLogout {
	if (!self.loggedIn) {
		return;
	}
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"退出登录"
													message:@"退出后歌单与完整音源将不可用，确定退出？"
												   delegate:self
										  cancelButtonTitle:@"取消"
										  otherButtonTitles:@"退出", nil];
	[alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
	if (buttonIndex == 0) {
		return;
	}
	__weak KMSettingsVC *weakSelf = self;
	[[KMAPIClient sharedClient] logout:^(NSError *error) {
		KMSettingsVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		if (error != nil) {
			[[KMDiagnostics shared] log:@"settings: logout failed %@", [error localizedDescription]];
		}
		strongSelf.loggedIn = NO;
		strongSelf.uid = @"";
		strongSelf.nickname = @"";
		[strongSelf.tableView reloadData];
		[KMToast showMessage:@"已退出登录"];
	}];
}

@end
