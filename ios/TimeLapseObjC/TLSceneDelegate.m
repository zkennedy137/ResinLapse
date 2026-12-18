#import <UIKit/UIKit.h>
#import "TLModel.h"
#import "TLConnectViewController.h"
#import "TLMainViewController.h"

// Owns the window and swaps between the connect screen and the main screen.
@interface TLSceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation TLSceneDelegate

- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
      options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    [self showRoot];
    [self.window makeKeyAndVisible];
}

- (void)showRoot {
    if ([TLModel shared].hasServer) {
        [self showMain];
    } else {
        [self showConnect];
    }
}

- (void)showConnect {
    TLConnectViewController *connect = [TLConnectViewController new];
    __weak typeof(self) weakSelf = self;
    connect.onConnected = ^{ [weakSelf showMain]; };
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:connect];
}

- (void)showMain {
    TLMainViewController *main = [TLMainViewController new];
    __weak typeof(self) weakSelf = self;
    main.onDisconnected = ^{ [weakSelf showConnect]; };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:main];
    [self crossfadeTo:nav];
}

- (void)crossfadeTo:(UIViewController *)vc {
    if (!self.window.rootViewController) { self.window.rootViewController = vc; return; }
    [UIView transitionWithView:self.window duration:0.3
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{ self.window.rootViewController = vc; }
                    completion:nil];
}

- (void)sceneDidBecomeActive:(UIScene *)scene {
    if ([TLModel shared].hasServer) [[TLModel shared] startPolling];
}

- (void)sceneWillResignActive:(UIScene *)scene {
    [[TLModel shared] stopPolling];
}

@end
