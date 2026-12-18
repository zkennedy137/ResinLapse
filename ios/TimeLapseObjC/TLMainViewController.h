#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Main screen: live feed, camera menu, start/stop, finished videos, and the
// slide-in images sidebar.
@interface TLMainViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onDisconnected)(void);
@end

NS_ASSUME_NONNULL_END
