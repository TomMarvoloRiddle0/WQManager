#import <Foundation/Foundation.h>

@class WQMBackupRecord;
NS_ASSUME_NONNULL_BEGIN

@interface WQMMigrationCode : NSObject
@property (nonatomic, readonly) NSURL *URL;
@property (nonatomic, readonly) NSString *digest;
+ (nullable NSString *)codeWithDownloadURL:(NSURL *)url digest:(NSString *)digest;
+ (nullable instancetype)parse:(NSString *)code;
@end

@interface WQMMigrationTransfer : NSObject
/// Call on the main thread. Reports bytes, then verification, then publication.
- (void)receiveCode:(WQMMigrationCode *)code
           progress:(void (^)(int64_t received, int64_t total))progress
          verifying:(void (^)(void))verifying
          importing:(void (^)(void))importing
         completion:(void (^)(WQMBackupRecord *_Nullable backup, NSError *_Nullable error))completion;
- (void)cancel;
@end

NS_ASSUME_NONNULL_END
