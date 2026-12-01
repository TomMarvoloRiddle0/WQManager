#import <Foundation/Foundation.h>
#import "WQMBackupFileRecovery.h"
#import "WQMBackupStore.h"

static NSUInteger failures;
static void Check(BOOL passed, NSString *reason)
{
    if (passed) return;
    failures++;
    fprintf(stderr, "FAIL: %s\n", reason.UTF8String);
}

static WQMBackupRecord *Backup(NSString *root, NSString *name, NSString *bundle, NSTimeInterval time, NSString *contents)
{
    NSString *path = [root stringByAppendingPathComponent:name];
    NSString *documents = [path stringByAppendingPathComponent:@"Documents"];
    [NSFileManager.defaultManager createDirectoryAtPath:documents withIntermediateDirectories:YES attributes:nil error:nil];
    [contents writeToFile:[documents stringByAppendingPathComponent:@"Café.txt"]
               atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@"video" writeToFile:[documents stringByAppendingPathComponent:@"clip.mp4"]
                atomically:YES encoding:NSUTF8StringEncoding error:nil];
    [@{@"Complete": @YES, @"Format": @2, @"BundleID": bundle, @"DisplayName": @"Studio App",
       @"ScopeCode": @"quick", @"Created": [NSDate dateWithTimeIntervalSince1970:time],
       @"Parts": @[@"Documents"], @"PartHashes": @{@"Documents": @"fixture"}}
        writeToFile:[path stringByAppendingPathComponent:@"manifest.plist"] atomically:YES];
    return [WQMBackupRecord recordAtPath:path error:nil];
}

int main(void)
{
    @autoreleasepool {
        NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        WQMBackupRecord *old = Backup(root, @"old", @"com.example.studio", 100, @"old-version");
        WQMBackupRecord *new = Backup(root, @"new", @"com.example.studio", 200, @"new-version");
        WQMBackupRecord *other = Backup(root, @"other", @"com.example.other", 150, @"other-app");
        WQMFileCatalogCancellation *token = [WQMFileCatalogCancellation new];
        WQMBackupFileRecovery *index = [WQMBackupFileRecovery indexBackups:@[old, other, new] cancellation:token];
        BOOL more = NO;
        NSArray<NSArray<WQMBackupFileVersion *> *> *groups =
            [index groupsMatchingQuery:@"studio cafe" category:WQMFileCategoryDocument limit:10 hasMore:&more];
        Check(!index.partial && index.backupCount == 3, @"three backups indexed");
        Check(groups.count == 2 && !more, @"same path is separated across apps");
        NSArray<WQMBackupFileVersion *> *versions = groups.firstObject;
        Check(versions.count == 2 && versions.firstObject.backup == new && versions.lastObject.backup == old,
              @"versions for one app and path are newest first");
        Check([index groupsMatchingQuery:@"manifest" category:WQMFileCategoryAll limit:10 hasMore:&more].count == 0,
              @"package metadata is excluded");
        Check([index groupsMatchingQuery:@"" category:WQMFileCategoryVideo limit:1 hasMore:&more].count == 1 && more,
              @"filter and truncated results are reported");
        NSURL *staged = [WQMBackupFileRecovery stageVersion:versions.lastObject cancellation:token];
        NSString *actual = staged ? [NSString stringWithContentsOfURL:staged encoding:NSUTF8StringEncoding error:nil] : nil;
        Check([actual isEqualToString:@"old-version"], @"the chosen backup's bytes are exported");
        Check([staged.lastPathComponent.precomposedStringWithCanonicalMapping isEqualToString:@"Café.txt"],
              @"the Unicode filename is preserved");
        [WQMBackupFileRecovery removeStagedFile:staged];
        Check(staged && ![NSFileManager.defaultManager fileExistsAtPath:staged.path], @"temporary copy removed");
        [@"replacement" writeToFile:[old.path stringByAppendingPathComponent:@"Documents/Café.txt"]
                          atomically:YES encoding:NSUTF8StringEncoding error:nil];
        Check([WQMBackupFileRecovery stageVersion:versions.lastObject cancellation:token] == nil,
              @"stale results cannot silently export replacement bytes");
        [token cancel];
        Check([WQMBackupFileRecovery stageVersion:versions.firstObject cancellation:token] == nil,
              @"cancelled requests create no staged file");
        [NSFileManager.defaultManager removeItemAtPath:root error:nil];
    }
    fprintf(failures ? stderr : stdout, "WQM backup file recovery tests: %s\n", failures ? "FAILED" : "passed");
    return failures ? 1 : 0;
}
