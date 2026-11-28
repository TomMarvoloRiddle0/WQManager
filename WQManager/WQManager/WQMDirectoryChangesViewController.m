#import "WQMDirectoryChangesViewController.h"
#import <math.h>
#import "WQMAppModel.h"
#import "WQMDirectorySnapshot.h"
#import "WQMFileCatalog.h"
#import "WQMLanguageManager.h"
#import "WQMLongOperationBanner.h"
#import "WQMContainerAccess.h"
#import "WQMSpaceLensViewController.h"
#import "WQMTheme.h"

@interface WQMDirectoryChangesViewController ()
@property (nonatomic, strong) WQMAppModel *app;
@property (nonatomic, copy) NSArray<WQMDirectorySnapshot *> *snapshots;
@property (nonatomic, copy, nullable) NSDictionary<NSString *, id> *comparison;
@property (nonatomic, copy) NSArray<NSDictionary *> *directoryRows;
@property (nonatomic, copy) NSArray<NSDictionary *> *fileRows;
@property (nonatomic) BOOL busy;
@property (nonatomic) CGFloat lastHeaderWidth;
@property (nonatomic, strong, nullable) WQMFileCatalogCancellation *cancellation;
@end

@implementation WQMDirectoryChangesViewController

- (instancetype)initWithApp:(WQMAppModel *)app
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _app = app;
    }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = WQML(@"DIR_TITLE", @"目录变化");
    self.tableView.backgroundColor = WQMTheme.canvasColor;
    self.view.tintColor = WQMTheme.accentColor;
    self.tableView.accessibilityIdentifier = @"directory.snapshot.table";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 68;
    self.tableView.contentInset = UIEdgeInsetsMake(4, 0, 82, 0);
    self.tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 82, 0);
    [self reloadSnapshots];
    [self updateCaptureItem];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController) {
        [self.cancellation cancel];
    }
}

- (void)viewDidLayoutSubviews
{
    [super viewDidLayoutSubviews];
    CGFloat width = self.tableView.bounds.size.width;
    if (width > 0 && fabs(width - self.lastHeaderWidth) > 0.5) {
        self.lastHeaderWidth = width;
        [self updateHeader];
    }
}

- (void)dealloc
{
    [_cancellation cancel];
}

- (void)reloadSnapshots
{
    NSArray<WQMDirectorySnapshot *> *stored =
        [WQMDirectorySnapshotStore snapshotsForBundleIdentifier:self.app.bundleIdentifier];
    self.snapshots = [[stored reverseObjectEnumerator] allObjects];
    self.comparison = nil;
    if (self.snapshots.count >= 2) {
        self.comparison = [WQMDirectorySnapshot compareOlder:self.snapshots[1] newer:self.snapshots[0]];
    }
    NSMutableArray<NSDictionary *> *directories = [NSMutableArray array];
    for (NSDictionary *row in self.comparison[@"Directories"]) {
        if ([row isKindOfClass:[NSDictionary class]]) {
            [directories addObject:row];
        }
    }
    self.directoryRows = directories;

    NSMutableArray<NSDictionary *> *files = [NSMutableArray array];
    for (NSString *kind in @[@"Added", @"Removed", @"Resized"]) {
        for (NSDictionary *row in self.comparison[kind]) {
            if (![row isKindOfClass:[NSDictionary class]]) {
                continue;
            }
            NSMutableDictionary *tagged = [row mutableCopy];
            tagged[@"Kind"] = kind;
            [files addObject:tagged];
        }
    }
    [files sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        unsigned long long left = MAX([a[@"Before"] unsignedLongLongValue], [a[@"After"] unsignedLongLongValue]);
        unsigned long long right = MAX([b[@"Before"] unsignedLongLongValue], [b[@"After"] unsignedLongLongValue]);
        if (left != right) {
            return left > right ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a[@"Path"] compare:b[@"Path"]];
    }];
    self.fileRows = files;
    [self.tableView reloadData];
    [self updateHeader];
}

- (void)updateHeader
{
    NSString *text = nil;
    if (self.comparison) {
        long long delta = [self.comparison[@"TotalDelta"] longLongValue];
        NSString *change = delta == 0 ? @"0 B" : [NSString stringWithFormat:@"%@%@",
            delta < 0 ? @"−" : @"+", WQMFormatBytes((unsigned long long)llabs(delta))];
        text = [NSString stringWithFormat:WQML(@"DIR_TOTAL_SUMMARY", @"合计 %@ → %@ · %@ · %lu 个目录变化"),
                WQMFormatBytes([self.comparison[@"TotalBefore"] unsignedLongLongValue]),
                WQMFormatBytes([self.comparison[@"TotalAfter"] unsignedLongLongValue]),
                change,
                (unsigned long)[self.comparison[@"DirectoryChangeCount"] unsignedIntegerValue]];
    } else if (self.snapshots.count == 1) {
        text = WQML(@"DIR_SNAPSHOT_SINGLE", @"已记录 1 次快照；再记录一次即可比较目录体积与文件增减。");
    } else {
        text = WQML(@"DIR_NO_SNAPSHOT", @"还没有目录快照。先记录一次，使用 App 后再记录一次，就能看到目录体积和文件增减。");
    }
    CGFloat width = MAX(self.view.bounds.size.width, self.tableView.bounds.size.width) - 32;
    UILabel *label = [[UILabel alloc] init];
    label.numberOfLines = 0;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    label.textColor = WQMTheme.textSecondaryColor;
    label.accessibilityIdentifier = @"directory.snapshot.summary";
    label.text = text;
    CGSize size = [label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    label.frame = CGRectMake(16, 12, width, size.height);
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width + 32, size.height + 24)];
    [header addSubview:label];
    header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.tableView.tableHeaderView = header;
}

- (void)updateCaptureItem
{
    if (self.busy) {
        UIActivityIndicatorView *spinner =
            [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        spinner.accessibilityIdentifier = @"directory.snapshot.busy";
        [spinner startAnimating];
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:spinner];
        return;
    }
    NSString *title = self.snapshots.count
        ? WQML(@"DIR_SNAPSHOT_ACTION_UPDATE", @"更新快照")
        : WQML(@"DIR_SNAPSHOT_ACTION", @"记录快照");
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithTitle:title
                                                            style:UIBarButtonItemStylePlain
                                                           target:self
                                                           action:@selector(captureSnapshot)];
    item.accessibilityIdentifier = @"directory.snapshot.capture";
    self.navigationItem.rightBarButtonItem = item;
}

- (void)captureSnapshot
{
    if (self.busy) {
        return;
    }
    if (!self.app.identityKnown) {
        [self showMessage:WQML(@"DIR_SNAPSHOT_UNKNOWN", @"容器身份未知，无法保证两次记录来自同一个 App。")
                    title:WQML(@"DIR_ALERT_TITLE", @"目录快照")];
        return;
    }
    if (!self.app.accessAvailable) {
        [self showMessage:WQML(@"DIR_SNAPSHOT_UNAVAILABLE", @"当前无法访问这个 App 的容器。")
                    title:WQML(@"DIR_ALERT_TITLE", @"目录快照")];
        return;
    }
    WQMFileCatalogCancellation *cancellation = [WQMFileCatalogCancellation new];
    if (![WQMLongOperationBanner startOperationWithTitle:WQML(@"DIR_SNAPSHOT_BUSY", @"正在读取目录元数据…")
                                                  status:nil
                                            cancelHandler:^{ [cancellation cancel]; }]) {
        [self showMessage:WQML(@"DIR_SNAPSHOT_OPERATION_BUSY", @"有另一个操作正在进行，完成后再记录目录快照。")
                    title:WQML(@"DIR_ALERT_TITLE", @"目录快照")];
        return;
    }
    self.busy = YES;
    [self updateCaptureItem];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0]
                  withRowAnimation:UITableViewRowAnimationNone];

    WQMAppModel *app = self.app;
    self.cancellation = cancellation;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        int access = WQMOpenAppContainer(app);
        WQMDirectorySnapshot *snapshot = nil;
        if (access >= 0) {
            close(access);
            snapshot = [WQMDirectorySnapshot captureRoot:app.containerPath
                                        bundleIdentifier:app.bundleIdentifier
                                         containerDevice:app.containerDevice
                                          containerInode:app.containerInode
                                            cancellation:cancellation];
            wq_drop_grant(app.containerPath);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.cancellation != cancellation) {
                return;
            }
            self.busy = NO;
            self.cancellation = nil;
            [self finishCaptureWithSnapshot:snapshot cancelled:cancellation.isCancelled];
        });
    });
}

- (void)finishCaptureWithSnapshot:(WQMDirectorySnapshot *)snapshot cancelled:(BOOL)cancelled
{
    [WQMLongOperationBanner.shared hide];
    if (cancelled) {
        [self updateCaptureItem];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0]
                      withRowAnimation:UITableViewRowAnimationNone];
        return;
    }
    if (snapshot == nil || !snapshot.isComplete) {
        [self updateCaptureItem];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0]
                      withRowAnimation:UITableViewRowAnimationNone];
        [self showMessage:WQML(@"DIR_SNAPSHOT_INCOMPLETE", @"目录读取不完整（权限缺失、读取中断或条目超限），这次不保存。换一次扫描或重新打开 App 后再试。")
                    title:WQML(@"DIR_ALERT_TITLE", @"目录快照")];
        return;
    }
    if (snapshot.truncatedDirectories) {
        [self updateCaptureItem];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0]
                      withRowAnimation:UITableViewRowAnimationNone];
        [self showMessage:WQML(@"DIR_SNAPSHOT_TOO_MANY_DIRECTORIES", @"目录数量超过记录上限，这次不保存，也不会生成不可靠的比较。")
                    title:WQML(@"DIR_ALERT_TITLE", @"目录快照")];
        return;
    }
    if (![WQMDirectorySnapshotStore saveSnapshot:snapshot]) {
        [self updateCaptureItem];
        [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:0]
                      withRowAnimation:UITableViewRowAnimationNone];
        [self showMessage:WQML(@"DIR_SNAPSHOT_FAILED", @"目录快照保存失败，请检查可用空间后重试。")
                    title:WQML(@"DIR_ALERT_TITLE", @"目录快照")];
        return;
    }
    [self updateCaptureItem];
    [self reloadSnapshots];
#if DEBUG
    [self mutateFixtureForUITestingIfRequested];
#endif
}

#if DEBUG
/// UI-test only: grow one fixture cache file after each record so a later
/// capture has a real folder delta to open in Space Lens.
- (void)mutateFixtureForUITestingIfRequested
{
    if (![NSProcessInfo.processInfo.environment[@"WQM_UI_DIRECTORY_MUTATE"] boolValue]) {
        return;
    }
    NSString *path = [self.app.containerPath stringByAppendingPathComponent:@"Library/Caches/fixture-cache.bin"];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (handle == nil) {
        return;
    }
    @try {
        [handle seekToEndOfFile];
        [handle writeData:[NSMutableData dataWithLength:4096]];
    } @catch (__unused NSException *exception) {
    } @finally {
        [handle closeFile];
    }
}
#endif

- (void)showMessage:(NSString *)message title:(NSString *)title
{
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:WQML(@"OK", @"好")
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    return self.comparison ? 3 : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    if (section == 0) {
        return 1 + self.snapshots.count;
    }
    if (section == 1) {
        return MAX((NSInteger)1, (NSInteger)self.directoryRows.count);
    }
    return MAX((NSInteger)1, (NSInteger)self.fileRows.count);
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    if (section == 0) {
        return WQML(@"DIR_SNAPSHOT_SECTION", @"目录记录");
    }
    if (section == 1) {
        return WQML(@"DIR_SECTION_TITLE", @"目录体积变化 · 按变化排序");
    }
    return WQML(@"DIR_FILES_SECTION", @"文件增减");
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    if (section == 0) {
        NSString *footer = WQML(@"DIR_SNAPSHOT_FOOTER", @"只保存相对路径、文件大小和修改时间，不读取文件内容，也不保存文件本身。每个 App 保留最近 2 次记录；记录由你手动触发，不会在后台自动采样。");
        if (self.snapshots.count >= 2 && self.comparison == nil) {
            footer = [footer stringByAppendingFormat:@"\n%@",
                      WQML(@"DIR_NO_RESULT", @"这两次记录不可比：目录读取不完整、条目超过上限，或 App 容器已经更换。重新记录一次后再看。")];
        }
        return footer;
    }
    if (section == 1) {
        return WQML(@"DIR_COMPARE_NOTE", @"目录体积是目录下文件大小的合计。变化只说明空间去向，不是清理建议，也不等于可清理空间。");
    }
    if (![self.comparison[@"FilesComplete"] boolValue]) {
        return WQML(@"DIR_FILES_TRUNCATED", @"文件条目超过记录上限，只比较目录合计，不列出具体文件增减。");
    }
    return [NSString stringWithFormat:WQML(@"DIR_FILE_COUNTS", @"新增 %lu · 移除 %lu · 调整 %lu"),
            (unsigned long)[self.comparison[@"AddedCount"] unsignedIntegerValue],
            (unsigned long)[self.comparison[@"RemovedCount"] unsignedIntegerValue],
            (unsigned long)[self.comparison[@"ResizedCount"] unsignedIntegerValue]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    UIListContentConfiguration *content = [cell defaultContentConfiguration];
    content.textProperties.color = WQMTheme.textPrimaryColor;
    content.secondaryTextProperties.color = WQMTheme.textSecondaryColor;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;

    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            content.text = self.snapshots.count
                ? WQML(@"DIR_SNAPSHOT_ACTION_UPDATE", @"更新快照")
                : WQML(@"DIR_SNAPSHOT_ACTION", @"记录快照");
            content.secondaryText = self.busy
                ? WQML(@"DIR_SNAPSHOT_BUSY", @"正在读取目录元数据…")
                : WQML(@"DIR_SNAPSHOT_ACTION_NOTE", @"只记录相对路径、大小和修改时间");
            cell.selectionStyle = self.busy ? UITableViewCellSelectionStyleNone : UITableViewCellSelectionStyleDefault;
            cell.accessibilityIdentifier = @"directory.snapshot.capture.row";
            if (self.busy) {
                UIActivityIndicatorView *spinner =
                    [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
                [spinner startAnimating];
                cell.accessoryView = spinner;
            }
        } else {
            WQMDirectorySnapshot *snapshot = self.snapshots[indexPath.row - 1];
            content.text = [NSDateFormatter localizedStringFromDate:snapshot.capturedAt
                                                        dateStyle:NSDateFormatterMediumStyle
                                                        timeStyle:NSDateFormatterShortStyle];
            content.secondaryText = [NSString stringWithFormat:
                WQML(@"DIR_SNAPSHOT_ROW", @"%@ · %lu 个目录 · %lu 个文件"),
                WQMFormatBytes(snapshot.totalBytes),
                (unsigned long)snapshot.directoryCount,
                (unsigned long)snapshot.fileCount];
            cell.accessibilityIdentifier = indexPath.row == 1
                ? @"directory.snapshot.latest" : @"directory.snapshot.older";
        }
    } else if (indexPath.section == 1) {
        if (self.directoryRows.count == 0) {
            content.text = WQML(@"DIR_EMPTY_CHANGES", @"两次记录之间没有目录体积变化");
        } else {
            NSDictionary *row = self.directoryRows[indexPath.row];
            NSString *path = row[@"Path"];
            content.text = path.length ? path : WQML(@"DIR_ROOT", @"全部目录");
            content.secondaryText = [NSString stringWithFormat:
                WQML(@"DIR_DIRECTORY_DETAIL", @"%@ → %@（%@）· %lu → %lu 个文件"),
                WQMFormatBytes([row[@"Before"] unsignedLongLongValue]),
                WQMFormatBytes([row[@"After"] unsignedLongLongValue]),
                [self signedBytes:[row[@"Delta"] longLongValue]],
                (unsigned long)[row[@"FilesBefore"] unsignedIntegerValue],
                (unsigned long)[row[@"FilesAfter"] unsignedIntegerValue]];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    } else {
        if (self.fileRows.count == 0) {
            content.text = [self.comparison[@"FilesComplete"] boolValue]
                ? WQML(@"DIR_FILES_EMPTY", @"没有文件增减")
                : WQML(@"DIR_FILES_TRUNCATED", @"文件条目超过记录上限，只比较目录合计，不列出具体文件增减。");
        } else {
            NSDictionary *row = self.fileRows[indexPath.row];
            content.text = row[@"Path"];
            NSString *kind = row[@"Kind"];
            if ([kind isEqual:@"Added"]) {
                content.secondaryText = [NSString stringWithFormat:WQML(@"DIR_FILE_ADDED", @"新增 · %@"),
                                         WQMFormatBytes([row[@"After"] unsignedLongLongValue])];
            } else if ([kind isEqual:@"Removed"]) {
                content.secondaryText = [NSString stringWithFormat:WQML(@"DIR_FILE_REMOVED", @"移除 · %@"),
                                         WQMFormatBytes([row[@"Before"] unsignedLongLongValue])];
            } else {
                unsigned long long before = [row[@"Before"] unsignedLongLongValue];
                unsigned long long after = [row[@"After"] unsignedLongLongValue];
                long long delta = after >= before ? (long long)(after - before) : -(long long)(before - after);
                content.secondaryText = [NSString stringWithFormat:
                    WQML(@"DIR_FILE_RESIZED", @"%@ → %@（%@）"),
                    WQMFormatBytes(before), WQMFormatBytes(after), [self signedBytes:delta]];
            }
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    }
    cell.contentConfiguration = content;
    return cell;
}

- (NSString *)signedBytes:(long long)bytes
{
    if (bytes == 0) {
        return @"0 B";
    }
    return [NSString stringWithFormat:@"%@%@", bytes < 0 ? @"−" : @"+",
            WQMFormatBytes((unsigned long long)llabs(bytes))];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if (indexPath.row == 0 && !self.busy) {
            [self captureSnapshot];
        }
        return;
    }
    NSString *path = nil;
    if (indexPath.section == 1) {
        if (self.directoryRows.count == 0) {
            return;
        }
        path = self.directoryRows[indexPath.row][@"Path"];
    } else {
        if (self.fileRows.count == 0) {
            return;
        }
        path = [self.fileRows[indexPath.row][@"Path"] stringByDeletingLastPathComponent];
    }
    WQMSpaceLensViewController *lens = path.length
        ? [[WQMSpaceLensViewController alloc] initWithApp:self.app relativePath:path]
        : [[WQMSpaceLensViewController alloc] initWithApp:self.app];
    [self.navigationController pushViewController:lens animated:YES];
}
@end
