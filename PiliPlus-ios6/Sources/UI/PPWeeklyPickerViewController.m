#import "PPWeeklyPickerViewController.h"
#import "PPFeedAPI.h"
#import "PPTheme.h"

@implementation PPWeeklyPickerViewController {
    NSArray *_seriesList;
    NSInteger _selectedNumber;
}

- (instancetype)initWithSeriesList:(NSArray *)seriesList selectedNumber:(NSInteger)selectedNumber {
    self = [super initWithStyle:UITableViewStylePlain];
    if (self) {
        _seriesList = [seriesList copy] ?: @[];
        _selectedNumber = selectedNumber;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"切换每周必看期数";
    self.tableView.rowHeight = 44.0;
    self.tableView.backgroundColor = [PPTheme pageBackground];
    self.tableView.separatorColor = [PPTheme separatorColor];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                                                              style:UIBarButtonItemStylePlain
                                                                             target:self
                                                                             action:@selector(closeTapped)];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    for (NSInteger i = 0; i < (NSInteger)[_seriesList count]; i++) {
        PPWeeklySeriesItem *item = [_seriesList objectAtIndex:i];
        if (item.number == _selectedNumber) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:i inSection:0];
            [self.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
            break;
        }
    }
}

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)[_seriesList count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPWeeklySeriesCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        cell.textLabel.font = [PPTheme fontOfSize:13.5];
        cell.detailTextLabel.font = [PPTheme fontOfSize:11.0];
        cell.detailTextLabel.textColor = [PPTheme weakTextColor];
    }
    PPWeeklySeriesItem *item = [_seriesList objectAtIndex:indexPath.row];
    BOOL selected = (item.number == _selectedNumber);
    cell.textLabel.text = item.name ?: [NSString stringWithFormat:@"第%ld期", (long)item.number];
    cell.textLabel.textColor = selected ? [PPTheme pinkColor] : [PPTheme textColor];
    cell.detailTextLabel.text = item.subject ?: @"";
    cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PPWeeklySeriesItem *item = [_seriesList objectAtIndex:indexPath.row];
    void (^callback)(PPWeeklySeriesItem *) = self.onSelectSeries;
    [self dismissViewControllerAnimated:YES completion:^{
        if (callback) callback(item);
    }];
}

@end
