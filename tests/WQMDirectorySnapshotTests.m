#import <Foundation/Foundation.h>
#import "WQMDirectorySnapshot.h"
#import "WQMFileCatalog.h"

static NSUInteger failures;
static void Check(BOOL ok, NSString *message) {
    if (!ok) { failures++; fprintf(stderr, "FAIL: %s\n", message.UTF8String); }
}
static void WriteBytes(NSString *root, NSString *path, NSUInteger length) {
    NSString *target = [root stringByAppendingPathComponent:path];
    [NSFileManager.defaultManager createDirectoryAtPath:target.stringByDeletingLastPathComponent
                            withIntermediateDirectories:YES attributes:nil error:nil];
    [[NSMutableData dataWithLength:length] writeToFile:target atomically:YES];
}
static WQMDirectorySnapshot *Capture(NSString *root, NSString *identifier) {
    return [WQMDirectorySnapshot captureRoot:root bundleIdentifier:identifier
                             containerDevice:7 containerInode:11
                               cancellation:[WQMFileCatalogCancellation new]];
}
static NSDictionary *DictRowForPath(NSArray<NSDictionary *> *rows, NSString *path) {
    for (NSDictionary *row in rows) { if ([row[@"Path"] isEqual:path]) return row; }
    return nil;
}
static NSArray *ArrayRowForPath(NSArray<NSArray *> *rows, NSString *path) {
    for (NSArray *row in rows) { if ([row[0] isEqual:path]) return row; }
    return nil;
}
int main(void) { @autoreleasepool {
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *root = [base stringByAppendingPathComponent:@"app"];
    WriteBytes(root, @"Documents/keep.txt", 1000);
    WriteBytes(root, @"Documents/sub/big.bin", 2000);
    WriteBytes(root, @"Documents/表情🙂.bin", 10);
    WriteBytes(root, @"Library/cache.dat", 500);
    WriteBytes(root, @"root.txt", 10);
    WQMDirectorySnapshot *older = Capture(root, @"com.example.app");
    Check(older.isComplete, @"ordinary trees capture completely");
    Check(older.totalBytes == 3520 && older.fileCount == 5, @"total bytes and file count cover the tree");
    Check(older.directories.count == 4, @"the root plus every parent directory is indexed");
    Check([(NSNumber *)ArrayRowForPath(older.directories, @"Documents")[1] unsignedLongLongValue] == 3010, @"directory bytes sum child files");
    Check(!older.truncatedFiles && !older.truncatedDirectories, @"small trees are not truncated");

    WriteBytes(root, @"Documents/keep.txt", 1500);
    WriteBytes(root, @"Documents/sub/big.bin", 3000);
    WriteBytes(root, @"Documents/new.bin", 300);
    [NSFileManager.defaultManager removeItemAtPath:[root stringByAppendingPathComponent:@"Library/cache.dat"] error:nil];
    WQMDirectorySnapshot *newer = Capture(root, @"com.example.app");
    NSDictionary *comparison = [WQMDirectorySnapshot compareOlder:older newer:newer];
    Check(comparison != nil, @"complete snapshots with the same identity compare");
    Check([comparison[@"TotalDelta"] longLongValue] == 1300, @"total delta follows the captured trees");
    NSArray<NSDictionary *> *directories = comparison[@"Directories"];
    Check(directories.count == 4, @"changed directories only, largest change first");
    Check([directories[0][@"Path"] isEqual:@"Documents"] && [directories[0][@"Delta"] longLongValue] == 1800,
          @"directory deltas are aggregated and sorted by magnitude");
    Check([DictRowForPath(directories, @"Library")[@"Delta"] longLongValue] == -500, @"shrinking directories keep a negative delta");
    Check([DictRowForPath(directories, @"Documents")[@"FilesAfter"] unsignedIntegerValue] == 4,
          @"file counts accompany directory deltas");
    Check([comparison[@"FilesComplete"] boolValue], @"file changes are complete for untruncated acquisitions");
    Check([comparison[@"AddedCount"] integerValue] == 1
          && [[comparison[@"Added"][0][@"Path"] lastPathComponent] isEqual:@"new.bin"],
          @"added files are reported");
    Check([comparison[@"RemovedCount"] integerValue] == 1
          && [[comparison[@"Removed"][0][@"Path"] lastPathComponent] isEqual:@"cache.dat"],
          @"removed files are reported");
    Check([comparison[@"ResizedCount"] integerValue] == 2, @"resized files are reported");
    Check([comparison[@"Directories"] count] <= 500, @"directory rows are bounded");

    WQMDirectorySnapshot *moved = [[WQMDirectorySnapshot alloc] init];
    moved.bundleIdentifier = newer.bundleIdentifier;
    moved.capturedAt = newer.capturedAt;
    moved.complete = YES;
    moved.containerDevice = 8;
    moved.containerInode = 11;
    moved.directories = newer.directories;
    moved.files = newer.files;
    moved.totalBytes = newer.totalBytes;
    Check([WQMDirectorySnapshot compareOlder:older newer:moved] == nil, @"a different container device breaks the series");
    moved.containerDevice = 0;
    Check([WQMDirectorySnapshot compareOlder:older newer:moved] == nil, @"unknown container identity never compares");

    WQMDirectorySnapshot *otherApp = [[WQMDirectorySnapshot alloc] init];
    otherApp.bundleIdentifier = @"com.example.other";
    otherApp.capturedAt = newer.capturedAt;
    otherApp.complete = YES;
    otherApp.containerDevice = 7;
    otherApp.containerInode = 11;
    otherApp.directories = newer.directories;
    otherApp.files = newer.files;
    otherApp.totalBytes = newer.totalBytes;
    Check([WQMDirectorySnapshot compareOlder:older newer:otherApp] == nil,
          @"snapshots from different apps never compare");
    WQMDirectorySnapshot *partial = Capture([base stringByAppendingPathComponent:@"missing"], @"com.example.app");
    Check(partial != nil && !partial.isComplete, @"an unreadable root is captured as incomplete");
    Check([WQMDirectorySnapshot compareOlder:older newer:partial] == nil, @"incomplete acquisitions never yield a conclusion");

    WQMDirectorySnapshot *truncatedOlder = Capture(root, @"com.example.app");
    [WQMDirectorySnapshot setEntryLimitsForTesting:2 directories:1];
    WQMDirectorySnapshot *truncated = Capture(root, @"com.example.app");
    [WQMDirectorySnapshot resetEntryLimits];
    Check(truncated.truncatedFiles && truncated.files.count == 2, @"file rows respect the entry cap");
    Check(truncated.truncatedDirectories && truncated.directories.count == 1, @"directory rows respect the entry cap");
    Check([WQMDirectorySnapshot compareOlder:truncatedOlder newer:truncated] == nil,
          @"a truncated directory index refuses comparison");
    Check([WQMDirectorySnapshot compareOlder:truncated newer:truncatedOlder] == nil,
          @"a truncated directory index refuses comparison in either direction");

    WQMFileCatalogCancellation *cancelled = [WQMFileCatalogCancellation new];
    [cancelled cancel];
    Check([WQMDirectorySnapshot captureRoot:root bundleIdentifier:@"com.example.app"
                            containerDevice:7 containerInode:11 cancellation:cancelled] == nil,
          @"cancelled acquisition stores nothing");

    NSString *store = [base stringByAppendingPathComponent:@"store"];
    [WQMDirectorySnapshotStore setStorageDirectoryForTesting:store];
    [WQMDirectorySnapshotStore setLimitsForTesting:2 maxApps:2];
    BOOL savedAll = YES;
    for (NSUInteger index = 0; index < 3; index++) {
        WQMDirectorySnapshot *snapshot = Capture(root, @"com.example.app");
        savedAll = [WQMDirectorySnapshotStore saveSnapshot:snapshot] && savedAll;
        [NSThread sleepForTimeInterval:0.02];
    }
    Check(savedAll, @"complete snapshots persist");
    NSArray<WQMDirectorySnapshot *> *stored = [WQMDirectorySnapshotStore snapshotsForBundleIdentifier:@"com.example.app"];
    Check(stored.count == 2, @"per-app retention keeps the configured number of snapshots");
    Check([stored.lastObject.capturedAt compare:stored.firstObject.capturedAt] != NSOrderedAscending,
          @"retained snapshots stay in chronological order");
    Check([WQMDirectorySnapshotStore latestForBundleIdentifier:@"com.example.app"].fileCount == 5,
          @"a persisted snapshot round-trips its metadata");
    Check([ArrayRowForPath([WQMDirectorySnapshotStore latestForBundleIdentifier:@"com.example.app"].directories, @"Documents")[0]
           isEqual:@"Documents"], @"persisted directory rows keep their paths");
    NSArray *persistedDocuments = ArrayRowForPath(
        [WQMDirectorySnapshotStore latestForBundleIdentifier:@"com.example.app"].directories, @"Documents");
    Check([(NSNumber *)persistedDocuments[1] unsignedLongLongValue] == 4810
          && [(NSNumber *)persistedDocuments[2] unsignedIntegerValue] == 4,
          @"persisted rows keep directory aggregation intact");

    WQMDirectorySnapshot *empty = [[WQMDirectorySnapshot alloc] init];
    empty.bundleIdentifier = @"com.example.incomplete";
    Check(![WQMDirectorySnapshotStore saveSnapshot:empty], @"incomplete or empty snapshots are not persisted");
    Check([WQMDirectorySnapshotStore snapshotsForBundleIdentifier:@"com.example.incomplete"].count == 0,
          @"refused snapshots leave no file behind");

    [WQMDirectorySnapshotStore saveSnapshot:Capture(root, @"com.example.b")];
    [WQMDirectorySnapshotStore saveSnapshot:Capture(root, @"com.example.c")];
    NSArray<NSString *> *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:store error:nil];
    NSUInteger plists = 0;
    for (NSString *name in files) { if ([[name pathExtension] isEqual:@"plist"]) plists++; }
    Check(plists == 2, @"the store keeps only the configured number of apps");
    Check([[NSFileManager.defaultManager contentsOfDirectoryAtPath:store error:nil] containsObject:@"com.example.c.plist"],
          @"the most recent app survives pruning");

    NSString *bundlePath = [store stringByAppendingPathComponent:@"com.example.app.plist"];
    [@"not a property list" writeToFile:bundlePath atomically:YES encoding:NSUTF8StringEncoding error:nil];
    Check([WQMDirectorySnapshotStore snapshotsForBundleIdentifier:@"com.example.app"].count == 0,
          @"a damaged store file reads as empty instead of crashing");
    [WQMDirectorySnapshotStore removeSnapshotsForBundleIdentifier:@"com.example.app"];
    Check(![NSFileManager.defaultManager fileExistsAtPath:bundlePath], @"explicit removal deletes the app's snapshots");

    WQMDirectorySnapshot *fullBeforeCap = Capture(root, @"com.example.app");
    WriteBytes(root, @"Documents/keep.txt", 2500);
    [WQMDirectorySnapshot setEntryLimitsForTesting:2 directories:3000];
    WQMDirectorySnapshot *cappedFiles = Capture(root, @"com.example.app");
    [WQMDirectorySnapshot resetEntryLimits];
    NSDictionary *cappedComparison = [WQMDirectorySnapshot compareOlder:fullBeforeCap newer:cappedFiles];
    Check(cappedComparison != nil, @"a capped file list still yields folder deltas");
    Check(![cappedComparison[@"FilesComplete"] boolValue],
          @"a capped file list marks file changes incomplete");
    Check([DictRowForPath(cappedComparison[@"Directories"], @"Documents")[@"Delta"] longLongValue] == 1000,
          @"folder aggregates use every file even when the file list is capped");

    [WQMDirectorySnapshotStore resetLimits];
    [NSFileManager.defaultManager removeItemAtPath:base error:nil];
} printf("WQM directory snapshot tests: %s\n", failures ? "FAILED" : "passed"); return failures ? 1 : 0; }
