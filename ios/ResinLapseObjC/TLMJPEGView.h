#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// Shows the computer's live camera feed by playing its MJPEG stream.
// Reconnects by itself if the stream drops. Call stop before it goes away.
@interface TLMJPEGView : UIView

- (void)startWithURL:(NSURL *)url;
- (void)stop;

@end

NS_ASSUME_NONNULL_END
