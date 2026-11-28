//
//  WQMContainerBrowserViewController.m
//  WQManager
//

#import "WQMContainerBrowserViewController.h"
#import "WQMFilePreviewViewController.h"
#import "WQMLanguageManager.h"
#import "WQMLongOperationBanner.h"
#import "WQMTheme.h"
#import "WQAccess.h"

@interface WQMContainerBrowserViewController ()
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *entries;
@property (nonatomic, copy, nullable) NSString *loadError;
@property (nonatomic) BOOL exporting;
@property (nonatomic) BOOL loaded;
@property (nonatomic, copy, nullable) NSString *stagedRoot;
@end

@implementation WQMContainerBrowserViewController

- (instancetype)initWithRootPath:(NSString *)path title:(NSString *)title
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) {
        _path = [path copy];
        _entries = @[];
        self.title = title.length ? title : path.lastPathComponent;
        // One grant per container is enough for every level below it; the kernel
        // token is process-wide, so browsing deeper does not need another.
        wq_grant(path);
    }
    return self;
}

- (void)dealloc
{
    wq_drop_grant(_path);
    [self removeStagedRoot];
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.tableView.backgroundColor = WQMTheme.canvasColor;
    self.view.tintColor = WQMTheme.accentColor;
    self.tableView.accessibilityIdentifier = @"container.browser.table";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 52;
    self.tableView.allowsMultipleSelectionDuringEditing = YES;
    [self updateNavigationItems];
    [self load];
}

#pragma mark - Loading

- (void)load
{
    NSString *path = self.path;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *error = nil;
        NSArray<NSString *> *names = wq_list(path, &error);
        NSMutableArray<NSDictionary<NSString *, id> *> *rows = [NSMutableArray array];
        for (NSString *name in names) {
            NSString *child = [path stringByAppendingPathComponent:name];
            struct stat st;
            if (!wq_stat(child, &st)) continue;
            [rows addObject:@{@"name": name, @"path": child,
                              @"dir": @(S_ISDIR(st.st_mode)),
                              @"bytes": @((unsigned long long)st.st_size)}];
        }
        [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            BOOL aDir = [a[@"dir"] boolValue], bDir = [b[@"dir"] boolValue];
            if (aDir != bDir) return aDir ? NSOrderedAscending : NSOrderedDescending;
            return [a[@"name"] localizedStandardCompare:b[@"name"]];
        }];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (![self.path isEqualToString:path]) return;
            self.entries = rows;
            self.loaded = YES;
            self.loadError = names ? nil : (error ?: WQML(@"BROWSER_UNREADABLE_DEFAULT", @"无法读取这个文件夹"));
            [self.tableView reloadData];
        });
    });
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return self.entries.count ?: 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    static NSString *identifier = @"browser";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        cell.backgroundColor = WQMTheme.surfaceColor;
        cell.textLabel.adjustsFontForContentSizeCategory = YES;
        cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
    }
    if (!self.entries.count && !self.loaded) {
        cell.textLabel.text = WQML(@"BROWSER_LOADING", @"正在读取…");
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.textLabel.textColor = WQMTheme.textSecondaryColor;
        cell.detailTextLabel.text = WQML(@"BROWSER_LOADING_DETAIL", @"大容器可能要等一会儿，读取在后台进行。");
        cell.detailTextLabel.numberOfLines = 0;
        cell.detailTextLabel.textColor = WQMTheme.textSecondaryColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.accessibilityIdentifier = @"container.browser.loading";
        return cell;
    }
    if (!self.entries.count) {
        cell.textLabel.text = self.loadError ? WQML(@"BROWSER_UNREADABLE", @"无法读取")
                                             : WQML(@"BROWSER_EMPTY", @"空目录");
        cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        cell.textLabel.textColor = WQMTheme.textSecondaryColor;
        cell.detailTextLabel.text = self.loadError.length ? self.loadError
            : WQML(@"BROWSER_EMPTY_DETAIL", @"这个容器里没有可见的项目。");
        cell.detailTextLabel.textColor = WQMTheme.textSecondaryColor;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.accessibilityIdentifier = @"container.browser.empty";
        return cell;
    }
    NSDictionary<NSString *, id> *row = self.entries[(NSUInteger)indexPath.row];
    BOOL isDirectory = [row[@"dir"] boolValue];
    cell.textLabel.text = row[@"name"];
    cell.textLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    cell.textLabel.textColor = WQMTheme.textPrimaryColor;
    cell.detailTextLabel.text = isDirectory
        ? WQML(@"BROWSER_FOLDER", @"文件夹")
        : WQMFormatBytes([row[@"bytes"] unsignedLongLongValue]);
    cell.detailTextLabel.textColor = WQMTheme.textSecondaryColor;
    cell.accessoryType = isDirectory ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.accessibilityIdentifier = [NSString stringWithFormat:@"container.browser.row.%ld", (long)indexPath.row];

    return cell;
}

- (NSDictionary<NSString *, id> * _Nullable)rowAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.row < 0 || (NSUInteger)indexPath.row >= self.entries.count) return nil;
    return self.entries[(NSUInteger)indexPath.row];
}

/// Row actions live in a context menu so a long press never conflicts with the
/// selection mode used for exporting.
- (UIMenu *)menuForRowAtIndexPath:(NSIndexPath *)indexPath
{
    NSDictionary<NSString *, id> *row = [self rowAtIndexPath:indexPath];
    if (!row) return nil;
    BOOL isDirectory = [row[@"dir"] boolValue];
    NSString *path = row[@"path"];
    NSString *name = row[@"name"];
    __weak typeof(self) weakSelf = self;
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    if (!isDirectory) {
        [actions addObject:[UIAction actionWithTitle:WQML(@"CONTAINERS_PREVIEW", @"预览")
                                               image:[UIImage systemImageNamed:@"eye"]
                                          identifier:nil handler:^(__unused UIAction *action) {
            [weakSelf previewFile:path name:name];
        }]];
    }
    [actions addObject:[UIAction actionWithTitle:isDirectory ? WQML(@"BROWSER_EXPORT_FOLDER", @"导出此文件夹")
                                                                      : WQML(@"BROWSER_EXPORT_ITEM", @"导出")
                                           image:[UIImage systemImageNamed:@"square.and.arrow.up"]
                                      identifier:nil handler:^(__unused UIAction *action) {
        [weakSelf exportPaths:@[path] names:@[name.length ? name : @"item"]];
    }]];
    [actions addObject:[UIAction actionWithTitle:WQML(@"CONTAINERS_COPY_PATH", @"复制路径")
                                           image:[UIImage systemImageNamed:@"doc.on.doc"]
                                      identifier:nil handler:^(__unused UIAction *action) {
        UIPasteboard.generalPasteboard.string = path;
    }]];
    return [UIMenu menuWithChildren:actions];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
    contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point
{
    if (tableView.isEditing || ![self rowAtIndexPath:indexPath]) return nil;
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                    previewProvider:nil
                                                     actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        return [self menuForRowAtIndexPath:indexPath];
    }];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    [lines addObject:WQML(@"BROWSER_FOOTER_READONLY", @"只读浏览：不会写入、删除或恢复共享容器里的内容。")];
    if (self.loadError.length) [lines addObject:self.loadError];
    NSString *hint = wq_permission_hint(self.path, NO);
    if (hint.length && self.loadError.length) [lines addObject:hint];
    return [lines componentsJoinedByString:@"\n"];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    if (!self.entries.count) return;
    if (tableView.isEditing) {
        [self updateNavigationItems];
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary<NSString *, id> *row = [self rowAtIndexPath:indexPath];
    if (!row) return;
    if ([row[@"dir"] boolValue]) {
        WQMContainerBrowserViewController *child =
            [[WQMContainerBrowserViewController alloc] initWithRootPath:row[@"path"] title:row[@"name"]];
        [self.navigationController pushViewController:child animated:YES];
        return;
    }
    [self previewFile:row[@"path"] name:row[@"name"]];
}

- (void)tableView:(UITableView *)tableView didDeselectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [self updateNavigationItems];
}

- (void)previewFile:(NSString *)path name:(NSString *)name
{
    [self.navigationController pushViewController:
        [[WQMFilePreviewViewController alloc] initWithFilePath:path name:name] animated:YES];
}

#pragma mark - Selection and export

- (void)setEditing:(BOOL)editing animated:(BOOL)animated
{
    [super setEditing:editing animated:animated];
    self.tableView.editing = editing;
    if (!editing) {
        for (NSIndexPath *indexPath in self.tableView.indexPathsForSelectedRows) {
            [self.tableView deselectRowAtIndexPath:indexPath animated:NO];
        }
    }
    [self updateNavigationItems];
}

- (void)updateNavigationItems
{
    BOOL editing = self.tableView.isEditing;
    if (!editing) {
        UIBarButtonItem *select = [[UIBarButtonItem alloc]
            initWithTitle:WQML(@"BROWSER_SELECT", @"选择") style:UIBarButtonItemStylePlain
                   target:self action:@selector(beginSelecting)];
        select.accessibilityIdentifier = @"container.browser.select";
        self.navigationItem.rightBarButtonItem = select;
        self.navigationItem.leftBarButtonItem = nil;
        return;
    }
    NSUInteger count = self.tableView.indexPathsForSelectedRows.count;
    UIBarButtonItem *export = [[UIBarButtonItem alloc]
        initWithTitle:count ? [NSString stringWithFormat:WQML(@"BROWSER_EXPORT_COUNT", @"导出 %lu 项"),
                               (unsigned long)count]
                            : WQML(@"BROWSER_EXPORT", @"导出")
                style:UIBarButtonItemStyleDone target:self action:@selector(exportSelection)];
    export.enabled = count > 0 && !self.exporting;
    export.accessibilityIdentifier = @"container.browser.export";
    self.navigationItem.rightBarButtonItem = export;
    UIBarButtonItem *cancel = [[UIBarButtonItem alloc]
        initWithTitle:WQML(@"BROWSER_CANCEL", @"取消") style:UIBarButtonItemStylePlain
               target:self action:@selector(endSelecting)];
    self.navigationItem.leftBarButtonItem = cancel;
    self.navigationItem.leftItemsSupplementBackButton = YES;
}

- (void)beginSelecting
{
    if (!self.entries.count) return;
    [self setEditing:YES animated:YES];
}

- (void)endSelecting
{
    [self setEditing:NO animated:YES];
}

- (void)exportSelection
{
    NSArray<NSIndexPath *> *indexes = self.tableView.indexPathsForSelectedRows;
    if (!indexes.count) return;
    NSMutableArray<NSString *> *paths = [NSMutableArray array];
    NSMutableArray<NSString *> *names = [NSMutableArray array];
    for (NSIndexPath *indexPath in [indexes sortedArrayUsingSelector:@selector(compare:)]) {
        NSDictionary<NSString *, id> *row = self.entries[(NSUInteger)indexPath.row];
        [paths addObject:row[@"path"]];
        [names addObject:row[@"name"]];
    }
    [self exportPaths:paths names:names];
}

- (NSString *)stagingRootForNames:(NSArray<NSString *> *)names
{
    NSDateFormatter *stamp = [NSDateFormatter new];
    stamp.dateFormat = @"yyyyMMdd-HHmmss";
    NSString *base = [NSString stringWithFormat:@"WQMDataExport-%@-%@", [stamp stringFromDate:NSDate.date],
                      names.count == 1 ? names.firstObject : @"selection"];
    base = [base stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:base];
    NSUInteger suffix = 2;
    while ([NSFileManager.defaultManager fileExistsAtPath:root]) {
        root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                [NSString stringWithFormat:@"%@-%lu", base, (unsigned long)suffix++]];
    }
    return root;
}

- (void)exportPaths:(NSArray<NSString *> *)paths names:(NSArray<NSString *> *)names
{
    if (!paths.count || self.exporting) return;
    if (![WQMLongOperationBanner startOperationWithTitle:WQML(@"BROWSER_EXPORTING", @"正在导出…")
                                                  status:names.firstObject
                                           cancelHandler:nil]) return;
    self.exporting = YES;
    NSString *root = [self stagingRootForNames:names];
    self.stagedRoot = root;
    [WQMLongOperationBanner.shared updateStatus:nil];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSFileManager *manager = NSFileManager.defaultManager;
        NSError *createError = nil;
        [manager createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:&createError];
        BOOL ok = createError == nil;
        NSString *firstFailure = createError.localizedDescription;
        NSUInteger index = 0;
        for (NSString *source in paths) {
            if (!ok) break;
            NSString *name = names[index++];
            NSString *destination = [root stringByAppendingPathComponent:name];
            struct stat st;
            BOOL exists = wq_stat(source, &st);
            if (!exists) { ok = NO; firstFailure = WQML(@"BROWSER_EXPORT_MISSING", @"源文件已不存在"); break; }
            if (S_ISDIR(st.st_mode)) {
                NSError *dirError = nil;
                [manager createDirectoryAtPath:destination withIntermediateDirectories:YES attributes:nil error:&dirError];
                if (dirError) { ok = NO; firstFailure = dirError.localizedDescription; break; }
                NSString *copyError = nil;
                ok = wq_copy_contents(source, destination, &copyError);
                if (!ok) firstFailure = copyError;
            } else {
                NSString *copyError = nil;
                ok = wq_copy_to_local(source, destination, &copyError);
                if (!ok) firstFailure = copyError;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [WQMLongOperationBanner.shared hide];
            self.exporting = NO;
            [self updateNavigationItems];
            if (!ok) {
                [self removeStagedRoot];
                UIAlertController *alert = [UIAlertController
                    alertControllerWithTitle:WQML(@"BROWSER_EXPORT_FAILED", @"导出失败")
                                     message:firstFailure ?: WQML(@"BROWSER_EXPORT_FAILED_DETAIL",
                                                                  @"复制没有完成，暂存内容已清理。")
                              preferredStyle:UIAlertControllerStyleAlert];
                [alert addAction:[UIAlertAction actionWithTitle:WQML(@"OK", @"确定")
                                                          style:UIAlertActionStyleDefault handler:nil]];
                [self presentViewController:alert animated:YES completion:nil];
                return;
            }
            [self presentShareForRoot:root];
        });
    });
}

- (void)presentShareForRoot:(NSString *)root
{
    NSURL *url = [NSURL fileURLWithPath:root isDirectory:YES];
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[url]
                                                                       applicationActivities:nil];
    share.popoverPresentationController.sourceView = self.navigationItem.rightBarButtonItem.customView ?: self.view;
    share.popoverPresentationController.sourceRect = self.view.bounds;
    share.completionWithItemsHandler = ^(UIActivityType type, BOOL completed, NSArray *items, NSError *error) {
        [self removeStagedRoot];
    };
    [self presentViewController:share animated:YES completion:nil];
}

- (void)removeStagedRoot
{
    NSString *root = self.stagedRoot;
    self.stagedRoot = nil;
    if (!root.length) return;
    if (![root.lastPathComponent hasPrefix:@"WQMDataExport-"]) return;
    [NSFileManager.defaultManager removeItemAtPath:root error:nil];
}

@end
