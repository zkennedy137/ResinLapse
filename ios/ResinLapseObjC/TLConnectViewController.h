#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// First screen: asks for the computer's address and connects.
@interface TLConnectViewController : UIViewController
@property (nonatomic, copy, nullable) void (^onConnected)(void);
@end

NS_ASSUME_NONNULL_END
