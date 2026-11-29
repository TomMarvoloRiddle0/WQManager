//
//  WQMContainerOverviewService.m
//  WQManager
//

#import "WQMContainerOverviewService.h"
#import "WQAccessSafety.h"
#import "WQLaunchServices.h"

#import <Security/Security.h>

// SecTask is not in the public SDK headers; WQAccess.m declares the same pair.
typedef struct __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task, CFStringRef entitlement, CFErrorRef *error);

/// Per container, not per device: a shared group can be several gigabytes, and
/// the overview is an inventory, not an audit. Anything larger is reported as a
/// lower bound instead of a wrong number.
static const unsigned long WQMContainerMeasureMaxEntries = 200000;
static const double WQMContainerMeasureMaxSeconds = 12.0;
// Extensions are normally small. Giving each of them the full shared-container
// budget would freeze the screen on a device with a dozen of them.
static const unsigned long WQMContainerExtensionMeasureMaxEntries = 60000;
static const double WQMContainerExtensionMeasureMaxSeconds = 4.0;

// Reads the groups iOS actually granted this build. `wq_app_group()` answers a
// related question (does one of them resolve to a folder); this one is what the
// screen prints when the answer is no, so the reason is visible instead of
// "0 containers".
static NSArray<NSString *> *WQMEntitlementGroupIdentifiers(void)
{
#if TARGET_OS_IOS
    SecTaskRef task = SecTaskCreateFromSelf(kCFAllocatorDefault);
    if (!task) return @[];
    CFErrorRef error = NULL;
    id groups = CFBridgingRelease(SecTaskCopyValueForEntitlement(
        task, CFSTR("com.apple.security.application-groups"), &error));
    if (error) CFRelease(error);
    CFRelease(task);
    if (![groups isKindOfClass:NSArray.class]) return @[];
    NSMutableArray<NSString *> *identifiers = [NSMutableArray array];
    for (id group in (NSArray *)groups) {
        if ([group isKindOfClass:NSString.class] && [group length]) [identifiers addObject:group];
    }
    return identifiers;
#else
    return @[];
#endif
}

@interface WQMContainerOverviewResult ()
@property (nonatomic, strong) WQMContainerOverview *overview;
@property (nonatomic) WQMContainerSource sources;
@property (nonatomic) BOOL cancelled;
@property (nonatomic) BOOL appGroupEntitled;
@property (nonatomic, copy) NSArray<NSString *> *entitlementGroups;
@property (nonatomic) NSUInteger limitedSizeCount;
@property (nonatomic, copy, nullable) NSString *failureText;
@end

@implementation WQMContainerOverviewResult

- (instancetype)init
{
    if ((self = [super init])) {
        _overview = [WQMContainerOverviewBuilder.new build];
    }
    return self;
}

@end

#if DEBUG
// Synthetic containers for the simulator: no real App Group container can be
// read there, and the overview UI still has to show every ownership state.
static void WQMWriteFixtureFile(NSString *path, NSString *text)
{
    [NSFileManager.defaultManager createFileAtPath:path
                                          contents:[text dataUsingEncoding:NSUTF8StringEncoding]
                                        attributes:nil];
}

static NSDictionary<NSString *, NSString *> *WQMSeedContainerOverviewFixtures(void)
{
    NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:@"WQMContainersFixture"];
    NSFileManager *manager = NSFileManager.defaultManager;
    NSArray<NSString *> *folders = @[
        @"own/Documents", @"own/Library/Caches",
        @"family/Documents", @"family/Library/Preferences", @"family/tmp",
        @"appxin/Documents", @"appxin/share/Documents",
    ];
    for (NSString *folder in folders) {
        [manager createDirectoryAtPath:[root stringByAppendingPathComponent:folder]
           withIntermediateDirectories:YES attributes:nil error:NULL];
    }
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"own/Documents/settings.json"],
                        @"{\"version\": 1, \"shared\": false}\n");
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"own/Library/Caches/index.cache"], @"cache\n");
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"family/Documents/plan.db"], @"family data\n");
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"family/Documents/notes.txt"], @"shared by two apps\n");
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"family/Library/Preferences/group.com.example.family.plist"], @"prefs\n");
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"family/tmp/upload.part"], @"partial\n");
    WQMWriteFixtureFile([root stringByAppendingPathComponent:@"appxin/share/Documents/export.log"], @"extension export\n");
    return @{
        @"own": [root stringByAppendingPathComponent:@"own"],
        @"family": [root stringByAppendingPathComponent:@"family"],
        @"app": [root stringByAppendingPathComponent:@"appxin"],
        @"extension": [root stringByAppendingPathComponent:@"appxin/share"],
    };
}
#endif

@implementation WQMContainerOverviewService

- (void)buildWithCancellation:(WQScanCancellation *)cancellation
                     progress:(void (^)(NSString *stage))progress
                   completion:(void (^)(WQMContainerOverviewResult *result))completion
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        WQMContainerOverviewResult *result = [self buildSynchronouslyWithCancellation:cancellation
                                                                             progress:progress];
        if (completion) completion(result);
    });
}

- (WQMContainerOverviewResult *)buildSynchronouslyWithCancellation:(WQScanCancellation *)cancellation
                                                          progress:(void (^)(NSString *stage))progress
{
    WQMContainerOverviewResult *result = [WQMContainerOverviewResult new];
    void (^report)(NSString *) = ^(NSString *stage) { if (progress) progress(stage); };
#if DEBUG
    if ([NSProcessInfo.processInfo.environment[@"WQM_UI_FIXTURES"] boolValue]) {
        report(@"launchservices");
        return [self fixtureResult];
    }
#endif


    report(@"launchservices");
    if (!wq_display_names_loaded()) wq_load_display_names();

    NSMutableDictionary<NSString *, NSString *> *apps = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *extensions = [NSMutableDictionary dictionary];
    NSMutableArray<WQMContainerObservation *> *observations = [NSMutableArray array];
    NSMutableOrderedSet<NSString *> *observedGroupPaths = [NSMutableOrderedSet orderedSet];

    NSArray<NSString *> *lsPaths = wq_ls_container_paths(nil);
    if (lsPaths.count) result.sources |= WQMContainerSourceLaunchServices;
    NSUInteger index = 0;
    for (NSString *path in lsPaths) {
        if (cancellation.isCancelled) { result.cancelled = YES; break; }
        if ((++index % 64) == 0) report(@"launchservices");
        NSString *canonical = WQCanonicalVarPath(path);
        if (!canonical.length) continue;
        NSString *bundleID = wq_bundle_id_for_container(canonical);
        if (!bundleID.length) continue;
        if ([canonical containsString:@"/Data/PluginKitPlugin/"]) {
            extensions[bundleID] = canonical;
        } else if ([canonical containsString:@"/Data/Application/"]) {
            apps[bundleID] = canonical;
        } else if ([canonical containsString:@"/Shared/AppGroup/"]) {
            // The database names the path but does not say whose it is; the
            // identifier is read from the container itself below.
            [observedGroupPaths addObject:canonical];
        }
    }
    result.entitlementGroups = WQMEntitlementGroupIdentifiers();
    report(@"query");
    NSDictionary<NSString *, NSString *> *queriedGroups = wq_app_group_container_map();
    if (queriedGroups.count) result.sources |= WQMContainerSourceContainerQuery;
    [queriedGroups enumerateKeysAndObjectsUsingBlock:^(NSString *path, NSString *identifier, BOOL *stop) {
        [observedGroupPaths addObject:path];
    }];

    // Own group: the entitlement this build actually signed with. The container
    // manager names it; the path alone would only be a path.
    NSString *ownGroupPath = wq_app_group();
    NSString *ownGroupID = nil;
    if (ownGroupPath.length) {
        NSString *canonical = WQCanonicalVarPath(ownGroupPath);
        ownGroupID = queriedGroups[canonical];
        if (!ownGroupID.length) ownGroupID = wq_container_label(canonical);
        if (ownGroupID.length) result.sources |= WQMContainerSourceOwnEntitlement;
        result.appGroupEntitled = YES;
        [observedGroupPaths addObject:canonical];
    }

    report(@"identify");
    for (NSString *path in observedGroupPaths) {
        if (cancellation.isCancelled) { result.cancelled = YES; break; }
        NSString *identifier = queriedGroups[path];
        if (!identifier.length) identifier = wq_container_label(path);
        WQMContainerObservation *observation =
            [WQMContainerObservation observationWithPath:path identifier:identifier
                                               sizeBytes:0 sizeKnown:NO readable:NO
                                                  device:0 inode:0];
        [observations addObject:observation];
    }

    report(@"measure");
    NSMutableArray<WQMContainerObservation *> *measured = [NSMutableArray array];
    for (WQMContainerObservation *observation in observations) {
        if (cancellation.isCancelled) { result.cancelled = YES; break; }
        struct stat st;
        BOOL exists = wq_stat(observation.path, &st);
        unsigned long long bytes = 0;
        WQMeasureResult measuredResult = WQMeasureResultMissing;
        if (exists && S_ISDIR(st.st_mode)) {
            WQMeasureBudget budget = { WQMContainerMeasureMaxEntries, WQMContainerMeasureMaxSeconds };
            measuredResult = wq_measure_tree_budgeted(observation.path, cancellation, &bytes, budget);
        }
        if (measuredResult == WQMeasureResultCancelled) { result.cancelled = YES; break; }
        BOOL readable = exists && measuredResult != WQMeasureResultMissing;
        BOOL sizeKnown = measuredResult == WQMeasureResultKnown;
        if (measuredResult == WQMeasureResultLimited || measuredResult == WQMeasureResultBudgetExceeded) {
            result.limitedSizeCount += 1;
        }
        [measured addObject:
            [WQMContainerObservation observationWithPath:observation.path
                                               identifier:observation.identifier
                                                sizeBytes:bytes
                                                sizeKnown:sizeKnown
                                                 readable:readable
                                                   device:exists ? (unsigned long long)st.st_dev : 0
                                                    inode:exists ? (unsigned long long)st.st_ino : 0]];
        // Keep the process far below the kernel's extension limit: every
        // container here was only needed for its identifier and size.
        wq_drop_grant(observation.path);
    }

    // Extensions are containers too; measuring them keeps "unreadable" a fact
    // rather than an assumption about a path we never opened.
    NSMutableArray<WQMContainerObservation *> *measuredExtensions = [NSMutableArray array];
    for (NSString *extensionID in extensions) {
        if (cancellation.isCancelled) { result.cancelled = YES; break; }
        NSString *path = extensions[extensionID];
        struct stat st;
        BOOL exists = wq_stat(path, &st);
        unsigned long long bytes = 0;
        WQMeasureResult measuredResult = WQMeasureResultMissing;
        if (exists && S_ISDIR(st.st_mode)) {
            WQMeasureBudget budget = { WQMContainerExtensionMeasureMaxEntries,
                                       WQMContainerExtensionMeasureMaxSeconds };
            measuredResult = wq_measure_tree_budgeted(path, cancellation, &bytes, budget);
        }
        if (measuredResult == WQMeasureResultCancelled) { result.cancelled = YES; break; }
        if (measuredResult == WQMeasureResultLimited || measuredResult == WQMeasureResultBudgetExceeded) {
            result.limitedSizeCount += 1;
        }
        [measuredExtensions addObject:
            [WQMContainerObservation observationWithPath:path
                                               identifier:extensionID
                                                sizeBytes:bytes
                                               sizeKnown:measuredResult == WQMeasureResultKnown
                                                 readable:exists && measuredResult != WQMeasureResultMissing
                                                   device:exists ? (unsigned long long)st.st_dev : 0
                                                    inode:exists ? (unsigned long long)st.st_ino : 0]];
        wq_drop_grant(path);
    }

    WQMContainerOverviewBuilder *builder = [WQMContainerOverviewBuilder new];
    builder.applicationContainers = apps;
    builder.extensionContainers = extensions;
    builder.sharedGroupContainers = measured;
    builder.extensionObservations = measuredExtensions;
    builder.ownBundleIdentifier = NSBundle.mainBundle.bundleIdentifier;
    builder.ownGroupIdentifiers = ownGroupID.length ? @[ownGroupID] : @[];
    // No readable source names apps for a shared group on iOS; leaving this
    // empty is what keeps every other container honestly "ownership unknown".
    builder.membershipRecords = @{};
    result.overview = [builder build];
    if (result.sources == WQMContainerSourceNone) {
        result.failureText = @"no-container-source";
    }
    return result;
}

#if DEBUG
/// One container per ownership state plus a host/extension pair and an orphan
/// extension, so every section and footer can be exercised without a device.
- (WQMContainerOverviewResult *)fixtureResult
{
    NSDictionary<NSString *, NSString *> *paths = WQMSeedContainerOverviewFixtures();
    NSString *missing = [@"/private/var/mobile/Containers/Shared/AppGroup/"
        stringByAppendingString:NSUUID.UUID.UUIDString];
    NSString *orphan = [@"/private/var/mobile/Containers/Data/PluginKitPlugin/"
        stringByAppendingString:NSUUID.UUID.UUIDString];

    WQMContainerObservation *(^observe)(NSString *, NSString *, unsigned long long, BOOL, BOOL) =
        ^WQMContainerObservation *(NSString *path, NSString *identifier, unsigned long long bytes,
                                   BOOL sizeKnown, BOOL readable) {
        struct stat st;
        BOOL exists = lstat(path.fileSystemRepresentation, &st) == 0;
        return [WQMContainerObservation observationWithPath:path identifier:identifier
                                                  sizeBytes:bytes sizeKnown:sizeKnown
                                                   readable:readable
                                                     device:exists ? (unsigned long long)st.st_dev : 0
                                                      inode:exists ? (unsigned long long)st.st_ino : 0];
    };

    WQMContainerOverviewBuilder *builder = [WQMContainerOverviewBuilder new];
    builder.ownBundleIdentifier = @"com.example.one";
    // com.tencent.xin is installed as far as the overview knows, but the group
    // named after it is still only a naming convention: no membership record.
    NSString *unknownApp = [@"/private/var/mobile/Containers/Data/Application/"
        stringByAppendingString:NSUUID.UUID.UUIDString];
    builder.applicationContainers = @{@"com.example.one": paths[@"app"],
                                      @"com.tencent.xin": unknownApp};
    builder.extensionContainers = @{@"com.example.one.share": paths[@"extension"],
                                    @"com.example.orphan.widget": orphan};
    builder.ownGroupIdentifiers = @[@"group.mumu.wqmanager"];
    builder.membershipRecords = @{@"group.com.example.family": @[@"com.example.one", @"com.example.two"]};
    builder.sharedGroupContainers = @[
        observe(paths[@"own"], @"group.mumu.wqmanager", 24 * 1024, YES, YES),
        observe(paths[@"family"], @"group.com.example.family", 148 * 1024, YES, YES),
        observe(missing, @"group.com.tencent.xin", 0, NO, NO),
        observe([missing stringByAppendingString:@"/other"], @"group.com.example.unlisted", 0, NO, NO),
    ];

    builder.extensionObservations = @[
        observe(paths[@"extension"], @"com.example.one.share", 5 * 1024, YES, YES),
    ];

    WQMContainerOverviewResult *result = [WQMContainerOverviewResult new];
    result.overview = [builder build];
    result.appGroupEntitled = YES;
    result.entitlementGroups = @[@"group.mumu.wqmanager"];
    result.sources = WQMContainerSourceOwnEntitlement | WQMContainerSourceContainerQuery
                   | WQMContainerSourceLaunchServices;
    result.limitedSizeCount = 0;
    return result;
}
#endif

@end
