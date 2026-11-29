//
//  WQMContainersViewController.m
//  WQManager
//

#import "WQMContainersViewController.h"
#import "WQMContainerBrowserViewController.h"
#import "WQMContainerOverview.h"
#import "WQMContainerOverviewService.h"
#import "WQMLanguageManager.h"
#import "WQMLongOperationBanner.h"
#import "WQMTheme.h"
#import "WQAccess.h"
#import "WQLaunchServices.h"

#import <math.h>

typedef NS_ENUM(NSInteger, WQMContainerSection) {
    WQMContainerSectionVerified = 0,
    WQMContainerSectionSuspected,
    WQMContainerSectionUnknown,
    WQMContainerSectionExtensions,
    WQMContainerSectionCount,
};

@interface WQMContainersViewController ()
@property (nonatomic, strong, nullable) WQMContainerOverview *overview;
@property (nonatomic, strong, nullable) WQMContainerOverviewResult *result;
@property (nonatomic, copy) NSArray<NSArray<WQMContainerEntry *> *> *sections;
@property (nonatomic, strong, nullable) WQScanCancellation *cancellation;
@property (nonatomic) BOOL loading;
@property (nonatomic) CGFloat lastHeaderWidth;
@property (nonatomic, strong, nullable) UIView *summaryHeader;
@end

@implementation WQMContainersViewController

- (instancetype)init
{
    if ((self = [super initWithStyle:UITableViewStyleInsetGrouped])) { }
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.title = WQML(@"CONTAINERS_TITLE", @"共享容器");
    self.tableView.backgroundColor = WQMTheme.canvasColor;
    self.view.tintColor = WQMTheme.accentColor;
    self.tableView.accessibilityIdentifier = @"containers.table";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 64;
    self.tableView.sectionFooterHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedSectionFooterHeight = 44;

    UIRefreshControl *refresh = [UIRefreshControl new];
    refresh.tintColor = WQMTheme.accentColor;
    [refresh addTarget:self action:@selector(reload) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh target:self action:@selector(reload)];

    [self reload];
}

- (void)viewWillDisappear:(BOOL)animated
{
    [super viewWillDisappear:animated];
    if (self.isMovingFromParentViewController) [self.cancellation cancel];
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

#pragma mark - Loading

- (void)reload
{
    if (self.loading) return;
    self.loading = YES;
    WQScanCancellation *cancellation = [WQScanCancellation new];
    self.cancellation = cancellation;
    if (![WQMLongOperationBanner startOperationWithTitle:WQML(@"CONTAINERS_LOADING", @"正在读取容器…")
                                                  status:nil
                                           cancelHandler:^{ [cancellation cancel]; }]) {
        self.loading = NO;
        [self.refreshControl endRefreshing];
        return;
    }
    WQMContainerOverviewService *service = [WQMContainerOverviewService new];
    [service buildWithCancellation:cancellation progress:^(NSString *stage) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [WQMLongOperationBanner.shared updateStatus:[self statusTextForStage:stage]];
        });
    } completion:^(WQMContainerOverviewResult *result) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [WQMLongOperationBanner.shared hide];
            if (self.cancellation != cancellation) return;
            self.loading = NO;
            [self.refreshControl endRefreshing];
            if (result.cancelled) return;
            self.result = result;
            self.overview = result.overview;
            [self rebuildSections];
            [self.tableView reloadData];
            [self updateHeader];
        });
    }];
}

- (NSString *)statusTextForStage:(NSString *)stage
{
    if ([stage isEqualToString:@"launchservices"]) return WQML(@"CONTAINERS_STAGE_APPS", @"正在读取 App 与扩展列表…");
    if ([stage isEqualToString:@"query"]) return WQML(@"CONTAINERS_STAGE_QUERY", @"正在查询共享容器…");
    if ([stage isEqualToString:@"identify"]) return WQML(@"CONTAINERS_STAGE_IDENTIFY", @"正在确认容器标识…");
    if ([stage isEqualToString:@"measure"]) return WQML(@"CONTAINERS_STAGE_MEASURE", @"正在统计共享容器大小…");
    return nil;
}

- (void)rebuildSections
{
    WQMContainerOverview *overview = self.overview;
    if (!overview) { self.sections = @[]; return; }
    NSMutableArray<WQMContainerEntry *> *verified = [NSMutableArray array];
    [verified addObjectsFromArray:[overview entriesOfKind:WQMContainerKindSharedGroup
                                                ownership:WQMContainerOwnershipVerified]];
    [verified addObjectsFromArray:[overview entriesOfKind:WQMContainerKindSharedGroup
                                                ownership:WQMContainerOwnershipShared]];
    self.sections = @[
        verified,
        [overview entriesOfKind:WQMContainerKindSharedGroup ownership:WQMContainerOwnershipSuspected],
        [overview entriesOfKind:WQMContainerKindSharedGroup ownership:WQMContainerOwnershipUnknown],
        [overview entriesOfKind:WQMContainerKindExtension],
    ];
}

#pragma mark - Header

- (void)updateHeader
{
    WQMContainerOverview *overview = self.overview;
    if (!overview) return;
    CGFloat width = self.tableView.bounds.size.width;
    if (width <= 0) return;

    UILabel *total = [UILabel new];
    total.font = WQMTheme.displayNumberFont;
    total.adjustsFontForContentSizeCategory = YES;
    total.textColor = WQMTheme.textPrimaryColor;
    total.text = WQMFormatBytes([overview knownBytesOfKind:WQMContainerKindSharedGroup]);

    UILabel *caption = [UILabel new];
    caption.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
    caption.adjustsFontForContentSizeCategory = YES;
    caption.textColor = WQMTheme.textSecondaryColor;
    caption.numberOfLines = 0;

    NSUInteger groupCount = [overview entriesOfKind:WQMContainerKindSharedGroup].count;
    NSUInteger extensionCount = [overview entriesOfKind:WQMContainerKindExtension].count;
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    // "零个共享容器" is a signing fact here, not an empty device: without the
    // App Group entitlement container_query returns nothing, while extension
    // containers still come from LaunchServices. Say it instead of implying the
    // device has no shared containers.
    if (!self.loading && !self.result.appGroupEntitled) {
        // Name the groups iOS actually handed over: an empty list means the
        // signer dropped the key, a list with another identifier means the
        // profile carried a different App Group. Both look like "0 containers".
        NSString *groups = self.result.entitlementGroups.count
            ? [self.result.entitlementGroups componentsJoinedByString:@", "]
            : WQML(@"CONTAINERS_NO_APP_GROUP_NONE", @"无");
        [lines addObject:[NSString stringWithFormat:
                          WQML(@"CONTAINERS_NO_APP_GROUP",
                               @"本构建没有可用的 App Group，所以列不出共享容器，其他 App 的数据也读不到。系统给这个 App 的 App Group：%@。签名时保留 group.mumu.wqmanager 后重装即可。"),
                          groups]];
    }
    [lines addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_SUMMARY", @"共享容器 %lu 个 · 扩展 %lu 个"),
                      (unsigned long)groupCount, (unsigned long)extensionCount]];
    NSMutableArray<NSString *> *sources = [NSMutableArray array];
    if (self.result.sources & WQMContainerSourceOwnEntitlement) {
        [sources addObject:WQML(@"CONTAINERS_SOURCE_OWN", @"本机授权")];
    }
    if (self.result.sources & WQMContainerSourceContainerQuery) {
        [sources addObject:WQML(@"CONTAINERS_SOURCE_QUERY", @"容器查询")];
    }
    if (self.result.sources & WQMContainerSourceLaunchServices) {
        [sources addObject:WQML(@"CONTAINERS_SOURCE_LS", @"LaunchServices")];
    }
    if (sources.count) {
        [lines addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_SOURCES", @"来源：%@"),
                          [sources componentsJoinedByString:@" + "]]];
    }
    if (self.result.truncatedGroups) {
        [lines addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_TRUNCATED", @"容器太多，只列出前 %lu 个"),
                          (unsigned long)400]];
    }
    if (overview.unknownSizeCount) {
        [lines addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_UNKNOWN_SIZE_COUNT", @"%lu 个容器大小未知"),
                          (unsigned long)overview.unknownSizeCount]];
    }
    if (overview.unreadableCount) {
        [lines addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_UNREADABLE_COUNT", @"%lu 个容器无法读取"),
                          (unsigned long)overview.unreadableCount]];
    }
    caption.text = [lines componentsJoinedByString:@"\n"];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[total, caption]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 4;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *container = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 1)];
    [container addSubview:stack];
    CGFloat inset = 20;
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:container.leadingAnchor constant:inset],
        [stack.trailingAnchor constraintEqualToAnchor:container.trailingAnchor constant:-inset],
        [stack.topAnchor constraintEqualToAnchor:container.topAnchor constant:8],
        [stack.bottomAnchor constraintEqualToAnchor:container.bottomAnchor constant:-10],
    ]];
    CGSize size = [container systemLayoutSizeFittingSize:CGSizeMake(width, 0)
                              withHorizontalFittingPriority:UILayoutPriorityRequired
                                    verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    container.frame = CGRectMake(0, 0, width, size.height);
    self.tableView.tableHeaderView = container;
    self.summaryHeader = container;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
    if (!self.overview) return 0;
    return WQMContainerSectionCount;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
    return self.sections[(NSUInteger)section].count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
    switch ((WQMContainerSection)section) {
        case WQMContainerSectionVerified:
            return self.sections[section].count ? WQML(@"CONTAINERS_SECTION_VERIFIED", @"已验证归属") : nil;
        case WQMContainerSectionSuspected:
            return self.sections[section].count ? WQML(@"CONTAINERS_SECTION_SUSPECTED", @"名称推断（未确认）") : nil;
        case WQMContainerSectionUnknown:
            return self.sections[section].count ? WQML(@"CONTAINERS_SECTION_UNKNOWN", @"归属未知") : nil;
        case WQMContainerSectionExtensions:
            return self.sections[section].count ? WQML(@"CONTAINERS_SECTION_EXTENSIONS", @"扩展容器") : nil;
        default:
            return nil;
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
    WQMContainerOverview *overview = self.overview;
    if (section == WQMContainerSectionVerified && !overview.entries.count && !self.loading) {
        return [self emptyExplanation];
    }
    switch ((WQMContainerSection)section) {
        case WQMContainerSectionVerified:
            if (!self.sections[section].count) return nil;
            return WQML(@"CONTAINERS_FOOTER_VERIFIED",
                        @"本机自己的 App Group 由签名授权确认；带扩展的关联按 bundle id 层级确认。这里只统计共享容器本身，同一容器不会重复计入。");
        case WQMContainerSectionSuspected:
            if (!self.sections[section].count) return nil;
            return WQML(@"CONTAINERS_FOOTER_SUSPECTED",
                        @"group.<bundle id> 只是命名习惯，系统没有声明成员关系。这里仅显示线索，不计入任何 App 的归属。");
        case WQMContainerSectionUnknown:
            if (!self.sections[section].count) return nil;
            return WQML(@"CONTAINERS_FOOTER_UNKNOWN",
                        @"非越狱设备上读不到其他 App 的 entitlements，共享容器也只会报告自己的 group id，因此成员关系没有可读来源。这些容器按身份去重统计，归属保持未知。写入与恢复另行评估。");
        case WQMContainerSectionExtensions:
            if (!self.sections[section].count) return nil;
            return WQML(@"CONTAINERS_FOOTER_EXTENSIONS",
                        @"扩展与主 App 的关联按 bundle id 层级验证，取最长匹配；宿主 App 不在列表中时保持未知。");
        default:
            break;
    }
    return nil;
}

/// Why the list is empty. A collector that produced no source at all is not the
/// same as one that looked and found nothing, so both are spelled out.
- (NSString *)emptyExplanation
{
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (!self.result.sources) {
        [lines addObject:WQML(@"CONTAINERS_NO_SOURCE",
                              @"没有任何容器来源可用：LaunchServices 数据库与容器查询都没有返回结果。调试构建未带签名授权时，本机 App Group 也不可见。")];
    } else {
        [lines addObject:WQML(@"CONTAINERS_EMPTY_DETAIL",
                              @"这次没有找到容器。扩展与 App 列表来自 LaunchServices 数据库，共享容器来自容器管理器查询。")];
    }
    return [lines componentsJoinedByString:@"\n"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
    static NSString *identifier = @"container";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        cell.backgroundColor = WQMTheme.surfaceColor;
        cell.textLabel.adjustsFontForContentSizeCategory = YES;
        cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
        cell.detailTextLabel.numberOfLines = 0;
    }
    WQMContainerEntry *entry = [self entryAtIndexPath:indexPath];
    if (!entry) return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    BOOL extension = entry.kind == WQMContainerKindExtension;
    NSString *displayName = entry.identifier.length ? wq_display_name(entry.identifier) : nil;
    cell.textLabel.text = extension ? (displayName ?: entry.identifier ?: entry.path)
                                    : (entry.identifier ?: entry.path);
    cell.textLabel.font = extension
        ? [UIFont preferredFontForTextStyle:UIFontTextStyleBody]
        : [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightSemibold];
    cell.textLabel.textColor = WQMTheme.textPrimaryColor;
    cell.textLabel.numberOfLines = 2;

    NSMutableArray<NSString *> *details = [NSMutableArray array];
    [details addObject:[self sizeTextForEntry:entry]];
    if (extension) {
        if (entry.owners.count) {
            NSMutableArray *names = [NSMutableArray array];
            for (NSString *owner in entry.owners) [names addObject:wq_display_name(owner) ?: owner];
            [details addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_ROW_HOST", @"宿主 App：%@"),
                                [names componentsJoinedByString:@", "]]];
        } else {
            [details addObject:WQML(@"CONTAINERS_ROW_HOST_UNKNOWN", @"宿主 App 未找到")];
        }
        if (displayName && entry.identifier.length) [details addObject:entry.identifier];
    } else if (entry.ownership == WQMContainerOwnershipShared) {
        NSMutableArray *names = [NSMutableArray array];
        for (NSString *owner in entry.owners) [names addObject:wq_display_name(owner) ?: owner];
        [details addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_ROW_SHARED", @"多 App 共用：%@"),
                            [names componentsJoinedByString:@", "]]];
    } else if (entry.ownership == WQMContainerOwnershipVerified) {
        [details addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_ROW_OWNER", @"归属：%@"),
                            wq_display_name(entry.owners.firstObject) ?: entry.owners.firstObject]];
    } else if (entry.ownership == WQMContainerOwnershipSuspected) {
        [details addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_ROW_HINT", @"名称指向：%@（未确认）"),
                            wq_display_name(entry.owners.firstObject) ?: entry.owners.firstObject]];
    } else {
        [details addObject:WQML(@"CONTAINERS_ROW_OWNER_UNKNOWN", @"归属未知")];
        NSString *reason = [self reasonTextForEntry:entry];
        if (reason.length) [details addObject:reason];
    }
    if (entry.ownBuild) [details addObject:WQML(@"CONTAINERS_OWN_BADGE", @"本机 App")];
    if ([self canCleanupEntry:entry]) {
        [details addObject:entry.ownBuild
            ? WQML(@"CONTAINERS_CLEANABLE_BADGE", @"可清理")
            : WQML(@"CONTAINERS_CLEANABLE_SHARED_BADGE", @"可清理（别人的）")];
    }
    if (entry.identityConflict) [details addObject:WQML(@"CONTAINERS_CONFLICT_BADGE", @"标识冲突")];
    if (entry.duplicateIdentifier) {
        [details addObject:[NSString stringWithFormat:WQML(@"CONTAINERS_DUPLICATE_BADGE", @"同一标识出现在 %lu 个容器"),
                            (unsigned long)entry.duplicateContainerCount]];
    }
    if (entry.probed && !entry.readable) {
        [details addObject:WQML(@"CONTAINERS_ROW_UNREADABLE", @"无法读取")];
    }

    cell.detailTextLabel.text = [details componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = WQMTheme.textSecondaryColor;
    cell.accessoryType = entry.readable ? UITableViewCellAccessoryDisclosureIndicator : UITableViewCellAccessoryNone;
    cell.accessibilityIdentifier = [NSString stringWithFormat:@"containers.row.%ld.%ld",
                                    (long)indexPath.section, (long)indexPath.row];
    cell.accessibilityHint = entry.readable ? WQML(@"CONTAINERS_BROWSE", @"只读浏览") : nil;

    return cell;
}

/// Actions are exposed through a context menu instead of a swipe so the row
/// keeps a single tap target for browsing.
- (UIMenu *)menuForEntry:(WQMContainerEntry *)entry
{
    NSString *path = entry.path;
    NSString *title = entry.identifier ?: path.lastPathComponent;
    __weak typeof(self) weakSelf = self;
    NSMutableArray<UIAction *> *actions = [NSMutableArray array];
    if (entry.readable) {
        NSString *open = [self canCleanupEntry:entry]
            ? WQML(@"CONTAINERS_BROWSE_CLEANABLE", @"浏览（可清理）")
            : WQML(@"CONTAINERS_BROWSE", @"只读浏览");
        [actions addObject:[UIAction actionWithTitle:open
                                               image:[UIImage systemImageNamed:@"folder"]
                                          identifier:nil
                                             handler:^(__unused UIAction *action) {
            [weakSelf openBrowserForEntry:entry title:title];
        }]];
    }
    [actions addObject:[UIAction actionWithTitle:WQML(@"CONTAINERS_COPY_PATH", @"复制路径")
                                           image:[UIImage systemImageNamed:@"doc.on.doc"]
                                      identifier:nil
                                         handler:^(__unused UIAction *action) {
        UIPasteboard.generalPasteboard.string = path;
    }]];
    return [UIMenu menuWithChildren:actions];
}

- (UIContextMenuConfiguration *)tableView:(UITableView *)tableView
    contextMenuConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath point:(CGPoint)point
{
    if (indexPath.section >= (NSInteger)self.sections.count) return nil;
    NSArray<WQMContainerEntry *> *rows = self.sections[(NSUInteger)indexPath.section];
    if (indexPath.row < 0 || (NSUInteger)indexPath.row >= rows.count) return nil;
    WQMContainerEntry *entry = rows[(NSUInteger)indexPath.row];
    return [UIContextMenuConfiguration configurationWithIdentifier:nil
                                                    previewProvider:nil
                                                     actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        return [self menuForEntry:entry];
    }];
}


- (NSString *)sizeTextForEntry:(WQMContainerEntry *)entry
{
    if (entry.sizeKnown) return WQMFormatBytes(entry.sizeBytes);
    if (!entry.probed || !entry.readable) return WQML(@"CONTAINERS_SIZE_UNREADABLE", @"大小未统计");
    if (entry.sizeBytes > 0) {
        return [NSString stringWithFormat:WQML(@"CONTAINERS_SIZE_AT_LEAST", @"至少 %@"),
                WQMFormatBytes(entry.sizeBytes)];
    }
    return WQML(@"CONTAINERS_SIZE_UNKNOWN", @"大小未知");
}

- (NSString *)reasonTextForEntry:(WQMContainerEntry *)entry
{
    switch (entry.unknownReason) {
        case WQMContainerUnknownReasonNoMembershipSource:
            return WQML(@"CONTAINERS_REASON_NO_SOURCE", @"系统没有可读的成员关系来源");
        case WQMContainerUnknownReasonHostAppMissing:
            return WQML(@"CONTAINERS_REASON_HOST_MISSING", @"宿主 App 的容器不在列表中");
        case WQMContainerUnknownReasonIdentifierUnavailable:
            return WQML(@"CONTAINERS_REASON_NO_ID", @"容器没有报告标识");
        case WQMContainerUnknownReasonIdentityConflict:
            return WQML(@"CONTAINERS_REASON_CONFLICT", @"同一路径出现两个标识");
        default:
            return nil;
    }
}

- (WQMContainerEntry *)entryAtIndexPath:(NSIndexPath *)indexPath
{
    if (indexPath.section < 0 || (NSUInteger)indexPath.section >= self.sections.count) return nil;
    NSArray<WQMContainerEntry *> *rows = self.sections[(NSUInteger)indexPath.section];
    if (indexPath.row < 0 || (NSUInteger)indexPath.row >= rows.count) return nil;
    return rows[(NSUInteger)indexPath.row];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    WQMContainerEntry *entry = [self entryAtIndexPath:indexPath];
    if (!entry) return;
    [self openBrowserForEntry:entry title:entry.identifier ?: entry.path.lastPathComponent];
}

/// Cleanup is offered only for the shared group this build is entitled to: the
/// Cleanup needs a container this process can actually read; write access was
/// measured on device (a foreign group accepted a create-plus-unlink probe), so
/// gating on ownership alone would hide a capability that exists. The warning in
/// the browser carries the risk instead: the owner of a foreign group is
/// unprovable and the other app loses the files immediately.
- (BOOL)canCleanupEntry:(WQMContainerEntry *)entry
{
    return entry != nil && entry.kind == WQMContainerKindSharedGroup && entry.readable;
}

- (void)openBrowserForEntry:(WQMContainerEntry *)entry title:(NSString *)title
{
    if (![self canCleanupEntry:entry] && !entry.readable) {
        [self presentUnreadable:title];
        return;
    }
    WQMContainerBrowserViewController *browser =
        [[WQMContainerBrowserViewController alloc] initWithRootPath:entry.path title:title];
    // Read the capability from the entry we already hold: looking the container up
    // again by path missed the fixture container and silently disabled cleanup.
    browser.cleanupAllowed = [self canCleanupEntry:entry];
    browser.foreignContainer = !entry.ownBuild;
    [self.navigationController pushViewController:browser animated:YES];
}

- (void)presentUnreadable:(NSString *)title
{
    UIAlertController *alert = [UIAlertController
        alertControllerWithTitle:title
                         message:WQML(@"CONTAINERS_UNREADABLE_ALERT",
                                      @"这个容器当前无法读取。App 未运行或系统收回了访问权限时会出现这种情况；这里不会尝试写入。")
                  preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:WQML(@"OK", @"确定")
                                              style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
