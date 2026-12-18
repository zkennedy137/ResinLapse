#import "TLAppDelegate.h"

@implementation TLAppDelegate

- (BOOL)application:(UIApplication *)application
didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    return YES;
}

- (UISceneConfiguration *)application:(UIApplication *)application
configurationForConnectingSceneSession:(UISceneSession *)connectingSceneSession
                             options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"Default"
                                                                 sessionRole:connectingSceneSession.role];
    config.delegateClass = NSClassFromString(@"TLSceneDelegate");
    return config;
}

@end
