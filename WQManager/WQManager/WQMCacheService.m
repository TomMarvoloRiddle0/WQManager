#import "WQMCacheService.h"
#import "WQMAppCache.h"
#import "WQMAppModel.h"
#import "WQMLanguageManager.h"
#import "WQMOperationStore.h"
#import "WQMSafetyPolicy.h"
#import "WQAccess.h"
#import "WQAppsSupport.h"
#import "WQCacheSafety.h"

#import <errno.h>
#import <sys/stat.h>

@implementation WQMCleanTarget
@end

@implementation WQMCleanItem

- (unsigned long long)bytes
{
    unsigned long long total = 0;
    for (WQMCleanTarget *target in self.targets) total += target.bytes;
    return total;
}

- (unsigned long long)selectedBytes
{
    unsigned long long total = 0;
    for (WQMCleanTarget *target in self.targets) {
        if (target.selected) total += target.bytes;
    }
    return total;
}

- (BOOL)selected
{
    for (WQMCleanTarget *target in self.targets) {
        if (target.selected) return YES;
    }
    return NO;
}

- (void)setSelected:(BOOL)selected
{
    for (WQMCleanTarget *target in self.targets) target.selected = selected;
}

@end

static WQMCleanTarget *WQMScanTarget(NSString *container, NSString *relative,
                                     NSString *bundleIdentifier,
                                     WQScanCancellation *cancellation,
                                     BOOL *limited)
{
    WQMCleanTarget *target = [WQMCleanTarget new];
    target.path = [container stringByAppendingPathComponent:relative];
    target.relativePath = relative;
    target.bytesKnown = NO;
    target.selected = YES;

    NSString *reason = nil;
    BOOL policyAllowed = [WQMSafetyPolicy isAllowedCleanupPath:target.path
                                           inAppDataContainer:container
                                             bundleIdentifier:bundleIdentifier
                                                      reason:&reason];
    BOOL safetyMatches = policyAllowed &&
        WQCacheSafetyTargetMatchesContainer(target.path, container, relative);
    if (!safetyMatches) {
        // 部分系统上 Library/Logs 等路径是容器内的系统级符号链接，标准化/规范化
        // 后解析到容器外。这类路径既不可清理也不该算受限，直接跳过该候选目标。
        NSString *standardTarget = target.path.stringByStandardizingPath;
        NSString *standardContainer = container.stringByStandardizingPath;
        NSString *canonicalTarget = WQCacheSafetyCanonicalPath(target.path);
        NSString *canonicalContainer = WQCacheSafetyCanonicalPath(container);
        BOOL insideContainer =
            [standardTarget hasPrefix:[standardContainer stringByAppendingString:@"/"]] &&
            ![canonicalTarget isEqualToString:canonicalContainer] &&
            [canonicalTarget hasPrefix:[canonicalContainer stringByAppendingString:@"/"]];
        if (!insideContainer) return nil;
        target.limited = YES;
        target.limitedDetail = reason ?: WQML(@"CLEAN_LIMIT_SAFETY", @"路径安全校验未通过");
        *limited = YES;
        return target;
    }

    struct stat st = {0};
    if (lstat(target.path.fileSystemRepresentation, &st) != 0) {
        int lstatErrno = errno;
        if (lstatErrno == ENOENT) {
            target.bytesKnown = YES;
            return target;
        }
        target.limited = YES;
        target.limitedDetail = [NSString stringWithFormat:
                                WQML(@"CLEAN_LIMIT_LSTAT", @"无法读取状态（errno %d）"), lstatErrno];
        *limited = YES;
        return target;
    }
    target.existed = YES;
    target.identityKnown = YES;
    target.device = st.st_dev;
    target.inode = st.st_ino;
    target.mode = st.st_mode & S_IFMT;
    if (!S_ISDIR(st.st_mode)) {
        *limited = YES;
        target.limited = YES;
        target.limitedDetail = WQML(@"CLEAN_LIMIT_NOTDIR", @"目标不是目录");
        return target;
    }

    unsigned long long measuredBytes = 0;
    WQMeasureResult result = wq_measure_tree(target.path, cancellation, &measuredBytes);
    target.bytes = measuredBytes;
    if (result == WQMeasureResultKnown) {
        target.bytesKnown = YES;
    } else if (result == WQMeasureResultLimited) {
        // 大小测量不完整不影响清理安全性：删除前会按 device/inode 重新校验目标身份。
        // 仅标记为局部大小，不让整个 App 变为不可清理。
        target.limited = YES;
        target.sizePartial = YES;
        target.bytesKnown = YES;
        target.limitedDetail = WQML(@"CLEAN_LIMIT_PARTIAL", @"部分内容无法读取，大小不完整");
    } else if (result == WQMeasureResultBudgetExceeded) {
        target.limited = YES;
        target.sizePartial = YES;
        target.bytesKnown = YES;
        target.limitedDetail = WQML(@"CLEAN_LIMIT_BUDGET", @"内容过多，大小测量提前停止");
    }
    return target;
}

static BOOL WQMValidateCleanItem(WQMCleanItem *item, NSString **reason)
{
    struct stat container = {0};
    if (!wq_stat(item.containerPath, &container) || !S_ISDIR(container.st_mode) ||
        container.st_dev != item.containerDevice || container.st_ino != item.containerInode) {
        if (reason) *reason = WQML(@"CLEAN_ERROR_CONTAINER_CHANGED", @"App 容器在扫描后发生变化");
        return NO;
    }
    NSString *label = wq_container_label(item.containerPath);
    if (![label isEqualToString:item.bundleIdentifier]) {
        if (reason) *reason = WQML(@"CLEAN_ERROR_CONTAINER_ID_MISMATCH", @"App 容器标识不再匹配");
        return NO;
    }
    for (WQMCleanTarget *target in item.targets) {
        if (!target.selected) continue;
        if (![WQMSafetyPolicy isAllowedCleanupPath:target.path
                                inAppDataContainer:item.containerPath
                                  bundleIdentifier:item.bundleIdentifier
                                            reason:reason] ||
            !WQCacheSafetyTargetMatchesContainer(target.path, item.containerPath, target.relativePath)) {
            return NO;
        }
        struct stat current = {0};
        int result = lstat(target.path.fileSystemRepresentation, &current);
        if (target.existed) {
            if (result != 0 || !S_ISDIR(current.st_mode) ||
                current.st_dev != target.device || current.st_ino != target.inode ||
                (current.st_mode & S_IFMT) != target.mode) {
                if (reason) *reason = [NSString stringWithFormat:
                                       WQML(@"CLEAN_ERROR_TARGET_CHANGED", @"%@ 在扫描后发生变化"),
                                       target.relativePath];
                return NO;
            }
        } else if (result == 0) {
            if (reason) *reason = [NSString stringWithFormat:
                                   WQML(@"CLEAN_ERROR_TARGET_APPEARED", @"%@ 在扫描后出现"),
                                   target.relativePath];
            return NO;
        } else if (errno != ENOENT) {
            if (reason) *reason = [NSString stringWithFormat:
                                   WQML(@"CLEAN_ERROR_TARGET_CHECK", @"无法检查 %@"),
                                   target.relativePath];
            return NO;
        }
    }
    return YES;
}

// 列出容器内 Library/Application Support 下名称含 cache 的目录（深度 1–2），
// 返回相对路径。跳过符号链接；枚举失败时返回空数组。
static NSArray<NSString *> *WQMApplicationSupportCacheRelatives(NSString *container)
{
    NSMutableArray<NSString *> *relatives = [NSMutableArray new];
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *supportPath = [container stringByAppendingPathComponent:@"Library/Application Support"];
    NSArray<NSString *> *topEntries = [fm contentsOfDirectoryAtPath:supportPath error:nil];
    for (NSString *top in topEntries) {
        NSString *topPath = [supportPath stringByAppendingPathComponent:top];
        NSDictionary *topAttr = [fm attributesOfItemAtPath:topPath error:nil];
        if ([topAttr.fileType isEqualToString:NSFileTypeDirectory]) {
            if ([top.lowercaseString containsString:@"cache"]) {
                [relatives addObject:[@"Library/Application Support"
                                       stringByAppendingPathComponent:top]];
                continue;
            }
            NSArray<NSString *> *subEntries = [fm contentsOfDirectoryAtPath:topPath error:nil];
            for (NSString *sub in subEntries) {
                NSString *subPath = [topPath stringByAppendingPathComponent:sub];
                NSDictionary *subAttr = [fm attributesOfItemAtPath:subPath error:nil];
                if ([subAttr.fileType isEqualToString:NSFileTypeDirectory] &&
                    [sub.lowercaseString containsString:@"cache"]) {
                    [relatives addObject:[NSString stringWithFormat:
                                           @"Library/Application Support/%@/%@", top, sub]];
                }
            }
        }
    }
    return relatives;
}

// 展开按应用的通配缓存规则：枚举 "*" 所在的父目录，为每个子目录生成具体路径。
// 例如 Documents/*/OpenData 会展开为 Documents/<账号目录>/OpenData。
static NSArray<NSString *> *WQMExpandPerAppPatterns(NSString *container, NSString *bundleIdentifier)
{
    NSMutableArray<NSString *> *relatives = [NSMutableArray new];
    NSDictionary<NSString *, NSArray<NSString *> *> *patterns =
        [WQMSafetyPolicy perAppCleanupPathPatterns];
    for (NSString *pattern in patterns[bundleIdentifier]) {
        NSArray<NSString *> *components = [pattern componentsSeparatedByString:@"/"];
        NSInteger wildcardIndex = [components indexOfObject:@"*"];
        if (wildcardIndex == NSNotFound) {
            [relatives addObject:pattern];
            continue;
        }
        if (wildcardIndex == 0 || wildcardIndex == (NSInteger)(components.count - 1)) continue;
        NSMutableArray<NSString *> *parent = [NSMutableArray new];
        for (NSInteger i = 0; i < wildcardIndex; i++) [parent addObject:components[i]];
        NSString *parentRelative = [parent componentsJoinedByString:@"/"];
        NSString *parentPath = [container stringByAppendingPathComponent:parentRelative];
        NSMutableArray<NSString *> *suffix = [NSMutableArray new];
        for (NSUInteger i = (NSUInteger)wildcardIndex + 1; i < components.count; i++) {
            [suffix addObject:components[i]];
        }
        NSArray<NSString *> *entries =
            [NSFileManager.defaultManager contentsOfDirectoryAtPath:parentPath error:nil];
        for (NSString *entry in entries) {
            if (entry.length == 0 || [entry isEqualToString:@"."] ||
                [entry isEqualToString:@".."]) continue;
            NSString *relative = [[parentRelative stringByAppendingPathComponent:entry]
                                  stringByAppendingPathComponent:
                                  [suffix componentsJoinedByString:@"/"]];
            [relatives addObject:relative];
        }
    }
    return relatives;
}

// 为一个 App 构建全部清理目标候选（去重、保持稳定顺序）。
static NSArray<NSString *> *WQMCleanRelativeCandidates(NSString *container,
                                                       NSString *bundleIdentifier)
{
    NSArray<NSString *> *generic = [WQMSafetyPolicy allowedCleanupRelativePaths];
    NSMutableOrderedSet<NSString *> *candidates = [NSMutableOrderedSet orderedSetWithArray:generic];
    for (NSString *relative in WQMApplicationSupportCacheRelatives(container)) {
        [candidates addObject:relative];
    }
    for (NSString *relative in WQMExpandPerAppPatterns(container, bundleIdentifier)) {
        [candidates addObject:relative];
    }
    return candidates.array;
}

@implementation WQMCacheService

- (void)scanWithCancellation:(WQScanCancellation *)cancellation
                    progress:(void (^_Nullable)(NSString *status))progress
                  completion:(void (^)(NSArray<WQMCleanItem *> *items, NSString *status))completion
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        void (^report)(NSString *) = ^(NSString *status) {
            if (progress) dispatch_async(dispatch_get_main_queue(), ^{ progress(status); });
        };
#if DEBUG
        if ([NSProcessInfo.processInfo.environment[@"WQM_UI_FIXTURES"] boolValue]) {
            NSArray<NSArray *> *fixtures = @[
                @[@"微信", @"com.tencent.xin", @(1845493760ULL)],
                @[@"照片", @"com.apple.mobileslideshow", @(838860800ULL)],
                @[@"剪映", @"com.lemon.lv", @(367001600ULL)],
                @[@"抖音", @"com.ss.iphone.ugc.Aweme", @(125829120ULL)],
                @[@"文件", @"com.apple.DocumentsApp", @(31457280ULL)],
            ];
            NSMutableArray<WQMCleanItem *> *items = [NSMutableArray new];
            for (NSArray *fixture in fixtures) {
                WQMCleanTarget *target = [WQMCleanTarget new];
                target.relativePath = @"Library/Caches";
                target.bytesKnown = YES;
                target.selected = YES;
                unsigned long long total = [fixture[2] unsignedLongLongValue];
                BOOL split = [fixture[1] isEqualToString:@"com.tencent.xin"];
                target.bytes = split ? total * 4 / 5 : total;
                WQMCleanItem *item = [WQMCleanItem new];
                item.name = fixture[0];
                item.bundleIdentifier = fixture[1];
                item.targets = @[target];
                if (split) {
                    WQMCleanTarget *tmp = [WQMCleanTarget new];
                    tmp.relativePath = @"tmp";
                    tmp.bytesKnown = YES;
                    tmp.selected = YES;
                    tmp.bytes = total - target.bytes;
                    item.targets = @[target, tmp];
                }
                item.eligible = YES;
                item.selected = YES;
                [items addObject:item];
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.35 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                completion(items, [NSString stringWithFormat:
                                   WQML(@"SCAN_FIXTURE_STATUS", @"%lu 个 App · UI 测试数据"),
                                   (unsigned long)items.count]);
            });
            return;
        }
#endif
        WQMAppCacheSnapshot *snapshot = [WQMAppCache load];
        if (!snapshot.apps.count) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(@[], WQML(@"CLEAN_NEEDS_APP_SCAN", @"请先到“应用”页面完成一次 App 扫描"));
            });
            return;
        }

        NSMutableArray<WQMCleanItem *> *items = [NSMutableArray new];
        NSUInteger index = 0;
        BOOL anyLimited = NO;
        for (WQMAppModel *app in snapshot.apps) {
            if (cancellation.isCancelled) break;
            index++;
            report([NSString stringWithFormat:WQML(@"CLEAN_SCANNING_PROGRESS", @"正在扫描缓存 %lu/%lu…"),
                    (unsigned long)index, (unsigned long)snapshot.apps.count]);

            if (!app.accessAvailable || !app.identityKnown) continue;
            if (!wq_grant(app.containerPath)) continue;
            if (![wq_container_label(app.containerPath) isEqualToString:app.bundleIdentifier]) continue;

            NSMutableArray<WQMCleanTarget *> *targets = [NSMutableArray new];
            BOOL limited = NO;          // 任何受限（含测量不完整），用于决定是否展示该 App
            BOOL blocking = NO;         // 阻断性受限（策略/安全/状态读取失败），导致不可清理
            NSMutableArray<NSString *> *blockers = [NSMutableArray new];
            for (NSString *relative in WQMCleanRelativeCandidates(app.containerPath,
                                                                 app.bundleIdentifier)) {
                if (cancellation.isCancelled) break;
                WQMCleanTarget *target = WQMScanTarget(app.containerPath, relative,
                                                       app.bundleIdentifier,
                                                       cancellation, &limited);
                if (!target) continue;   // 解析到容器外的候选目标直接跳过
                [targets addObject:target];
                if (target.limited && !target.sizePartial) {
                    blocking = YES;
                    NSString *entry = target.limitedDetail.length
                        ? [NSString stringWithFormat:@"%@：%@", target.relativePath, target.limitedDetail]
                        : target.relativePath;
                    if (![blockers containsObject:entry]) [blockers addObject:entry];
                }
            }
            if (cancellation.isCancelled) break;
            unsigned long long totalBytes = 0;
            for (WQMCleanTarget *candidate in targets) totalBytes += candidate.bytes;
            if (totalBytes == 0 && !limited) continue;

            struct stat container = {0};
            if (!wq_stat(app.containerPath, &container) || !S_ISDIR(container.st_mode)) continue;
            WQMCleanItem *item = [WQMCleanItem new];
            item.name = app.displayName;
            item.bundleIdentifier = app.bundleIdentifier;
            item.containerPath = app.containerPath;
            item.containerDevice = container.st_dev;
            item.containerInode = container.st_ino;
            item.targets = targets;
            item.eligible = !blocking;
            item.selected = item.eligible;
            if (blocking) {
                item.limitedReason = [blockers componentsJoinedByString:@"；"];
                anyLimited = YES;
            }
            [items addObject:item];
        }

        [items sortUsingComparator:^NSComparisonResult(WQMCleanItem *a, WQMCleanItem *b) {
            return a.bytes > b.bytes ? NSOrderedAscending : (a.bytes < b.bytes ? NSOrderedDescending : NSOrderedSame);
        }];
        NSString *status = cancellation.isCancelled ? WQML(@"SCAN_CANCELLED", @"扫描已取消")
            : [NSString stringWithFormat:WQML(@"CLEAN_SCAN_RESULT", @"%lu 个 App 有可清理内容%@"),
               (unsigned long)items.count,
               anyLimited ? WQML(@"CLEAN_PARTIALLY_LIMITED", @" · 部分项目受限") : @""];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(items, status); });
    });
}

- (void)cleanItems:(NSArray<WQMCleanItem *> *)items
        cancellation:(WQScanCancellation *)cancellation
            progress:(void (^_Nullable)(NSString *status))progress
          completion:(void (^)(unsigned long long freed,
                               NSUInteger cleanedCount,
                               NSUInteger failedCount,
                               BOOL cancelled))completion
{
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        unsigned long long freed = 0;
        NSUInteger cleaned = 0, failed = 0;
        BOOL cancelled = NO;
        for (NSUInteger i = 0; i < items.count; i++) {
            if (cancellation.isCancelled) { cancelled = YES; break; }
            WQMCleanItem *item = items[i];
            if (progress) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    progress([NSString stringWithFormat:WQML(@"CLEAN_PROGRESS", @"正在清理 %lu/%lu：%@"),
                              (unsigned long)(i + 1), (unsigned long)items.count, item.name]);
                });
            }
            WQMOperationRecord *operation = [WQMOperationStore beginOperation:WQMOperationKindCleanCache
                                                                      appName:item.name
                                                             bundleIdentifier:item.bundleIdentifier];
            NSMutableArray<NSString *> *scopeParts = [NSMutableArray new];
            for (WQMCleanTarget *target in item.targets) {
                if (target.selected) [scopeParts addObject:target.relativePath];
            }
            operation.scope = [scopeParts componentsJoinedByString:@"、"];
            [WQMOperationStore updateRecord:operation];
            NSString *reason = nil;
            BOOL ok = WQMValidateCleanItem(item, &reason);
            if (!ok) {
                failed++;
                operation.status = WQMOperationStatusFailure;
                operation.errorMessage = reason ?: WQML(@"CLEAN_SAFETY_CHECK_FAILED", @"安全检查失败");
                operation.finishedAt = NSDate.date;
                [WQMOperationStore updateRecord:operation];
                continue;
            }
            unsigned long long itemFreed = 0;
            BOOL allTargets = YES;
            for (WQMCleanTarget *target in item.targets) {
                if (!target.selected) continue;
                if (cancellation.isCancelled) { cancelled = YES; break; }
                if (!wq_purge_contents_cancellable(target.path, &itemFreed, cancellation)) {
                    allTargets = NO;
                    if (cancellation.isCancelled) cancelled = YES;
                }
            }
            freed += itemFreed;
            operation.bytes = itemFreed;
            operation.status = cancelled ? WQMOperationStatusCancelled
                : (allTargets ? WQMOperationStatusSuccess : WQMOperationStatusFailure);
            operation.message = allTargets
                ? WQML(@"CLEAN_SUCCESS_MESSAGE", @"缓存已清理")
                : WQML(@"CLEAN_PARTIAL_MESSAGE", @"部分缓存未能删除");
            operation.errorMessage = allTargets
                ? @""
                : (reason ?: WQML(@"CLEAN_DELETE_FAILED", @"目录内容删除失败"));
            operation.finishedAt = NSDate.date;
            [WQMOperationStore updateRecord:operation];
            if (allTargets) cleaned++; else failed++;
            if (cancelled) break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(freed, cleaned, failed, cancelled);
        });
    });
}

@end

