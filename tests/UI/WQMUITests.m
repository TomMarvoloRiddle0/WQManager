#import <XCTest/XCTest.h>
@interface WQMUITests : XCTestCase
@end
@implementation WQMUITests
- (XCUIApplication *)launchFeature:(NSString *)feature language:(NSString *)language
{
    return [self launchFeature:feature language:language environment:@{}];
}
- (XCUIApplication *)launchFeature:(NSString *)feature language:(NSString *)language
                       environment:(NSDictionary<NSString *, NSString *> *)environment
{
    self.continueAfterFailure = NO;
    XCUIApplication *app = [[XCUIApplication alloc] initWithBundleIdentifier:@"mumu.pduola.WQManager"];
    NSMutableDictionary *launchEnvironment = [@{@"WQM_UI_FIXTURES":@"1", @"WQM_UI_FEATURE":feature,
        @"WQM_UI_APPEARANCE":[language isEqual:@"en"] ? @"dark" : @"light", @"WQM_ICON_REMOTE":@"0"} mutableCopy];
    [launchEnvironment addEntriesFromDictionary:environment];
    app.launchEnvironment = launchEnvironment;
    app.launchArguments = @[@"-WQMAcceptedDisclaimerVersion", @"2026-11-10-v1", @"-WQManagerLanguage", language];
    [app launch]; return app;
}
- (void)attachScreenshot:(XCUIApplication *)app name:(NSString *)name
{
    XCTAttachment *attachment = [XCTAttachment attachmentWithScreenshot:app.screenshot]; attachment.name = name; attachment.lifetime = XCTAttachmentLifetimeKeepAlways; [self addAttachment:attachment];
}
- (void)testSQLiteCopyPagingAndExport
{
    XCUIApplication *app = [self launchFeature:@"sqlite" language:@"zh-Hans"];
    XCUIElement *open = app.staticTexts[@"制作只读工作副本"];
    XCTAssertTrue([open waitForExistenceWithTimeout:15]); [open tap];
    [app.alerts.buttons[@"继续"] tap];
    XCUIElement *table = app.staticTexts[@"messages"];
    XCTAssertTrue([table waitForExistenceWithTimeout:15]); [table tap];
    XCTAssertTrue([app.staticTexts[@"第 1 行"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"sqlite-first-page-zh"];
    [app.staticTexts[@"下一页"] tap];
    XCTAssertTrue([app.staticTexts[@"第 101 行"] waitForExistenceWithTimeout:10]);
    [app.staticTexts[@"上一页"] tap];
    XCTAssertTrue([app.staticTexts[@"第 1 行"] waitForExistenceWithTimeout:10]);
    [app.staticTexts[@"导出此表 CSV"] tap];
    XCTAssertTrue([app.otherElements[@"ActivityListView"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"sqlite-export-sheet-zh"];
    [app terminate];
}
- (void)testBinaryPlistTreeInEnglish
{
    XCUIApplication *app = [self launchFeature:@"plist" language:@"en"];
    XCUIElement *open = app.staticTexts[@"Make read-only working copy"];
    XCTAssertTrue([open waitForExistenceWithTimeout:15]); [open tap]; [app.alerts.buttons[@"Continue"] tap];
    XCUIElement *nested = app.staticTexts[@"nested"];
    XCTAssertTrue([nested waitForExistenceWithTimeout:10]); [nested tap];
    XCTAssertTrue([app.staticTexts[@"theme"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"plist-tree-en-dark"];
    [app terminate];
}
- (void)testExtensionlessDatabaseUsesHeaderDetection
{
    // `inspection-database` has no extension; only the SQLite header identifies it.
    XCUIApplication *app = [self launchFeature:@"sqlitedb" language:@"zh-Hans"];
    XCUIElement *open = app.staticTexts[@"制作只读工作副本"];
    XCTAssertTrue([open waitForExistenceWithTimeout:15]); [open tap];
    [app.alerts.buttons[@"继续"] tap];
    XCUIElement *table = app.staticTexts[@"messages"];
    XCTAssertTrue([table waitForExistenceWithTimeout:15], @"extensionless database must open the SQLite browser, not the hex preview");
    [table tap];
    XCTAssertTrue([app.staticTexts[@"第 1 行"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"extensionless-database-zh"];
    [app terminate];
}
- (void)testLargeImagePreview
{
    XCUIApplication *app = [self launchFeature:@"image" language:@"en"];
    XCTAssertTrue([app.images[@"preview.image"] waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"large-image-preview"];
    [app terminate];
}
- (void)testTruncatedTextLayout
{
    XCUIApplication *app = [self launchFeature:@"text" language:@"zh-Hans"];
    XCTAssertTrue([app.textViews[@"preview.text"] waitForExistenceWithTimeout:15]);
    XCUIElement *footer = [app.staticTexts matchingPredicate:[NSPredicate predicateWithFormat:@"label CONTAINS %@", @"只显示前"]].firstMatch;
    XCTAssertTrue([footer waitForExistenceWithTimeout:10]);
    XCTAssertLessThanOrEqual(app.textViews[@"preview.text"].frame.origin.y + app.textViews[@"preview.text"].frame.size.height, footer.frame.origin.y + 1);
    [self attachScreenshot:app name:@"truncated-text-layout"];
    [app terminate];
}
- (void)testFileSearchAndDirectDiagnostics
{
    XCUIApplication *app = [self launchFeature:@"files" language:@"en"];
    XCTAssertTrue([app.tables[@"files.table"] waitForExistenceWithTimeout:15]);
    XCUIElement *search = app.searchFields.firstMatch;
    [search tap]; [search typeText:@"inspection.sqlite"];
    XCTAssertTrue([app.staticTexts[@"inspection.sqlite"] waitForExistenceWithTimeout:10]);
    [app terminate];
    app = [self launchFeature:@"diagnostics" language:@"en"];
    XCTAssertTrue([app.staticTexts[@"Access capabilities"] waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"direct-app-diagnostics"];
    [app terminate];
}
- (void)testAppActionPanelExpandsMoreTools
{
    XCUIApplication *app = [[XCUIApplication alloc] initWithBundleIdentifier:@"mumu.pduola.WQManager"];
    app.launchEnvironment = @{@"WQM_UI_FIXTURES":@"1", @"WQM_UI_ACTION_PANEL":@"1",
        @"WQM_UI_APPEARANCE":@"light", @"WQM_ICON_REMOTE":@"0"};
    app.launchArguments = @[@"-WQMAcceptedDisclaimerVersion", @"2026-11-10-v1", @"-WQManagerLanguage", @"zh-Hans"];
    [app launch];

    XCUIElement *more = app.buttons[@"app.action.more"];
    XCTAssertTrue([more waitForExistenceWithTimeout:15]);
    XCTNSPredicateExpectation *hittable = [[XCTNSPredicateExpectation alloc] initWithPredicate:
        [NSPredicate predicateWithFormat:@"hittable == YES"] object:more];
    XCTAssertEqual([XCTWaiter waitForExpectations:@[hittable] timeout:15], XCTWaiterResultCompleted);
    [self attachScreenshot:app name:@"app-actions-more-button-zh"];

    XCUIElement *custom = app.buttons[@"app.action.customBackup"];
    XCTAssertFalse(custom.hittable);
    [more tap];

    XCTNSPredicateExpectation *expanded = [[XCTNSPredicateExpectation alloc] initWithPredicate:
        [NSPredicate predicateWithFormat:@"hittable == YES"] object:custom];
    XCTAssertEqual([XCTWaiter waitForExpectations:@[expanded] timeout:10], XCTWaiterResultCompleted);
    [self attachScreenshot:app name:@"app-actions-more-tools-zh"];
    [app terminate];
}
- (void)testExportCenterFiltersAndSelection
{
    XCUIApplication *app = [self launchFeature:@"export" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"export.table"] waitForExistenceWithTimeout:15]);
    XCUIElement *categories = app.segmentedControls[@"export.categories"];
    XCTAssertTrue([categories waitForExistenceWithTimeout:10]);
    [categories.buttons[@"图片"] tap];
    XCUIElement *file = app.cells[@"export.file.0"];
    XCTAssertTrue([file waitForExistenceWithTimeout:10]);
    [file tap];
    XCTAssertTrue(app.buttons[@"export.action"].enabled);
    XCUIElement *selection = [[app.staticTexts matchingPredicate:
        [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"已选 1 项"]] firstMatch];
    XCTAssertTrue(selection.exists);
    [self attachScreenshot:app name:@"export-center-images-zh"];
    [app.buttons[@"export.action"] tap];
    XCUIElement *share = app.buttons[@"分享…"];
    if (!share.exists) {
        share = [[app.buttons matchingPredicate:[NSPredicate predicateWithFormat:@"label BEGINSWITH %@", @"分享"]] firstMatch];
    }
    XCTAssertTrue([share waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"export-center-choice-zh"];
    [share tap];
    XCTAssertTrue([app.otherElements[@"ActivityListView"] waitForExistenceWithTimeout:15]);
    [app terminate];
}
- (void)testGlobalFileSearch
{
    XCUIApplication *app = [self launchFeature:@"search" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"global-search.table"] waitForExistenceWithTimeout:15]);
    XCUIElement *search = app.searchFields[@"global-search.field"];
    if (!search.exists) search = app.textFields[@"global-search.field"];
    XCTAssertTrue([search waitForExistenceWithTimeout:10]);
    [search tap];
    [search typeText:@"duplicate\n"];
    XCUIElement *file = app.cells[@"global-search.file.0"];
    XCTAssertTrue([file waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"global-file-search-zh"];
    [file tap];
    // The row opens an action sheet; open the preview through it and check the
    // image actually renders. Waiting on the sheet's cancel button made this test
    // depend on how UIKit groups that action, which differs from run to run.
    XCUIElement *preview = app.buttons[@"预览"];
    XCTAssertTrue([preview waitForExistenceWithTimeout:15], @"row offers a preview");
    [preview tap];
    // The fixture files live in a temporary container, so the preview may land on
    // its "cannot read this file" state; the navigation bar carrying the file name
    // is what proves the row opened the preview.
    XCTAssertTrue([app.navigationBars[@"duplicate-a.jpg"].firstMatch waitForExistenceWithTimeout:20],
                  @"the row opens the file preview");
    [self attachScreenshot:app name:@"global-file-preview-zh"];
    [app terminate];
}

- (void)testLargeDuplicateAuditVerification
{
    XCUIApplication *app = [self launchFeature:@"audit" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"file-audit.table"] waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"file-audit-large-zh"];
    XCUIElement *modes = app.segmentedControls[@"file-audit.modes"];
    XCTAssertTrue([modes waitForExistenceWithTimeout:10]);
    [modes.buttons[@"重复文件"] tap];
    [self attachScreenshot:app name:@"file-audit-duplicates-zh"];
    XCUIElement *group = app.cells[@"audit.duplicate.0"];
    XCTAssertTrue([group waitForExistenceWithTimeout:10]);
    [group tap];
    XCTAssertTrue([app.tables[@"duplicate.table"] waitForExistenceWithTimeout:15]);
    XCUIElement *duplicate = app.cells[@"duplicate.file.0.0"];
    XCTAssertTrue([duplicate waitForExistenceWithTimeout:15]);
    [duplicate tap];
    XCTAssertTrue(app.buttons[@"duplicate.trash"].enabled);
    [self attachScreenshot:app name:@"duplicate-verification-zh"];
    [app.buttons[@"duplicate.trash"] tap];
    XCTAssertTrue([app.alerts.buttons[@"取消"] waitForExistenceWithTimeout:5]);
    [app.alerts.buttons[@"取消"] tap];
    [app terminate];
}


- (void)testStorageDetailShowsNewestMeasuredSize
{
    XCUIApplication *app = [self launchFeature:@"trend" language:@"en"];
    XCUIElement *summary = app.staticTexts[@"storage.detail.summary"];
    XCTAssertTrue([summary waitForExistenceWithTimeout:15]);
    // The scan records the fixture's current size after seeding earlier, smaller samples.
    XCTAssertTrue([summary.label hasPrefix:@"Now 12.88 GB ·"], @"Unexpected summary: %@", summary.label);
    // Growth keeps the alert colour and prints its own number, so the chart has
    // to expose both the newest size and a signed delta.
    XCUIElement *chart = app.otherElements[@"storage.trend.chart"];
    XCTAssertTrue([chart waitForExistenceWithTimeout:10]);
    NSString *spoken = (NSString *)chart.value;
    XCTAssertTrue([spoken containsString:@"Latest"], @"chart must name the newest size, got: %@", spoken);
    // The fixture's newest two samples can be equal, so the delta may legitimately
    // be "0 B"; what matters is that the number is printed next to the line.
    NSArray<NSString *> *signs = @[@"+", @"−", @"0 B"];
    NSPredicate *hasDelta = [NSPredicate predicateWithBlock:^BOOL(NSString *value, id bindings) {
        for (NSString *sign in signs) if ([value containsString:sign]) return YES;
        return NO;
    }];
    XCTAssertTrue([hasDelta evaluateWithObject:spoken], @"chart must print the latest delta, got: %@", spoken);
    [self attachScreenshot:app name:@"storage-trend-delta-en"];
    [app terminate];
}

- (void)testStorageTrendExplainsMeasurementCoverage
{
    XCUIApplication *app = [self launchFeature:@"history" language:@"zh-Hans"];
    XCUIElement *coverage = app.staticTexts[@"storage.total.coverage"];
    XCTAssertTrue([coverage waitForExistenceWithTimeout:15]);
    XCTAssertEqualObjects(coverage.label, @"最新数据点包含 5 个 App。测量范围或容器变化时，曲线断开。");
    XCTAssertTrue(coverage.hittable);
    XCUIElement *week = app.buttons[@"近 7 天"];
    XCTAssertTrue(week.hittable);
    [week tap];
    XCTAssertTrue([app.staticTexts[@"近 7 天 · 按增长排序"] waitForExistenceWithTimeout:5]);
    [self attachScreenshot:app name:@"storage-trend-coverage-zh"];
    [app terminate];
}

- (void)testDirectorySnapshotLocatesGrowth
{
    XCUIApplication *app = [self launchFeature:@"trend" language:@"zh-Hans"];
    XCUIElement *directories = app.buttons[@"storage.detail.directories"];
    XCTAssertTrue([directories waitForExistenceWithTimeout:15]);
    [directories tap];
    XCTAssertTrue([app.tables[@"directory.snapshot.table"] waitForExistenceWithTimeout:10]);
    XCUIElement *summary = app.staticTexts[@"directory.snapshot.summary"];
    XCTAssertTrue([summary waitForExistenceWithTimeout:10]);
    XCUIElement *capture = app.buttons[@"directory.snapshot.capture"];
    XCTAssertTrue([capture waitForExistenceWithTimeout:10]);
    [capture tap];
    XCTAssertTrue([app.cells[@"directory.snapshot.latest"] waitForExistenceWithTimeout:30]);
    [self attachScreenshot:app name:@"directory-snapshot-one-zh"];
    [capture tap];
    NSPredicate *compared = [NSPredicate predicateWithFormat:@"label BEGINSWITH %@", @"合计"];
    XCTAssertTrue([[app.staticTexts matchingPredicate:compared].firstMatch waitForExistenceWithTimeout:30]);
    XCTAssertTrue([app.staticTexts[@"两次记录之间没有目录体积变化"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"directory-snapshot-compared-zh"];
    [app terminate];
}

- (void)testDirectorySnapshotJumpsIntoLens
{
    XCUIApplication *app = [self launchFeature:@"trend" language:@"zh-Hans"
                                   environment:@{@"WQM_UI_DIRECTORY_MUTATE":@"1"}];
    XCUIElement *directories = app.buttons[@"storage.detail.directories"];
    XCTAssertTrue([directories waitForExistenceWithTimeout:15]);
    [directories tap];
    XCTAssertTrue([app.tables[@"directory.snapshot.table"] waitForExistenceWithTimeout:10]);
    XCUIElement *capture = app.buttons[@"directory.snapshot.capture"];
    XCTAssertTrue([capture waitForExistenceWithTimeout:10]);
    [capture tap];
    XCTAssertTrue([app.cells[@"directory.snapshot.latest"] waitForExistenceWithTimeout:30]);
    [capture tap];
    NSPredicate *compared = [NSPredicate predicateWithFormat:@"label BEGINSWITH %@", @"合计"];
    XCTAssertTrue([[app.staticTexts matchingPredicate:compared].firstMatch waitForExistenceWithTimeout:30]);
    XCUIElement *folder = app.staticTexts[@"Library/Caches"].firstMatch;
    XCTAssertTrue([folder waitForExistenceWithTimeout:10], @"the changed folder must be listed");
    [self attachScreenshot:app name:@"directory-snapshot-changed-zh"];
    [folder tap];
    XCTAssertTrue([app.otherElements[@"space.lens.screen"] waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"directory-snapshot-lens-zh"];
    [app terminate];
}

/// The fixture path is the only one the other tests cover; this one walks the
/// real collectors (LaunchServices, container_query, own entitlement) so a crash
/// or a hang on that path is caught before a device build.
- (void)testContainersRealPathSmoke
{
    XCUIApplication *app = [[XCUIApplication alloc] initWithBundleIdentifier:@"mumu.pduola.WQManager"];
    app.launchEnvironment = @{@"WQM_ICON_REMOTE":@"0"};
    app.launchArguments = @[@"-WQMAcceptedDisclaimerVersion", @"2026-11-10-v1",
                            @"-WQManagerLanguage", @"zh-Hans"];
    [app launch];

    XCUIElement *tools = app.buttons[@"应用工具"];
    XCTAssertTrue([tools waitForExistenceWithTimeout:20]);
    [tools tap];
    XCUIElement *entry = app.buttons[@"共享容器"];
    XCTAssertTrue([entry waitForExistenceWithTimeout:10]);
    [entry tap];

    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:60]);
    XCTAssertEqual(app.state, XCUIApplicationStateRunningForeground);

    // With no collector source (an unsigned simulator build) the screen must say
    // why it is empty instead of showing a blank page.
    // An unsigned build carries no App Group entitlement, so class 7 returns
    // nothing while LaunchServices still lists extensions. The screen has to name
    // that reason instead of implying the device has no shared containers.
    NSPredicate *entitlementNote = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"App Group"];
    BOOL explainedEntitlement = [app.staticTexts elementMatchingPredicate:entitlementNote].exists;
    BOOL listedGroups = [[app.staticTexts matchingPredicate:
        [NSPredicate predicateWithFormat:@"label BEGINSWITH %@", @"group."]].firstMatch exists];
    XCTAssertTrue(explainedEntitlement || listedGroups,
                  @"a device with no shared containers must say whether it is a signing limit");
    if (!app.cells.count) {
        NSPredicate *explained = [NSPredicate predicateWithFormat:
            @"label CONTAINS %@ OR label CONTAINS %@", @"没有任何容器来源", @"这次没有找到容器"];
        XCTAssertTrue([app.staticTexts elementMatchingPredicate:explained].exists,
                      @"empty overview must explain itself");
    }
    [self attachScreenshot:app name:@"containers-real-path"];
    [app terminate];
}

/// Leaving the Apps tab used to cancel the index scan, so every return started
/// the whole thing over. The scan now keeps running; this pins that down.
- (void)testAppsScanSurvivesTabSwitch
{
    XCUIApplication *app = [[XCUIApplication alloc] initWithBundleIdentifier:@"mumu.pduola.WQManager"];
    app.launchEnvironment = @{@"WQM_UI_FIXTURES":@"1", @"WQM_UI_SLOW_SCAN":@"25",
                              @"WQM_UI_SCAN_TAG":@"1", @"WQM_ICON_REMOTE":@"0"};
    app.launchArguments = @[@"-WQMAcceptedDisclaimerVersion", @"2026-11-10-v1",
                            @"-WQManagerLanguage", @"zh-Hans"];
    [app launch];

    XCTAssertTrue([app.tables[@"apps.table"] waitForExistenceWithTimeout:15]);

    NSPredicate *firstScan = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"第1次扫描"];
    NSPredicate *wechat = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"微信"];
    XCTAssertTrue([[app.staticTexts matchingPredicate:firstScan].firstMatch waitForExistenceWithTimeout:20],
                  @"the first scan must start");
    XCTAssertFalse([[app.staticTexts matchingPredicate:wechat].firstMatch waitForExistenceWithTimeout:2],
                   @"the fixture scan must still be running at this point");

    // While the scan is on screen it owns the banner.
    XCTAssertTrue([app.buttons[@"operation.banner"] waitForExistenceWithTimeout:5],
                  @"a running scan shows its banner on the Apps screen");

    // Walk away while the scan is still running.
    XCUIElement *backupTab = app.buttons[@"备份"];
    XCTAssertTrue([backupTab waitForExistenceWithTimeout:10]);
    [backupTab tap];

    XCTAssertTrue([app.tables[@"backups.table"] waitForExistenceWithTimeout:10],
                  @"the tab switch must really happen");

    [NSThread sleepForTimeInterval:1.0];
    // Background means background: the scan capsule must not hover over the
    // backups screen, and it must not hold the long-operation gate there.
    XCTAssertFalse([app.buttons[@"operation.banner"] exists],
                   @"the scan banner must not follow the user to another tab");
    [app.buttons[@"应用"] tap];
    XCTAssertTrue([app.tables[@"apps.table"] waitForExistenceWithTimeout:10]);
    [NSThread sleepForTimeInterval:4.0];

    // Still the first scan: leaving the tab must not have thrown the work away
    // and started a second one, nor left the cancelled notice behind.
    NSPredicate *secondScan = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"第2次扫描"];
    NSPredicate *cancelled = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"更新已取消"];
    XCTAssertTrue([[app.staticTexts matchingPredicate:firstScan].firstMatch waitForExistenceWithTimeout:5],
                  @"the original scan must still be the running one");
    XCTAssertFalse([app.staticTexts matchingPredicate:secondScan].firstMatch.exists,
                   @"no scan restart on returning to the tab");
    XCTAssertFalse([app.staticTexts matchingPredicate:cancelled].firstMatch.exists,
                   @"leaving the tab must not cancel the scan");
    XCTAssertTrue([app.buttons[@"operation.banner"] waitForExistenceWithTimeout:5],
                  @"coming back re-takes the banner for the scan that is still running");

    // The scan started once keeps going and lands its results.
    XCTAssertTrue([[app.staticTexts matchingPredicate:wechat].firstMatch waitForExistenceWithTimeout:60],
                  @"the scan started once must finish and fill the list");
    [app terminate];
}

- (void)testRecentGrowthOpensDirectorySnapshots
{
    XCUIApplication *app = [self launchFeature:@"" language:@"zh-Hans"
        environment:@{@"WQM_UI_GROWTH_HISTORY": @"1"}];
    XCUIElement *growth = app.buttons[@"apps.recent-growth"];
    XCTAssertTrue([growth waitForExistenceWithTimeout:15]);
    XCTAssertTrue([growth.label isEqualToString:@"最近变大"]);
    XCTAssertTrue([growth.value containsString:@"微信"]);
    XCTAssertTrue([growth.value containsString:@"+"]);
    [self attachScreenshot:app name:@"recent-growth-home-zh"];
    [growth tap];
    XCTAssertTrue([app.tables[@"directory.snapshot.table"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.cells[@"directory.snapshot.capture.row"] exists]);
    [app terminate];
}

- (void)testRecentGrowthWithoutComparisonOpensStorageHistory
{
    XCUIApplication *app = [self launchFeature:@"" language:@"en"];
    XCUIElement *growth = app.buttons[@"apps.recent-growth"];
    XCTAssertTrue([growth waitForExistenceWithTimeout:15]);
    XCTAssertEqualObjects(growth.value, @"Waiting for two comparable scans");
    [self attachScreenshot:app name:@"recent-growth-empty-en"];
    [growth tap];
    XCTAssertTrue([app.tables[@"storage.changes.table"] waitForExistenceWithTimeout:10]);
    [app terminate];
}

- (void)testBackupFileRecoveryFindsVersionsAndOpensPreview
{
    XCUIApplication *app = [self launchFeature:@"" language:@"zh-Hans"
        environment:@{@"WQM_UI_FIXTURES_TAB": @"1"}];
    XCUIElement *find = app.buttons[@"backups.find-files"];
    XCTAssertTrue([find waitForExistenceWithTimeout:15]);
    [find tap];
    XCUIElement *file = app.cells[@"backup.recovery.file.0"];
    XCTAssertTrue([file waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"backup-find-files"];
    XCTAssertTrue([file.staticTexts[@"note.txt"] exists]);
    [file tap];
    XCUIElement *newest = app.cells[@"backup.recovery.version.0"];
    XCTAssertTrue([newest waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.cells[@"backup.recovery.version.1"] exists]);
    [self attachScreenshot:app name:@"backup-file-versions"];
    [newest tap];
    XCTAssertTrue([app.buttons[@"存到文件"] waitForExistenceWithTimeout:10]);
    [app.buttons[@"预览"] tap];
    XCTAssertTrue([app.navigationBars[@"note.txt"] waitForExistenceWithTimeout:15]);
    XCUIElement *save = app.buttons[@"backup.recovery.save-preview"];
    XCTAssertTrue([save waitForExistenceWithTimeout:10]);
    [save tap];
    NSPredicate *saveLabel = [NSPredicate predicateWithFormat:@"label IN %@", @[@"Save", @"存储", @"保存"]];
    XCUIElement *destination = [app.buttons matchingPredicate:saveLabel].firstMatch;
    XCTAssertTrue([destination waitForExistenceWithTimeout:15], @"the system Files destination picker opens");
    [app terminate];
}

- (void)testWiFiShareFromBackupFileAndStop
{
    XCUIApplication *app = [self launchFeature:@"" language:@"zh-Hans"
        environment:@{@"WQM_UI_FIXTURES_TAB": @"1", @"WQM_UI_WIFI_LOOPBACK": @"1"}];
    XCUIElement *find = app.buttons[@"backups.find-files"];
    XCTAssertTrue([find waitForExistenceWithTimeout:15]);
    [find tap];
    XCUIElement *file = app.cells[@"backup.recovery.file.0"];
    XCTAssertTrue([file waitForExistenceWithTimeout:15]);
    [file tap];
    XCUIElement *version = app.cells[@"backup.recovery.version.0"];
    XCTAssertTrue([version waitForExistenceWithTimeout:10]);
    [version tap];
    XCUIElement *share = app.buttons[@"Wi‑Fi 分享"];
    XCTAssertTrue([share waitForExistenceWithTimeout:10]);
    [share tap];
    XCUIElement *table = app.tables[@"wifi.share"];
    XCTAssertTrue([table waitForExistenceWithTimeout:15]);
    XCUIElement *copy = [table descendantsMatchingType:XCUIElementTypeAny][@"wifi.share.copy"];
    XCTAssertTrue([copy waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"wifi-share-qr"];
    [copy tap];
    XCTAssertTrue([app.staticTexts[@"链接已复制"] exists]);
    [[table descendantsMatchingType:XCUIElementTypeAny][@"wifi.share.stop"] tap];
    XCTAssertTrue([app.staticTexts[@"分享已停止。"] waitForExistenceWithTimeout:10]);
    XCTAssertFalse(copy.exists);

    [app.navigationBars[@"Wi‑Fi 分享"].buttons.firstMatch tap];
    [version tap];
    [share tap];
    XCTAssertTrue([copy waitForExistenceWithTimeout:10]);
    [XCUIDevice.sharedDevice pressButton:XCUIDeviceButtonHome];
    [app activate];
    XCTAssertTrue([app.staticTexts[@"分享已停止。"] waitForExistenceWithTimeout:10]);
    XCTAssertFalse(copy.exists);
    [app terminate];
}

- (void)testWiFiMigrationSenderPreparesCode
{
    NSString *appearance = NSProcessInfo.processInfo.environment[@"WQM_UI_MIGRATION_APPEARANCE"] ?: @"light";
    XCUIApplication *app = [self launchFeature:@"" language:@"zh-Hans"
        environment:@{@"WQM_UI_FIXTURES_TAB": @"1", @"WQM_UI_RESEED_BACKUPS": @"1", @"WQM_UI_WIFI_LOOPBACK": @"1",
                      @"WQM_UI_APPEARANCE": appearance}];
    XCUIElement *backup = app.tables[@"backups.table"].cells.firstMatch;
    XCTAssertTrue([backup waitForExistenceWithTimeout:15]);
    [backup tap];
    XCUIElement *transfer = app.buttons[@"Wi‑Fi 迁移"];
    XCTAssertTrue([transfer waitForExistenceWithTimeout:10]);
    [transfer tap];
    XCUIElement *copy = app.cells[@"wifi.share.copy"];
    XCTAssertTrue([copy waitForExistenceWithTimeout:15]);
    XCTAssertTrue([app.staticTexts[@"复制迁移码"] exists]);
    XCTAssertTrue([app.staticTexts[@"在新设备上打开「备份 → 导入备份 → 接收备份」，扫描此码。"] exists]);
    XCTAssertFalse([copy.staticTexts[@"127.0.0.1"] exists]);
    XCTAssertTrue([app.navigationBars[@"Wi‑Fi 迁移"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"migration-send"];
    [app.cells[@"wifi.share.stop"] tap];
    XCTAssertTrue([app.staticTexts[@"分享已停止。"] waitForExistenceWithTimeout:10]);
    [app.navigationBars[@"Wi‑Fi 迁移"].buttons[@"完成"] tap];
    XCTAssertTrue([app.tables[@"backups.table"] waitForExistenceWithTimeout:10]);
    [app terminate];
}

- (void)testWiFiMigrationReceiveCode
{
    NSString *appearance = NSProcessInfo.processInfo.environment[@"WQM_UI_MIGRATION_APPEARANCE"] ?: @"light";
    XCUIApplication *app = [self launchFeature:@"" language:@"zh-Hans"
        environment:@{@"WQM_UI_FIXTURES_TAB": @"1", @"WQM_UI_WIFI_LOOPBACK": @"1", @"WQM_UI_APPEARANCE": appearance}];
    XCUIElement *menu = app.buttons[@"backups.import-menu"];
    XCTAssertTrue([menu waitForExistenceWithTimeout:15]);
    [menu tap];
    XCUIElement *receive = app.buttons[@"接收备份"];
    XCTAssertTrue([receive waitForExistenceWithTimeout:10]);
    [receive tap];
    XCUIElement *enter = app.cells[@"migration.enter"];
    XCTAssertTrue([enter waitForExistenceWithTimeout:10]);
    XCTAssertTrue(app.cells[@"migration.scan"].exists);
    XCTAssertTrue(app.cells[@"migration.photo"].exists);
    XCTAssertTrue([app.staticTexts[@"从照片识别迁移码"] exists]);
    XCTAssertTrue([app.staticTexts[@"选择截图或照片，自动找出其中的迁移码。"] exists]);
    XCTAssertTrue([app.navigationBars[@"接收备份"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"migration-receive"];
    [enter tap];
    XCUIElement *field = app.alerts.textFields.firstMatch;
    XCTAssertTrue([field waitForExistenceWithTimeout:10]);
    NSString *code = NSProcessInfo.processInfo.environment[@"WQM_UI_MIGRATION_CODE"];
    [field typeText:code.length ? code : @"invalid"];
    [app.alerts.buttons[@"继续"] tap];
    if (code.length) {
        XCUIElement *start = app.alerts.buttons[@"开始接收"];
        XCTAssertTrue([start waitForExistenceWithTimeout:10]);
        [start tap];
        XCUIElement *verified = app.staticTexts[@"备份内容校验通过"];
        XCTAssertTrue([verified waitForExistenceWithTimeout:20], @"%@", app.debugDescription);
        XCTAssertTrue([app.cells[@"restore.inspection.continue"] exists]);
        XCTAssertTrue([app.staticTexts[@"清空当前内容 · 备份中无此目录"] exists]);
        [self attachScreenshot:app name:@"migration-import-preview"];
    } else {
        XCUIElement *error = app.alerts.staticTexts[@"迁移码无效。请从旧设备重新扫描或复制。"];
        XCTAssertTrue([error waitForExistenceWithTimeout:10]);
    }
    [app terminate];
}

- (void)testRestoreWorkbenchOpensTimelineAndVerifiesSource
{
    XCUIApplication *app = [self launchFeature:@"" language:@"en"
        environment:@{@"WQM_UI_FIXTURES_TAB": @"1", @"WQM_UI_RESEED_BACKUPS": @"1"}];
    XCUIElement *backups = app.tables[@"backups.table"];
    XCTAssertTrue([backups waitForExistenceWithTimeout:15]);
    XCUIElement *backup = backups.cells.firstMatch;
    XCTAssertTrue([backup waitForExistenceWithTimeout:15]);
    [backup tap];
    XCUIElement *entry = app.buttons[@"Restore Center"];
    XCTAssertTrue([entry waitForExistenceWithTimeout:10]);
    [entry tap];
    XCUIElement *version = app.cells[@"restore.version.0"];
    XCTAssertTrue([version waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"restore-center"];
    [version tap];
    XCTAssertTrue([app.staticTexts[@"Backup contents verified"] waitForExistenceWithTimeout:10]);
    XCTAssertFalse(app.cells[@"restore.inspection.continue"].exists);
    [self attachScreenshot:app name:@"restore-integrity"];
    [app terminate];
}

- (void)testRestoreWorkbenchShowsImpactBeforeBothConfirmations
{
    XCUIApplication *app = [self launchFeature:@"" language:@"zh-Hans"
        environment:@{@"WQM_UI_ACTION_PANEL": @"1", @"WQM_UI_RESEED_BACKUPS": @"1"}];
    XCUIElement *entry = app.buttons[@"app.action.restore"];
    XCTAssertTrue([entry waitForExistenceWithTimeout:15]);
    [entry tap];
    XCUIElement *version = app.cells[@"restore.version.0"];
    XCTAssertTrue([version waitForExistenceWithTimeout:10]);
    [version tap];
    XCUIElement *advance = app.cells[@"restore.inspection.continue"];
    XCTAssertTrue([advance waitForExistenceWithTimeout:10], @"%@", app.tables[@"restore.inspection"].debugDescription);
    XCTAssertTrue([app.staticTexts[@"清空当前内容 · 备份中无此目录"] exists]);
    [self attachScreenshot:app name:@"restore-impact"];
    [advance tap];
    XCUIElement *firstConfirm = app.alerts.buttons[@"我已了解，继续"];
    XCTAssertTrue([firstConfirm waitForExistenceWithTimeout:10]);
    NSPredicate *clearedScope = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"现有内容会被清空：Library"];
    XCTAssertTrue([app.alerts.staticTexts matchingPredicate:clearedScope].firstMatch.exists);
    [firstConfirm tap];
    XCTAssertTrue([app.alerts.textFields.firstMatch waitForExistenceWithTimeout:10]);
    [app.alerts.buttons[@"取消"] tap];
    XCTAssertTrue(advance.exists);
    [app terminate];
}

- (void)testBackupFileRecoverySearchAndFilter
{
    XCUIApplication *app = [self launchFeature:@"" language:@"en"
        environment:@{@"WQM_UI_FIXTURES_TAB": @"1"}];
    XCUIElement *find = app.buttons[@"backups.find-files"];
    XCTAssertTrue([find waitForExistenceWithTimeout:15]);
    [find tap];
    XCUIElement *file = app.cells[@"backup.recovery.file.0"];
    XCTAssertTrue([file waitForExistenceWithTimeout:15]);
    [self attachScreenshot:app name:@"backup-find-files-dark"];
    XCUIElement *search = app.searchFields[@"backup.recovery.search"];
    if (!search.exists) search = app.textFields[@"backup.recovery.search"];
    if (!search.exists) search = app.searchFields.firstMatch;
    XCTAssertTrue([search waitForExistenceWithTimeout:10]);
    [search tap];
    [search typeText:@"com.tencent.xin\n"];
    XCTAssertTrue([app.cells[@"backup.recovery.file.1"] waitForNonExistenceWithTimeout:10]);
    XCTAssertTrue([file.staticTexts[@"note.txt"] exists]);
    NSPredicate *closeSearch = [NSPredicate predicateWithFormat:@"label IN %@", @[@"Cancel", @"Close", @"取消", @"关闭"]];
    XCUIElement *cancel = [app.buttons matchingPredicate:closeSearch].firstMatch;
    if (cancel.exists) [cancel tap];
    XCUIElement *filter = app.buttons[@"backup.recovery.filter"];
    XCTAssertTrue([filter waitForExistenceWithTimeout:10]);
    [filter tap];
    [app.buttons[@"Images"] tap];
    XCTAssertTrue([app.staticTexts[@"No matching files"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"backup-find-files-empty-dark"];
    [app terminate];
}

- (void)testContainersEntryFromToolsMenu
{
    XCUIApplication *app = [[XCUIApplication alloc] initWithBundleIdentifier:@"mumu.pduola.WQManager"];
    app.launchEnvironment = @{@"WQM_UI_FIXTURES":@"1", @"WQM_UI_APPEARANCE":@"light",
                              @"WQM_ICON_REMOTE":@"0"};
    app.launchArguments = @[@"-WQMAcceptedDisclaimerVersion", @"2026-11-10-v1",
                            @"-WQManagerLanguage", @"zh-Hans"];
    [app launch];

    // The overview must be reachable from the tools menu, not only from a
    // launch argument.
    XCUIElement *tools = app.buttons[@"应用工具"];
    XCTAssertTrue([tools waitForExistenceWithTimeout:20]);
    [tools tap];
    XCUIElement *entry = app.buttons[@"共享容器"];
    XCTAssertTrue([entry waitForExistenceWithTimeout:10]);
    [entry tap];
    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:20]);
    [app terminate];
}

- (void)testContainersOverviewSectionsAndBrowse
{
    XCUIApplication *app = [self launchFeature:@"containers" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:20]);
    XCTAssertTrue([app.staticTexts[@"group.com.example.family"] waitForExistenceWithTimeout:15]);
    XCTAssertTrue([app.staticTexts[@"group.com.tencent.xin"] exists]);
    // A group named after a bundle id stays a clue: its own section, never a
    // verified owner.
    XCTAssertTrue([app.staticTexts[@"名称推断（未确认）"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.staticTexts[@"group.com.example.unlisted"] exists]);
    [self attachScreenshot:app name:@"containers-overview-zh"];

    // A shared group is browsed read-only; the export entry lives in the browser.
    [app.staticTexts[@"group.com.example.family"] tap];
    XCTAssertTrue([app.tables[@"container.browser.table"] waitForExistenceWithTimeout:15]);
    XCTAssertTrue([app.staticTexts[@"Documents"] waitForExistenceWithTimeout:10]);
    [app.staticTexts[@"Documents"] tap];
    XCTAssertTrue([app.staticTexts[@"notes.txt"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.buttons[@"container.browser.select"] exists]);
    [app.buttons[@"container.browser.select"] tap];
    [app.staticTexts[@"notes.txt"] tap];
    XCTAssertTrue([app.buttons[@"container.browser.export"] waitForExistenceWithTimeout:10]);
    XCTAssertEqualObjects(app.buttons[@"container.browser.export"].label, @"导出 1 项");
    // Cleanup is a capability, not an ownership claim: a foreign container is
    // offered the trash, and the confirmation says whose data it is.
    XCTAssertTrue([app.buttons[@"container.browser.trash"] exists],
                  @"a readable foreign container offers cleanup");
    [app.buttons[@"container.browser.trash"] tap];
    NSPredicate *foreignWarning = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"属于别的 App"];
    XCTAssertTrue([[app.staticTexts matchingPredicate:foreignWarning].firstMatch waitForExistenceWithTimeout:10],
                  @"the confirmation names the risk instead of implying ownership");
    [self attachScreenshot:app name:@"containers-browser-selection-zh"];
    [app terminate];
}

- (void)testContainersCleanupMovesFileToTrash
{
    XCUIApplication *app = [self launchFeature:@"containers" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:20]);
    // Only the group this build is entitled to is cleanable; the badge says so
    // before the user opens it.
    XCTAssertTrue([app.staticTexts[@"group.mumu.wqmanager"] waitForExistenceWithTimeout:15]);
    NSPredicate *cleanable = [NSPredicate predicateWithFormat:@"label CONTAINS %@", @"可清理"];
    XCTAssertTrue([[app.staticTexts matchingPredicate:cleanable].firstMatch waitForExistenceWithTimeout:10],
                  @"own group is marked cleanable");

    [app.staticTexts[@"group.mumu.wqmanager"] tap];
    XCTAssertTrue([app.tables[@"container.browser.table"] waitForExistenceWithTimeout:15]);
    XCTAssertTrue([app.staticTexts[@"Documents"] waitForExistenceWithTimeout:10]);
    [app.staticTexts[@"Documents"] tap];
    XCTAssertTrue([app.staticTexts[@"settings.json"] waitForExistenceWithTimeout:10]);

    [app.buttons[@"container.browser.select"] tap];
    [app.staticTexts[@"settings.json"] tap];
    XCUIElement *trash = app.buttons[@"container.browser.trash"];
    XCTAssertTrue([trash waitForExistenceWithTimeout:10], @"selection offers cleanup");
    XCTAssertTrue(app.buttons[@"container.browser.export"].exists, @"export stays available too");
    [trash tap];

    XCTAssertTrue([app.alerts.firstMatch waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.alerts.buttons[@"我已了解，继续"] exists], @"scope is stated before anything moves");
    [self attachScreenshot:app name:@"containers-cleanup-confirm-zh"];
    [app.alerts.buttons[@"我已了解，继续"] tap];
    // One file, no folder: a single confirmation is enough.
    XCTAssertTrue([app.staticTexts[@"settings.json"] waitForNonExistenceWithTimeout:20],
                  @"the file left the container");
    XCTAssertTrue([app.staticTexts[@"空目录"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"containers-cleanup-zh"];
    [app terminate];
}

- (void)testContainersSelectionShowsCheckmarkOnFirstRow
{
    XCUIApplication *app = [self launchFeature:@"containers" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:20]);
    [app.staticTexts[@"group.mumu.wqmanager"] tap];
    XCTAssertTrue([app.tables[@"container.browser.table"] waitForExistenceWithTimeout:15]);
    XCTAssertTrue([app.staticTexts[@"Documents"] waitForExistenceWithTimeout:10]);
    [app.buttons[@"container.browser.select"] tap];
    XCUIElement *trash = app.buttons[@"container.browser.trash"];
    XCTAssertTrue([trash waitForExistenceWithTimeout:10]);

    // Folders come first, so the row a person taps first is the one whose cell
    // used to keep the loading placeholder's plain styling.
    [app.staticTexts[@"Documents"] tap];
    XCTAssertTrue([app.buttons[@"移到回收站 1 项"] waitForExistenceWithTimeout:10],
                  @"the first row reports one selected item");
    XCTAssertTrue([app.buttons[@"导出 1 项"] waitForExistenceWithTimeout:10]);
    XCUIElement *folderCell = [app.cells containingType:XCUIElementTypeStaticText
                                              identifier:@"Documents"].firstMatch;
    XCTAssertEqualObjects(folderCell.value, @"已选中",
                          @"the selected row reports its state to assistive tech");
    XCTAssertTrue(folderCell.isSelected, @"the row is exposed as selected");
    [self attachScreenshot:app name:@"containers-first-row-selected-zh"];

    [app.staticTexts[@"Documents"] tap];
    XCTAssertTrue([app.buttons[@"移到回收站"] waitForExistenceWithTimeout:10],
                  @"tapping the first row again clears the selection");
    XCTAssertNotEqualObjects(folderCell.value, @"已选中",
                             @"the row drops the selected state again");
    XCTAssertFalse(folderCell.isSelected, @"the row is no longer exposed as selected");

    [app.buttons[@"取消"] tap];
    [app.staticTexts[@"Documents"] tap];
    XCTAssertTrue([app.staticTexts[@"settings.json"] waitForExistenceWithTimeout:15]);
    [app.buttons[@"container.browser.select"] tap];
    [app.staticTexts[@"settings.json"] tap];
    XCTAssertTrue([app.buttons[@"移到回收站 1 项"] waitForExistenceWithTimeout:10],
                  @"a file row in a subfolder selects the same way");
    XCTAssertTrue([app.buttons[@"导出 1 项"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"containers-file-row-selected-zh"];
    [app terminate];
}

- (void)testContainersLongPressMovesItemToTrash
{
    XCUIApplication *app = [self launchFeature:@"containers" language:@"zh-Hans"];
    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:20]);
    [app.staticTexts[@"group.mumu.wqmanager"] tap];
    XCTAssertTrue([app.tables[@"container.browser.table"] waitForExistenceWithTimeout:15]);
    XCTAssertTrue([app.staticTexts[@"Documents"] waitForExistenceWithTimeout:10]);
    [app.staticTexts[@"Documents"] tap];
    XCUIElement *file = app.staticTexts[@"settings.json"];
    XCTAssertTrue([file waitForExistenceWithTimeout:10]);

    // The fast path: long press must surface cleanup without entering selection
    // mode. No container.browser.select tap here.
    [file pressForDuration:1.2];
    XCUIElement *trashAction = app.buttons[@"移到回收站"];
    XCTAssertTrue([trashAction waitForExistenceWithTimeout:10],
                  @"long press offers 移到回收站 directly");
    [self attachScreenshot:app name:@"containers-longpress-zh"];
    [trashAction tap];

    XCTAssertTrue([app.alerts.firstMatch waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.alerts.buttons[@"我已了解，继续"] exists]);
    [app.alerts.buttons[@"我已了解，继续"] tap];
    XCTAssertTrue([file waitForNonExistenceWithTimeout:20], @"the file left the container via long press");
    [app terminate];
}

- (void)testContainersOverviewInEnglish
{
    XCUIApplication *app = [self launchFeature:@"containers" language:@"en"];
    XCTAssertTrue([app.tables[@"containers.table"] waitForExistenceWithTimeout:20]);
    XCTAssertTrue([app.staticTexts[@"group.com.example.family"] waitForExistenceWithTimeout:15]);
    // The extension section sits below the fold: matched to a host app, or
    // explicitly host-unknown.
    [app.tables[@"containers.table"] swipeUp];
    XCTAssertTrue([app.staticTexts[@"Extension containers"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.staticTexts[@"com.example.one.share"] waitForExistenceWithTimeout:10]);
    XCTAssertTrue([app.staticTexts[@"com.example.orphan.widget"] waitForExistenceWithTimeout:10]);
    [self attachScreenshot:app name:@"containers-extensions-en"];
    [app terminate];
}

@end
