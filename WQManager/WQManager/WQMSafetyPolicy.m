#import "WQMSafetyPolicy.h"
#import "WQMLanguageManager.h"

static BOOL WQMPathHasComponentPrefix(NSString *path, NSString *prefix)
{
    if ([path isEqualToString:prefix]) return YES;
    return [path hasPrefix:[prefix stringByAppendingString:@"/"]];
}

@implementation WQMSafetyPolicy

// 目录名包含 cache（不区分大小写）即视为缓存目录，例如 SDWebImage、YYCache、
// ImageCache、webcache 等。这是主流 App 存放缓存最通用的命名约定，删除后
// App 会按需重新下载，不影响正常使用。
static BOOL WQMPathComponentIsCacheNamed(NSString *component)
{
    if (component.length == 0) return NO;
    if ([component isEqualToString:@"."] || [component isEqualToString:@".."]) return NO;
    return [component.lowercaseString containsString:@"cache"];
}

// 形如 Library/Application Support/<dir>/...Cache 的目录：
// 相对路径 3–5 个组件，最后一段必须含 cache，深度受控避免误伤深层用户数据。
static BOOL WQMIsApplicationSupportCacheDirRelative(NSString *relative)
{
    NSArray<NSString *> *components = [relative componentsSeparatedByString:@"/"];
    if (components.count < 3 || components.count > 5) return NO;
    if (![components[0] isEqualToString:@"Library"]) return NO;
    if (![components[1] isEqualToString:@"Application Support"]) return NO;
    if (!WQMPathComponentIsCacheNamed(components.lastObject)) return NO;
    for (NSUInteger i = 2; i < components.count; i++) {
        if (components[i].length == 0) return NO;
    }
    return YES;
}

// 按组件匹配通配规则："*" 组件匹配任意一个非空且非 "./.." 的组件，
// 其余组件必须完全一致。规则与目标组件数必须相同，杜绝越级匹配。
static BOOL WQMRelativePathMatchesPattern(NSString *relative, NSString *pattern)
{
    NSArray<NSString *> *pathComponents = [relative componentsSeparatedByString:@"/"];
    NSArray<NSString *> *patternComponents = [pattern componentsSeparatedByString:@"/"];
    if (pathComponents.count == 0 || pathComponents.count != patternComponents.count) return NO;
    for (NSUInteger i = 0; i < pathComponents.count; i++) {
        NSString *expected = patternComponents[i];
        if ([expected isEqualToString:@"*"]) {
            if (pathComponents[i].length == 0 ||
                [pathComponents[i] isEqualToString:@"."] ||
                [pathComponents[i] isEqualToString:@".."]) return NO;
        } else if (![expected isEqualToString:pathComponents[i]]) {
            return NO;
        }
    }
    return YES;
}

+ (NSArray<NSString *> *)allowedCleanupRelativePaths
{
    return @[
        @"Library/Caches",
        @"tmp",
        // WKWebView 网页缓存（浏览器内核缓存，App 会按需重建）
        @"Library/WebKit",
        // NSURLSession 网络缓存与 Cookie 存储（App 会按需重建）
        @"Library/HTTPStorages",
        // 启动画面快照缓存（iOS 自动重新生成）
        @"Library/SplashBoard",
        // App 日志（缓存性质，可安全删除）
        @"Library/Logs",
    ];
}

+ (NSDictionary<NSString *, NSArray<NSString *> *> *)perAppCleanupPathPatterns
{
    return @{
        // 微信：账号哈希目录下的开放数据缓存（小程序、视频号封面等可重新拉取的数据）。
        // 与微信自身"清理缓存"的行为一致，不影响聊天记录与登录状态。
        @"com.tencent.xin": @[@"Documents/*/OpenData"],
    };
}

+ (NSArray<NSString *> *)protectedAbsolutePaths
{
    return @[
        @"/var/db",
        @"/private/var/db",
        @"/var/MobileAsset",
        @"/private/var/MobileAsset",
        @"/var/db/uuidtext",
        @"/private/var/db/uuidtext",
        @"/var/mobile/Library/Caches",
        @"/private/var/mobile/Library/Caches",
        @"/var/mobile/Library/Safari",
        @"/private/var/mobile/Library/Safari",
        @"/private/var/containers/Data/System",
        @"/private/var/containers/Shared/SystemGroup",
        @"/private/var/mobile/Containers/Data/InternalDaemon",
    ];
}

+ (BOOL)isProtectedSystemPath:(NSString *)path
{
    NSString *normalized = path.stringByStandardizingPath;
    if (!normalized.isAbsolutePath || normalized.length == 0 || [normalized isEqualToString:@"/"]) {
        return YES;
    }
    for (NSString *protectedPath in self.protectedAbsolutePaths) {
        if (WQMPathHasComponentPrefix(normalized, protectedPath.stringByStandardizingPath)) {
            return YES;
        }
    }
    return NO;
}

+ (BOOL)isAllowedCleanupPath:(NSString *)targetPath
      inAppDataContainer:(NSString *)containerPath
                   reason:(NSString *_Nullable *_Nullable)reason
{
    return [self isAllowedCleanupPath:targetPath
                   inAppDataContainer:containerPath
                      bundleIdentifier:nil
                               reason:reason];
}

+ (BOOL)isAllowedCleanupPath:(NSString *)targetPath
      inAppDataContainer:(NSString *)containerPath
         bundleIdentifier:(NSString *)bundleIdentifier
                  reason:(NSString *_Nullable *_Nullable)reason
{
    NSString *target = targetPath.stringByStandardizingPath;
    NSString *container = containerPath.stringByStandardizingPath;

    if (!target.isAbsolutePath || !container.isAbsolutePath) {
        if (reason) *reason = WQML(@"SAFETY_ERROR_ABSOLUTE_PATH", @"目标或容器路径不是绝对路径");
        return NO;
    }
    if ([container isEqualToString:@"/"] || container.length == 0) {
        if (reason) *reason = WQML(@"SAFETY_ERROR_CONTAINER_BROAD", @"容器路径过于宽泛");
        return NO;
    }
    if ([self isProtectedSystemPath:container] || [self isProtectedSystemPath:target]) {
        if (reason) *reason = WQML(@"SAFETY_ERROR_SYSTEM_PATH", @"系统路径不在清理范围内");
        return NO;
    }
    if (!WQMPathHasComponentPrefix(target, container) || [target isEqualToString:container]) {
        if (reason) *reason = WQML(@"SAFETY_ERROR_OUTSIDE_CONTAINER",
                                   @"目标不在指定的 App Data 容器内");
        return NO;
    }

    NSUInteger prefixLength = container.length;
    NSString *relative = [target substringFromIndex:prefixLength];
    if ([relative hasPrefix:@"/"]) relative = [relative substringFromIndex:1];
    if ([self.allowedCleanupRelativePaths containsObject:relative]) {
        return YES;
    }
    if (WQMIsApplicationSupportCacheDirRelative(relative)) {
        return YES;
    }
    if (bundleIdentifier.length > 0) {
        for (NSString *pattern in self.perAppCleanupPathPatterns[bundleIdentifier]) {
            if (WQMRelativePathMatchesPattern(relative, pattern)) {
                return YES;
            }
        }
    }
    if (reason) *reason = WQML(@"SAFETY_ERROR_NOT_ALLOWED", @"相对路径不在清理白名单中");
    return NO;
}

@end

@implementation WQMConfirmationGate

- (BOOL)beginForOperation:(NSString *)operationIdentifier
{
    NSString *trimmed = [operationIdentifier stringByTrimmingCharactersInSet:
                         NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (trimmed.length == 0) return NO;
    _operationIdentifier = [trimmed copy];
    _state = WQMConfirmationStateIdle;
    return YES;
}

- (BOOL)acknowledgeScopeForOperation:(NSString *)operationIdentifier
{
    if (self.state != WQMConfirmationStateIdle ||
        ![self.operationIdentifier isEqualToString:operationIdentifier]) {
        return NO;
    }
    _state = WQMConfirmationStateScopeAcknowledged;
    return YES;
}

- (BOOL)authorizeExecutionForOperation:(NSString *)operationIdentifier
{
    if (self.state != WQMConfirmationStateScopeAcknowledged ||
        ![self.operationIdentifier isEqualToString:operationIdentifier]) {
        return NO;
    }
    _state = WQMConfirmationStateAuthorized;
    return YES;
}

- (void)cancel
{
    _operationIdentifier = nil;
    _state = WQMConfirmationStateIdle;
}

@end

