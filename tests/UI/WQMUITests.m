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
    XCTAssertTrue([app.buttons[@"预览"] waitForExistenceWithTimeout:5]);
    XCUIElement *close = app.buttons[@"关闭"];
    if (!close.exists) close = app.buttons[@"取消"];
    XCTAssertTrue([close waitForExistenceWithTimeout:5]);
    [close tap];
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
@end
