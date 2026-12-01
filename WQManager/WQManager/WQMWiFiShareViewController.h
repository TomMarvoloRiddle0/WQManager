#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface WQMWiFiShareViewController : UITableViewController

/// Takes ownership of a disposable copy in its own staging directory.
- (instancetype)initWithStagedFile:(NSURL *)file;
- (instancetype)initWithStagedFile:(NSURL *)file migrationDigest:(nullable NSString *)digest;

@end

NS_ASSUME_NONNULL_END
