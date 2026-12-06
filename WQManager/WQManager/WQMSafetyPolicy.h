#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, WQMConfirmationState) {
    WQMConfirmationStateIdle = 0,
    WQMConfirmationStateScopeAcknowledged,
    WQMConfirmationStateAuthorized,
};

@interface WQMSafetyPolicy : NSObject

+ (NSArray<NSString *> *)allowedCleanupRelativePaths;
+ (NSArray<NSString *> *)protectedAbsolutePaths;

+ (BOOL)isAllowedCleanupPath:(NSString *)targetPath
      inAppDataContainer:(NSString *)containerPath
                   reason:(NSString *_Nullable *_Nullable)reason;

// 与上面的三参版本一致，但会额外参考 App 的个性化清理规则：
// 1) Application Support 内名称含 cache 的缓存目录（所有 App 均可）；
// 2) 按 BundleID 配置的通配缓存路径（如微信的 Documents/*/OpenData）。
+ (BOOL)isAllowedCleanupPath:(NSString *)targetPath
      inAppDataContainer:(NSString *)containerPath
         bundleIdentifier:(nullable NSString *)bundleIdentifier
                  reason:(NSString *_Nullable *_Nullable)reason;

// 按 BundleID 返回额外的清理路径通配规则（单个 * 组件），无规则时返回 nil。
+ (nullable NSDictionary<NSString *, NSArray<NSString *> *> *)perAppCleanupPathPatterns;

+ (BOOL)isProtectedSystemPath:(NSString *)path;

@end

@interface WQMConfirmationGate : NSObject

@property (nonatomic, copy, readonly, nullable) NSString *operationIdentifier;
@property (nonatomic, readonly) WQMConfirmationState state;

- (BOOL)beginForOperation:(NSString *)operationIdentifier;
- (BOOL)acknowledgeScopeForOperation:(NSString *)operationIdentifier;
- (BOOL)authorizeExecutionForOperation:(NSString *)operationIdentifier;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END

