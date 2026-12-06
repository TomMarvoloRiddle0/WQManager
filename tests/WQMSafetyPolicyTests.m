#import <Foundation/Foundation.h>
#import "WQMAppModel.h"
#import "WQMSafetyPolicy.h"

static NSUInteger gFailures = 0;

static void WQMAssert(BOOL condition, NSString *message)
{
    if (condition) return;
    gFailures++;
    fprintf(stderr, "FAIL: %s\n", message.UTF8String);
}

int main(void)
{
    @autoreleasepool {
        NSString *container = @"/private/var/mobile/Containers/Data/Application/AAAAAAAA-BBBB";
        NSString *reason = nil;

        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/Caches"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Library/Caches should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"tmp"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"tmp should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/WebKit"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Library/WebKit should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/HTTPStorages"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Library/HTTPStorages should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/SplashBoard"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Library/SplashBoard should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/Logs"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Library/Logs should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/Application Support/CloudMusic/Cache"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Application Support cache dirs should be allowed");
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Library/Application Support/YYCache"]
                                         inAppDataContainer:container
                                                      reason:&reason],
                  @"Application Support top-level cache dirs should be allowed");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Library/Application Support/CloudMusic"]
                                          inAppDataContainer:container
                                                       reason:&reason],
                  @"Application Support non-cache dirs must not be cleanup targets");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Library/Application Support/CloudMusic/Database/Cache/sub/deep"]
                                          inAppDataContainer:container
                                                       reason:&reason],
                  @"Over-deep Application Support paths must not be cleanup targets");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Documents/abc/OpenData"]
                                          inAppDataContainer:container
                                                       reason:&reason],
                  @"Per-app rules must not apply without a bundle identifier");

        NSString *xin = @"com.tencent.xin";
        WQMAssert([WQMSafetyPolicy isAllowedCleanupPath:
                   [container stringByAppendingPathComponent:@"Documents/abc/OpenData"]
                                         inAppDataContainer:container
                                            bundleIdentifier:xin
                                                      reason:&reason],
                  @"WeChat OpenData should be allowed by per-app rule");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Documents/abc/OpenData"]
                                          inAppDataContainer:container
                                             bundleIdentifier:@"com.other.app"
                                                       reason:&reason],
                  @"Per-app rules must not apply to other apps");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Documents/abc/Media"]
                                          inAppDataContainer:container
                                             bundleIdentifier:xin
                                                       reason:&reason],
                  @"Non-matching per-app paths must remain rejected");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Documents/abc/OpenData/extra"]
                                          inAppDataContainer:container
                                             bundleIdentifier:xin
                                                       reason:&reason],
                  @"Per-app patterns must not match deeper paths");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Documents"]
                                          inAppDataContainer:container
                                                       reason:&reason],
                  @"Documents must not be a cleanup target");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Library/Preferences"]
                                          inAppDataContainer:container
                                                       reason:&reason],
                  @"Preferences must not be a cleanup target");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:
                    [container stringByAppendingPathComponent:@"Library/Caches/../../Documents"]
                                          inAppDataContainer:container
                                                       reason:&reason],
                  @"Parent traversal must not escape the allowlist");
        WQMAssert(![WQMSafetyPolicy isAllowedCleanupPath:@"/var/mobile/Library/Caches/com.apple.test"
                                          inAppDataContainer:@"/var/mobile"
                                                       reason:&reason],
                  @"System cache must remain protected");
        WQMAssert([WQMSafetyPolicy isProtectedSystemPath:@"/var/db/diagnostics/Persist"],
                  @"diagnostics must be protected");
        WQMAssert([WQMSafetyPolicy isProtectedSystemPath:@"/private/var/db/diagnostics/Persist"],
                  @"private diagnostics alias must be protected");
        WQMAssert([WQMSafetyPolicy isProtectedSystemPath:@"/private/var/containers/Shared/SystemGroup/test"],
                  @"SystemGroup must be protected");
        WQMAssert([WQMSafetyPolicy isProtectedSystemPath:@"/private/var/mobile/Library/Caches/com.apple.test"],
                  @"system cache alias must be protected");

        WQMConfirmationGate *gate = [WQMConfirmationGate new];
        WQMAssert(![gate authorizeExecutionForOperation:@"clean:test"],
                  @"Final authorization must fail before the scope stage");
        WQMAssert([gate beginForOperation:@"clean:test"], @"A valid operation ID must begin");
        WQMAssert(![gate acknowledgeScopeForOperation:@"other"], @"A different operation cannot advance");
        WQMAssert([gate acknowledgeScopeForOperation:@"clean:test"], @"Scope acknowledgement must advance");
        WQMAssert(![gate authorizeExecutionForOperation:@"other"], @"A different operation cannot authorize");
        WQMAssert([gate authorizeExecutionForOperation:@"clean:test"], @"Final authorization must require the matching operation");
        [gate cancel];
        WQMAssert(gate.state == WQMConfirmationStateIdle, @"Cancel must reset the gate");

        WQMAssert([WQMBackupScopeDescriptor allDescriptors].count == 3,
                  @"All backup scopes must be described");
    }

    if (gFailures) {
        fprintf(stderr, "%lu safety test(s) failed\n", (unsigned long)gFailures);
        return 1;
    }
    printf("WQM safety tests passed\n");
    return 0;
}

