#import <Foundation/Foundation.h>

@class WQMAppModel;
@class WQMBackupRecord;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, WQMRestorePartImpact) {
    WQMRestorePartImpactUnknown,
    WQMRestorePartImpactUnchanged,
    WQMRestorePartImpactAdd,
    WQMRestorePartImpactReplace,
    WQMRestorePartImpactClear,
    WQMRestorePartImpactEmpty,
};

@interface WQMRestoreService : NSObject

/// Cancel the returned progress to abandon an inspection. Completion is suppressed when cancelled.
+ (NSProgress *)inspectBackup:(WQMBackupRecord *)backup
             targetApp:(nullable WQMAppModel *)app
            completion:(void (^)(BOOL verified, NSDictionary<NSString *, NSNumber *> *impacts,
                                 NSString *_Nullable message))completion;

- (void)restoreBackup:(WQMBackupRecord *)backup
                toApp:(WQMAppModel *)app
             progress:(nullable void (^)(NSString *status))progress
           completion:(void (^)(BOOL success, NSString *message, NSError *_Nullable error))completion;

+ (void)setRecoveryRootForTesting:(nullable NSString *)root;
+ (nullable NSString *)activeRecoverySummary;
+ (NSArray<NSString *> *)pendingRecoveryBackupPaths;
+ (void)recoverActiveRecoveryWithProgress:(nullable void (^)(NSString *status))progress
                                completion:(void (^)(BOOL success, NSString *message,
                                                     NSError *_Nullable error))completion;

@end

NS_ASSUME_NONNULL_END

