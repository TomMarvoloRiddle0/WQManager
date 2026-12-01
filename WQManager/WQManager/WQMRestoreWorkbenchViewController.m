#import "WQMRestoreWorkbenchViewController.h"
#import "WQMAppModel.h"
#import "WQMBackupStore.h"
#import "WQMLanguageManager.h"
#import "WQMRestoreService.h"
#import "WQMTheme.h"

@implementation WQMRestoreWorkbenchViewController {
    NSArray<WQMBackupRecord *> *_backups;
    WQMBackupRecord *_backup;
    WQMAppModel *_app;
    void (^_restore)(WQMBackupRecord *);
    NSDateFormatter *_date;
    NSDictionary<NSString *, NSNumber *> *_impacts;
    NSString *_message;
    NSProgress *_inspection;
    BOOL _finished;
    BOOL _verified;
}

- (instancetype)initWithBackups:(NSArray<WQMBackupRecord *> *)backups
                      targetApp:(WQMAppModel *)app
                        restore:(void (^)(WQMBackupRecord *))restore
{
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        _backups = [backups copy];
        _app = app;
        _restore = [restore copy];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (instancetype)initWithBackup:(WQMBackupRecord *)backup
                      targetApp:(WQMAppModel *)app
                        restore:(void (^)(WQMBackupRecord *))restore
{
    self = [self initWithBackups:@[backup] targetApp:app restore:restore];
    if (self) _backup = backup;
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = _backup ? WQML(@"WORKBENCH_INSPECTION", @"恢复预检") : WQML(@"WORKBENCH_TITLE", @"恢复工作台");
    self.navigationItem.largeTitleDisplayMode = _backup ? UINavigationItemLargeTitleDisplayModeNever
                                                        : UINavigationItemLargeTitleDisplayModeAlways;
    self.tableView.backgroundColor = WQMTheme.canvasColor;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 60;
    self.tableView.cellLayoutMarginsFollowReadableWidth = YES;
    self.tableView.accessibilityIdentifier = _backup ? @"restore.inspection" : @"restore.workbench";
    _date = [NSDateFormatter new];
    _date.locale = WQMLanguageManager.sharedManager.locale;
    _date.dateStyle = NSDateFormatterMediumStyle;
    _date.timeStyle = NSDateFormatterShortStyle;
    if (_backup) [self inspect];
}

- (void)dealloc
{
    [_inspection cancel];
}

- (void)inspect
{
    _finished = NO;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    _inspection = [WQMRestoreService inspectBackup:_backup targetApp:_app
        completion:^(BOOL verified, NSDictionary<NSString *, NSNumber *> *impacts, NSString *message) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        self->_inspection = nil;
        self->_verified = verified;
        self->_impacts = impacts;
        self->_message = message;
        self->_finished = YES;
        [self.tableView reloadData];
        if (self.viewIfLoaded.window) UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
    }];
}

- (BOOL)canContinue
{
    return _restore && _verified && _impacts.count == _backup.requestedParts.count &&
        _impacts.count > 0 && ![_impacts.allValues containsObject:@(WQMRestorePartImpactUnknown)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    if (!_backup) return 2;
    return _app && _finished && _verified ? 3 : 2;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (!_backup) return section == 0 ? 1 : MAX((NSUInteger)1, _backups.count);
    if (section == 0) return 1;
    if (section == 1) return _finished ? 2 : 1;
    return _backup.requestedParts.count + ([self canContinue] ? 1 : 0);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    if (section == 0) return nil;
    if (!_backup) return WQML(@"WORKBENCH_TIMELINE", @"备份时间线");
    return section == 1 ? WQML(@"WORKBENCH_INTEGRITY", @"内容校验") : WQML(@"WORKBENCH_IMPACT", @"恢复影响");
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (!_backup && section == 1 && _backups.count) {
        return WQML(@"WORKBENCH_PICK", @"选一个版本，校验备份内容并查看恢复范围。");
    }
    if (_backup && section == 2) {
        return WQML(@"WORKBENCH_IMPACT_NOTE", @"仅比较选中的目录。范围外的数据会保留。预检反映检查时的状态，执行前还会重新校验。");
    }
    if (_backup && !_app && _verified && section == 1) {
        return WQML(@"WORKBENCH_OPEN_APPS", @"要查看与当前数据的差异，请从「应用」打开该 App 的恢复工作台。");
    }
    return nil;
}

static NSString *WQMWorkbenchImpactTitle(WQMRestorePartImpact impact)
{
    switch (impact) {
        case WQMRestorePartImpactUnchanged: return WQML(@"WORKBENCH_SAME", @"内容一致");
        case WQMRestorePartImpactAdd: return WQML(@"WORKBENCH_ADD", @"从备份新增目录");
        case WQMRestorePartImpactReplace: return WQML(@"WORKBENCH_REPLACE", @"用备份替换当前内容");
        case WQMRestorePartImpactClear: return WQML(@"WORKBENCH_CLEAR", @"清空当前内容 · 备份中无此目录");
        case WQMRestorePartImpactEmpty: return WQML(@"WORKBENCH_EMPTY", @"当前无内容 · 备份中也无此目录");
        default: return WQML(@"WORKBENCH_UNKNOWN", @"当前内容无法完整比较");
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"workbench"];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"workbench"];
    UIListContentConfiguration *content = [UIListContentConfiguration subtitleCellConfiguration];
    content.textProperties.color = WQMTheme.textPrimaryColor;
    content.secondaryTextProperties.color = WQMTheme.textSecondaryColor;
    content.imageProperties.tintColor = WQMTheme.highlightColor;
    content.imageProperties.reservedLayoutSize = CGSizeMake(25, 25);
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.numberOfLines = 0;
    cell.backgroundColor = WQMTheme.surfaceColor;
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessibilityIdentifier = nil;
    NSString *symbol = nil;
    if (indexPath.section == 0) {
        content.text = _app.displayName ?: _backups.firstObject.displayName;
        if (_backup) {
            content.secondaryText = [NSString stringWithFormat:@"%@ · %@", [_date stringFromDate:_backup.createdAt], _backup.scopeName];
        } else {
            content.secondaryText = [NSString localizedStringWithFormat:WQML(@"BACKUP_RECOVERY_VERSION_COUNT", @"%lu 份备份"),
                                     (unsigned long)_backups.count];
        }
        symbol = @"archivebox";
    } else if (!_backup) {
        if (_backups.count) {
            WQMBackupRecord *item = _backups[indexPath.row];
            content.text = [_date stringFromDate:item.createdAt];
            content.secondaryText = [NSString stringWithFormat:@"%@ · %@%@%@", item.scopeName, WQMFormatBytes(item.totalBytes),
                                     item.note.length ? @"\n" : @"", item.note];
            symbol = @"clock";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessibilityIdentifier = [NSString stringWithFormat:@"restore.version.%ld", (long)indexPath.row];
        } else {
            content.text = WQML(@"RESTORE_NO_BACKUPS_TITLE", @"没有可用备份");
        }
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        cell.accessibilityIdentifier = @"restore.inspection.status";
        if (!_finished) {
            content.text = WQML(@"WORKBENCH_CHECKING", @"正在校验备份并读取范围…");
            UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
            [spinner startAnimating];
            cell.accessoryView = spinner;
        } else {
            content.text = _verified ? WQML(@"WORKBENCH_VERIFIED", @"备份内容校验通过") : WQML(@"WORKBENCH_FAILED", @"备份内容校验失败");
            content.secondaryText = _message;
            symbol = _verified ? @"checkmark.shield" : @"exclamationmark.triangle";
        }
    } else if (indexPath.section == 1) {
        content.text = WQML(@"WORKBENCH_RECHECK", @"重新检查");
        symbol = @"arrow.clockwise";
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    } else if (indexPath.row < (NSInteger)_backup.requestedParts.count) {
        NSString *part = _backup.requestedParts[indexPath.row];
        WQMRestorePartImpact impact = _impacts[part].integerValue;
        content.text = part;
        content.secondaryText = WQMWorkbenchImpactTitle(impact);
        symbol = impact == WQMRestorePartImpactClear ? @"exclamationmark.triangle" : @"folder";
        if (impact == WQMRestorePartImpactClear) content.imageProperties.tintColor = UIColor.systemOrangeColor;
    } else {
        content.text = WQML(@"WORKBENCH_CONTINUE", @"继续恢复");
        content.textProperties.color = WQMTheme.highlightColor;
        symbol = @"arrow.uturn.backward";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessibilityIdentifier = @"restore.inspection.continue";
    }
    content.image = symbol ? [UIImage systemImageNamed:symbol] : nil;
    cell.contentConfiguration = content;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (!_backup && indexPath.section == 1 && _backups.count) {
        WQMRestoreWorkbenchViewController *inspection = [[WQMRestoreWorkbenchViewController alloc]
            initWithBackup:_backups[indexPath.row] targetApp:_app restore:_restore];
        [self.navigationController pushViewController:inspection animated:YES];
    } else if (_backup && indexPath.section == 1 && indexPath.row == 1 && _finished) {
        [self inspect];
    } else if (indexPath.section == 2 && indexPath.row == (NSInteger)_backup.requestedParts.count && [self canContinue]) {
        _restore(_backup);
    }
}

@end
