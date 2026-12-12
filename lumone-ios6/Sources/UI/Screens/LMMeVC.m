#import "LMMeVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMIconFactory.h"
#import "LMImageLoader.h"
#import "LMLyricService.h"
#import "LMAlarmManager.h"
#import "LMSessionStore.h"
#import "LMStoragePaths.h"
#import "LMLibraryService.h"
#import "LMLocalMusicService.h"
#import "LMNetEaseProvider.h"
#import "LMNetworkClient.h"
#import "LMAudioProxy.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import "LMQRLoginVC.h"
#import "LMSourceManagerVC.h"
#import "LMAlarmSettingsVC.h"

enum {
	LMTagMeProfile = 5400,
	LMTagMeInitial = 5401,
	LMTagMeName = 5402,
	LMTagMeStatus = 5403,
	LMTagMeSectionTitle = 5410,
};

@interface LMMeCell : UITableViewCell
@property (nonatomic, strong) UIImageView *cardBackground;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, strong) UIView *separator;
- (void)configureTitle:(NSString *)title detail:(NSString *)detail icon:(LMIcon)icon
	position:(LMGroupCardPosition)position showsChevron:(BOOL)showsChevron;
@end

@implementation LMMeCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = LMColorBase();
		self.contentView.backgroundColor = LMColorBase();
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.accessoryType = UITableViewCellAccessoryNone;

		_cardBackground = [[UIImageView alloc] initWithFrame:CGRectMake(12, 0, 296, 48)];
		_cardBackground.tag = 11;
		_cardBackground.opaque = YES;
		[self.contentView addSubview:_cardBackground];

		_iconView = [[UIImageView alloc] initWithFrame:CGRectMake(28, 15, 18, 18)];
		_iconView.tag = 12;
		_iconView.backgroundColor = LMColorSurface();
		_iconView.opaque = YES;
		[self.contentView addSubview:_iconView];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(58, 14, 140, 20)];
		_titleLabel.tag = 14;
		_titleLabel.backgroundColor = LMColorSurface();
		_titleLabel.opaque = YES;
		_titleLabel.font = LMFontBody();
		_titleLabel.textColor = LMColorTextPrimary();
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_titleLabel];

		_detailLabel = [[UILabel alloc] initWithFrame:CGRectMake(206, 16, 72, 18)];
		_detailLabel.tag = 15;
		_detailLabel.backgroundColor = LMColorSurface();
		_detailLabel.opaque = YES;
		_detailLabel.font = LMFontCaption();
		_detailLabel.textColor = LMColorTextMuted();
		_detailLabel.textAlignment = NSTextAlignmentRight;
		_detailLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_detailLabel];

		_chevronView = [[UIImageView alloc] initWithFrame:CGRectMake(288, 17, 12, 14)];
		_chevronView.tag = 13;
		_chevronView.image = LMImageChevron(14);
		_chevronView.backgroundColor = LMColorSurface();
		_chevronView.opaque = YES;
		[self.contentView addSubview:_chevronView];

		_separator = LMSeparatorLine(242.0, LMColorLine());
		_separator.frame = CGRectMake(58, 48.0 - _separator.frame.size.height,
			242.0, _separator.frame.size.height);
		[self.contentView addSubview:_separator];
	}
	return self;
}

- (void)configureTitle:(NSString *)title detail:(NSString *)detail icon:(LMIcon)icon
	position:(LMGroupCardPosition)position showsChevron:(BOOL)showsChevron {
	_cardBackground.image = LMImageGroupCard(position);
	_iconView.image = [LMIconFactory icon:icon color:LMColorTextSecondary() size:18];
	_titleLabel.text = title ?: @"";
	_detailLabel.text = detail ?: @"";
	_chevronView.hidden = !showsChevron;
	_separator.hidden = (position == LMGroupCardBottom);
}

@end

@interface LMMeVC ()
@property (nonatomic, strong) NSArray *sections;
@property (nonatomic, strong) UILabel *profileName;
@property (nonatomic, strong) UILabel *profileStatus;
@property (nonatomic, strong) UILabel *profileInitial;
@property (nonatomic, strong) UIImageView *profileAvatarView;
@property (nonatomic, strong) LMImageRequest *avatarRequest;
@property (nonatomic, copy) NSString *loadedAvatarUrl;
@property (nonatomic, strong) UIImageView *profileDot;
@end

static NSString *LMInitialFromNickname(NSString *nickname) {
	if ([nickname length] == 0) return @"L";
	for (NSUInteger i = 0; i < [nickname length]; i++) {
		unichar c = [nickname characterAtIndex:i];
		NSString *one = [nickname substringWithRange:NSMakeRange(i, 1)];
		if ([[NSCharacterSet alphanumericCharacterSet] characterIsMember:c]) {
			return [one uppercaseString];
		}
		// CJK / Kana / Hangul: keep the character as-is.
		if ((c >= 0x3400 && c <= 0x4DBF) || (c >= 0x4E00 && c <= 0x9FFF) ||
			(c >= 0x3040 && c <= 0x30FF) || (c >= 0xAC00 && c <= 0xD7AF)) {
			return one;
		}
	}
	return @"L";
}

@implementation LMMeVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"我的";
	self.sections = @[
		@[@"source", @"alarm"],
		@[@"quality", @"cache"],
		@[@"about", @"diag"],
	];
	[self buildProfileHeader];
	UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 20.0)];
	footer.backgroundColor = LMColorBase();
	footer.opaque = YES;
	self.tableView.tableFooterView = footer;
}

- (void)buildProfileHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 84)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;
	header.tag = LMTagMeProfile;
	header.userInteractionEnabled = YES;
	[header addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
		action:@selector(openAccount)]];

	UIImageView *card = [[UIImageView alloc] initWithFrame:CGRectMake(12, 12, 296, 68)];
	card.image = LMImageCard(10.0);
	card.opaque = YES;
	[header addSubview:card];

	UIImageView *badge = [[UIImageView alloc] initWithFrame:CGRectMake(26, 24, 44, 44)];
	badge.image = LMImageCircleOnCanvas(44.0, LMColorAccentSurface(),
		LMColorAccentTranslation(), LMColorSurface());
	badge.opaque = YES;
	[header addSubview:badge];

	self.profileInitial = [[UILabel alloc] initWithFrame:CGRectMake(36, 32, 24, 24)];
	self.profileInitial.tag = LMTagMeInitial;
	self.profileInitial.backgroundColor = LMColorAccentSurface();
	self.profileInitial.opaque = YES;
	self.profileInitial.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:19.0];
	self.profileInitial.textColor = LMColorAccent();
	self.profileInitial.textAlignment = NSTextAlignmentCenter;
	self.profileInitial.text = @"L";
	[header addSubview:self.profileInitial];

	self.profileAvatarView = [[UIImageView alloc] initWithFrame:CGRectMake(26, 24, 44, 44)];
	self.profileAvatarView.backgroundColor = LMColorSurface();
	self.profileAvatarView.opaque = YES;
	self.profileAvatarView.contentMode = UIViewContentModeScaleAspectFill;
	self.profileAvatarView.hidden = YES;
	[header addSubview:self.profileAvatarView];

	self.profileName = [[UILabel alloc] initWithFrame:CGRectMake(82, 24, 196, 22)];
	self.profileName.tag = LMTagMeName;
	self.profileName.backgroundColor = LMColorSurface();
	self.profileName.opaque = YES;
	self.profileName.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:17.0];
	self.profileName.textColor = LMColorTextPrimary();
	self.profileName.lineBreakMode = NSLineBreakByTruncatingTail;
	[header addSubview:self.profileName];

	self.profileDot = [[UIImageView alloc] initWithFrame:CGRectMake(82, 51, 6, 6)];
	self.profileDot.image = LMImageDot(6.0, LMColorSuccess());
	[header addSubview:self.profileDot];

	self.profileStatus = [[UILabel alloc] initWithFrame:CGRectMake(92, 45, 186, 16)];
	self.profileStatus.tag = LMTagMeStatus;
	self.profileStatus.backgroundColor = LMColorSurface();
	self.profileStatus.opaque = YES;
	self.profileStatus.font = LMFontSub();
	self.profileStatus.textColor = LMColorTextSecondary();
	[header addSubview:self.profileStatus];

	UIImageView *chevron = [[UIImageView alloc] initWithFrame:CGRectMake(286, 39, 12, 14)];
	chevron.image = LMImageChevron(14);
	chevron.backgroundColor = LMColorSurface();
	chevron.opaque = YES;
	[header addSubview:chevron];

	self.tableView.tableHeaderView = header;
	[self refreshProfile];
}

- (void)refreshProfile {
	LMSessionStore *store = [LMSessionStore shared];
	BOOL loggedIn = [store loggedIn];
	NSString *nick = [store nickname];
	if ([nick length] == 0) nick = loggedIn ? @"网易云用户" : @"点击扫码登录";
	self.profileName.text = nick;
	NSString *initial = LMInitialFromNickname(nick);
	self.profileInitial.text = initial;
	CGSize initialSize = [initial sizeWithFont:self.profileInitial.font];
	CGFloat initialW = MAX(20.0, initialSize.width + 4.0);
	if (initialW > 30.0) initialW = 30.0;
	CGFloat initialH = 24.0;
	self.profileInitial.frame = CGRectMake(26.0 + (44.0 - initialW) / 2.0,
		24.0 + (44.0 - initialH) / 2.0, initialW, initialH);
	self.profileStatus.text = loggedIn ? @"已登录 · 网易云" : @"登录态已过期，点击扫码";
	self.profileStatus.textColor = loggedIn ? LMColorTextSecondary() : LMColorDanger();
	self.profileDot.image = LMImageDot(6.0,
		loggedIn ? LMColorSuccess() : LMColorDanger());

	NSString *avatarUrl = loggedIn ? [store avatarUrl] : @"";
	if (!loggedIn || [avatarUrl length] == 0) {
		[self.avatarRequest cancel];
		self.avatarRequest = nil;
		self.loadedAvatarUrl = nil;
		self.profileAvatarView.hidden = YES;
		self.profileAvatarView.image = nil;
		return;
	}
	if ([avatarUrl isEqualToString:self.loadedAvatarUrl] && self.profileAvatarView.image != nil) {
		self.profileAvatarView.hidden = NO;
		return;
	}
	NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:avatarUrl size:140];
	if (url == nil) {
		self.profileAvatarView.hidden = YES;
		return;
	}
	[self.avatarRequest cancel];
	self.loadedAvatarUrl = avatarUrl;
	__weak LMMeVC *weakSelf = self;
	self.avatarRequest = [[LMImageLoader shared] loadImageWithURL:url
		side:44.0 radius:22.0 canvas:LMColorSurface() borderColor:LMColorAccentTranslation()
		completion:^(UIImage *image) {
			LMMeVC *self_ = weakSelf;
			if (self_ == nil) return;
			if (image != nil && [[LMSessionStore shared] loggedIn]) {
				self_.profileAvatarView.image = image;
				self_.profileAvatarView.opaque = YES;
				self_.profileAvatarView.hidden = NO;
			} else {
				self_.profileAvatarView.hidden = YES;
			}
		}];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refreshProfile];
	[self.tableView reloadData];
	if ([[LMSessionStore shared] loggedIn] && [[[LMSessionStore shared] avatarUrl] length] == 0) {
		__weak LMMeVC *weakSelf = self;
		[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *json, NSError *error) {
			(void)json;
			if (error == nil) {
				[weakSelf refreshProfile];
			}
		}];
	}
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	(void)tableView;
	return [self.sections count];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	return [[self.sections objectAtIndex:section] count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return 28.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
	(void)tableView;
	NSArray *titles = @[@"曲库与服务", @"播放与存储", @"系统与诊断"];
	UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 28)];
	view.backgroundColor = LMColorBase();
	view.opaque = YES;
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(12, 7, 220, 16)];
	label.tag = LMTagMeSectionTitle + section;
	label.backgroundColor = LMColorBase();
	label.opaque = YES;
	label.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:12.0];
	label.textColor = LMColorSectionTitle();
	label.text = [titles objectAtIndex:section];
	[view addSubview:label];
	return view;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
	return 48.0;
}

- (NSString *)keyForIndex:(NSIndexPath *)indexPath {
	return [[self.sections objectAtIndex:indexPath.section] objectAtIndex:indexPath.row];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"me";
	LMMeCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) cell = [[LMMeCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];

	NSString *key = [self keyForIndex:indexPath];
	NSString *title = @"";
	NSString *detail = @"";
	LMIcon icon = LMIconInfo;
	BOOL chevron = YES;
	BOOL fast = [[NSUserDefaults standardUserDefaults] integerForKey:@"lumone.audioQuality"] == 1;

	if ([key isEqualToString:@"source"]) {
		title = @"音源管理";
		detail = @"网易云 + 解锁";
		icon = LMIconSource;
	} else if ([key isEqualToString:@"alarm"]) {
		title = @"闹钟设置";
		LMAlarmManager *am = [LMAlarmManager shared];
		if (am.enabled) {
			NSInteger mins = am.alarmMinutes;
			detail = [NSString stringWithFormat:@"%02ld:%02ld · %@",
				(long)(mins / 60), (long)(mins % 60), [am sourceDisplayName]];
		} else {
			detail = @"未开启";
		}
		icon = LMIconAlarm;
	} else if ([key isEqualToString:@"quality"]) {
		title = @"播放与音质";
		detail = fast ? @"极速 64k" : @"标准 128k";
		icon = LMIconQuality;
	} else if ([key isEqualToString:@"cache"]) {
		title = @"存储与缓存";
		detail = @"清理缓存";
		icon = LMIconStorage;
	} else if ([key isEqualToString:@"about"]) {
		title = @"关于 Lumone";
		detail = LM_VERSION;
		icon = LMIconInfo;
		chevron = NO;
	} else if ([key isEqualToString:@"diag"]) {
		title = @"诊断";
		detail = [NSString stringWithFormat:@"%.1fMB · :%u",
			[[LMDiagnostics shared] residentMegabytes],
			(unsigned int)[[LMAudioProxy shared] port]];
		icon = LMIconScan;
		chevron = NO;
	}

	NSInteger row = indexPath.row;
	NSInteger count = [[self.sections objectAtIndex:indexPath.section] count];
	LMGroupCardPosition position = LMGroupCardMiddle;
	if (row == 0) position = LMGroupCardTop;
	if (row == count - 1) position = (row == 0) ? LMGroupCardTop : LMGroupCardBottom;
	if (count == 1) position = LMGroupCardTop;
	[cell configureTitle:title detail:detail icon:icon position:position showsChevron:chevron];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	NSString *key = [self keyForIndex:indexPath];
	UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
	cell.selected = NO;
	if ([key isEqualToString:@"source"]) {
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
		[[LMLocalMusicService shared] clearLocalLyricsCache];
		// Go through the services instead of deleting the cache roots by hand:
		// both own their directory and recreate it, so covers and lyrics keep
		// persisting after the purge. A bare removeItemAtPath: here used to kill
		// disk caching for the rest of the process.
		[[LMImageLoader shared] clearDiskCache];
		[[LMLyricService shared] clearCache];
		// The session file lives under Application Support, never under Caches,
		// so the purge above must leave the login intact. Verify rather than
		// assume, and say so honestly if it did not survive.
		BOOL still = [[LMSessionStore shared] loggedIn];
		[LMToast showMessage:still ? @"缓存已清理，登录已保留" : @"缓存已清理（登录态异常）"];
		[tableView reloadData];
	} else if ([key isEqualToString:@"diag"]) {
		NSString *ca = [[[LMNetworkClient controlClient] caBundlePath] lastPathComponent];
		[LMToast showMessage:[NSString stringWithFormat:@"RSS %.1fMB · 代理 %d:%u · CA %@",
			[[LMDiagnostics shared] residentMegabytes],
			[[LMAudioProxy shared] running] ? 1 : 0,
			(unsigned int)[[LMAudioProxy shared] port], ca]];
	}
}

- (void)openAccount {
	[self.navigationController pushViewController:[[LMQRLoginVC alloc] init] animated:YES];
}

@end