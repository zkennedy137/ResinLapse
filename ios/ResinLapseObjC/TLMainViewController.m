#import "TLMainViewController.h"
#import "TLImagesViewController.h"
#import "TLModel.h"
#import "TLMJPEGView.h"

#pragma mark - Full-screen live viewer

@interface TLFullScreenViewController : UIViewController
@property (nonatomic, strong) TLMJPEGView *feed;
@end

@implementation TLFullScreenViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.feed = [[TLMJPEGView alloc] initWithFrame:self.view.bounds];
    self.feed.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.feed];

    UIButton *close = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageConfiguration *cfg = [UIImageSymbolConfiguration configurationWithPointSize:22 weight:UIImageSymbolWeightBold];
    [close setImage:[UIImage systemImageNamed:@"xmark.circle.fill" withConfiguration:cfg] forState:UIControlStateNormal];
    close.tintColor = [UIColor colorWithWhite:1 alpha:0.9];
    close.translatesAutoresizingMaskIntoConstraints = NO;
    [close addTarget:self action:@selector(done) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:close];
    [NSLayoutConstraint activateConstraints:@[
        [close.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:8],
        [close.trailingAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor constant:-12],
    ]];
    [self.view addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(done)]];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.feed startWithURL:[[TLModel shared] streamURL]];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.feed stop];
}

- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAllButUpsideDown; }

@end

@interface TLMainViewController ()
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *statusDot;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *cameraButton;
@property (nonatomic, strong) TLMJPEGView *feed;
@property (nonatomic, strong) UILabel *feedError;
@property (nonatomic, strong) UIButton *startButton;
@property (nonatomic, strong) UIStackView *videoList;
@property (nonatomic, strong) UILabel *videoEmpty;

// Sidebar
@property (nonatomic, strong) UIView *dimView;
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) NSLayoutConstraint *panelTrailing;
@property (nonatomic, strong) TLImagesViewController *imagesVC;
@property (nonatomic) BOOL sidebarOpen;
@property (nonatomic) CGFloat panelWidth;

@property (nonatomic) BOOL downloading;
@property (nonatomic, copy) NSString *lastVideoSignature;
@end

@implementation TLMainViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"ResinLapse";
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
                                         style:UIBarButtonItemStylePlain target:self action:@selector(showServer)];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"sidebar.right"]
                                         style:UIBarButtonItemStylePlain target:self action:@selector(toggleSidebar)];

    [self buildContent];
    [self buildSidebar];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(stateChanged) name:TLModelStateChanged object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(videosChanged) name:TLModelVideosChanged object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(noticed:) name:TLModelNotice object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [[TLModel shared] startPolling];
    [self.feed startWithURL:[[TLModel shared] streamURL]];
    [self stateChanged];
    [self videosChanged];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.feed stop];
}

#pragma mark - Content

- (void)buildContent {
    self.scroll = [UIScrollView new];
    self.scroll.alwaysBounceVertical = YES;
    self.scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.scroll];
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.scroll.topAnchor constraintEqualToAnchor:g.topAnchor],
        [self.scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];

    // status row
    self.statusDot = [UIView new];
    self.statusDot.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusDot.layer.cornerRadius = 4.5;
    self.statusDot.backgroundColor = UIColor.systemGrayColor;
    [self.statusDot.widthAnchor constraintEqualToConstant:9].active = YES;
    [self.statusDot.heightAnchor constraintEqualToConstant:9].active = YES;
    self.statusLabel = [UILabel new];
    self.statusLabel.font = [UIFont systemFontOfSize:14];
    self.statusLabel.textColor = UIColor.secondaryLabelColor;
    self.statusLabel.numberOfLines = 0;
    UIStackView *statusRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.statusDot, self.statusLabel]];
    statusRow.spacing = 8; statusRow.alignment = UIStackViewAlignmentCenter;

    // camera row
    UILabel *camLabel = [UILabel new];
    camLabel.text = @"Camera"; camLabel.font = [UIFont systemFontOfSize:15];
    self.cameraButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.cameraButton setTitle:@"—" forState:UIControlStateNormal];
    self.cameraButton.titleLabel.font = [UIFont systemFontOfSize:15];
    self.cameraButton.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.cameraButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentTrailing;
    [self.cameraButton addTarget:self action:@selector(pickCamera) forControlEvents:UIControlEventTouchUpInside];
    [self.cameraButton setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    UIButton *refresh = [UIButton buttonWithType:UIButtonTypeSystem];
    [refresh setImage:[UIImage systemImageNamed:@"arrow.clockwise"] forState:UIControlStateNormal];
    [refresh addTarget:self action:@selector(rescanCameras) forControlEvents:UIControlEventTouchUpInside];
    UIStackView *camRow = [[UIStackView alloc] initWithArrangedSubviews:@[camLabel, self.cameraButton, refresh]];
    camRow.spacing = 8; camRow.alignment = UIStackViewAlignmentCenter;

    // feed
    self.feed = [TLMJPEGView new];
    self.feed.translatesAutoresizingMaskIntoConstraints = NO;
    self.feed.layer.cornerRadius = 12;
    self.feed.clipsToBounds = YES;
    [self.feed.heightAnchor constraintEqualToAnchor:self.feed.widthAnchor multiplier:9.0/16.0].active = YES;
    self.feedError = [UILabel new];
    self.feedError.numberOfLines = 0;
    self.feedError.textAlignment = NSTextAlignmentCenter;
    self.feedError.textColor = UIColor.whiteColor;
    self.feedError.font = [UIFont systemFontOfSize:13];
    self.feedError.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
    self.feedError.translatesAutoresizingMaskIntoConstraints = NO;
    self.feedError.hidden = YES;
    [self.feed addSubview:self.feedError];
    [NSLayoutConstraint activateConstraints:@[
        [self.feedError.leadingAnchor constraintEqualToAnchor:self.feed.leadingAnchor],
        [self.feedError.trailingAnchor constraintEqualToAnchor:self.feed.trailingAnchor],
        [self.feedError.centerYAnchor constraintEqualToAnchor:self.feed.centerYAnchor],
        [self.feedError.heightAnchor constraintEqualToAnchor:self.feed.heightAnchor],
    ]];

    // Tap the feed, or the corner button, to view it full screen.
    self.feed.userInteractionEnabled = YES;
    [self.feed addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openFullScreen)]];
    UIButton *expand = [UIButton buttonWithType:UIButtonTypeSystem];
    UIImageConfiguration *ec = [UIImageSymbolConfiguration configurationWithPointSize:16 weight:UIImageSymbolWeightSemibold];
    [expand setImage:[UIImage systemImageNamed:@"arrow.up.left.and.arrow.down.right" withConfiguration:ec] forState:UIControlStateNormal];
    expand.tintColor = UIColor.whiteColor;
    expand.backgroundColor = [UIColor colorWithWhite:0 alpha:0.4];
    expand.layer.cornerRadius = 8;
    expand.translatesAutoresizingMaskIntoConstraints = NO;
    [expand addTarget:self action:@selector(openFullScreen) forControlEvents:UIControlEventTouchUpInside];
    [self.feed addSubview:expand];
    [NSLayoutConstraint activateConstraints:@[
        [expand.trailingAnchor constraintEqualToAnchor:self.feed.trailingAnchor constant:-8],
        [expand.bottomAnchor constraintEqualToAnchor:self.feed.bottomAnchor constant:-8],
        [expand.widthAnchor constraintEqualToConstant:36],
        [expand.heightAnchor constraintEqualToConstant:36],
    ]];

    // start/stop
    self.startButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.startButton.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [self.startButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.startButton.layer.cornerRadius = 10;
    [self.startButton.heightAnchor constraintEqualToConstant:48].active = YES;
    [self.startButton addTarget:self action:@selector(startStop) forControlEvents:UIControlEventTouchUpInside];

    // videos
    UILabel *videosTitle = [UILabel new];
    videosTitle.text = @"Time-lapse videos";
    videosTitle.font = [UIFont boldSystemFontOfSize:17];
    self.videoEmpty = [UILabel new];
    self.videoEmpty.text = @"No videos yet. Finished time lapses are listed here.";
    self.videoEmpty.font = [UIFont systemFontOfSize:14];
    self.videoEmpty.textColor = UIColor.secondaryLabelColor;
    self.videoEmpty.numberOfLines = 0;
    self.videoList = [UIStackView new];
    self.videoList.axis = UILayoutConstraintAxisVertical;
    self.videoList.spacing = 0;

    UIStackView *main = [[UIStackView alloc] initWithArrangedSubviews:@[
        statusRow, camRow, self.feed, self.startButton, videosTitle, self.videoEmpty, self.videoList]];
    main.axis = UILayoutConstraintAxisVertical;
    main.spacing = 16;
    main.translatesAutoresizingMaskIntoConstraints = NO;
    [main setCustomSpacing:8 afterView:videosTitle];
    [self.scroll addSubview:main];
    [NSLayoutConstraint activateConstraints:@[
        [main.topAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.topAnchor constant:16],
        [main.bottomAnchor constraintEqualToAnchor:self.scroll.contentLayoutGuide.bottomAnchor constant:-16],
        [main.leadingAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.leadingAnchor constant:16],
        [main.trailingAnchor constraintEqualToAnchor:self.scroll.frameLayoutGuide.trailingAnchor constant:-16],
    ]];
}

#pragma mark - Sidebar

- (void)buildSidebar {
    self.panelWidth = MIN(320, self.view.bounds.size.width * 0.86);

    self.dimView = [UIView new];
    self.dimView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.dimView.translatesAutoresizingMaskIntoConstraints = NO;
    self.dimView.alpha = 0;
    self.dimView.hidden = YES;
    [self.dimView addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(closeSidebar)]];
    [self.view addSubview:self.dimView];

    self.panel = [UIView new];
    self.panel.backgroundColor = UIColor.secondarySystemBackgroundColor;
    self.panel.translatesAutoresizingMaskIntoConstraints = NO;
    self.panel.layer.shadowColor = UIColor.blackColor.CGColor;
    self.panel.layer.shadowOpacity = 0.25;
    self.panel.layer.shadowRadius = 10;
    self.panel.layer.shadowOffset = CGSizeMake(-4, 0);
    [self.view addSubview:self.panel];

    self.imagesVC = [TLImagesViewController new];
    [self addChildViewController:self.imagesVC];
    self.imagesVC.view.frame = self.panel.bounds;
    self.imagesVC.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.panel addSubview:self.imagesVC.view];
    [self.imagesVC didMoveToParentViewController:self];

    self.panelTrailing = [self.panel.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:self.panelWidth];
    [NSLayoutConstraint activateConstraints:@[
        [self.dimView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.dimView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.dimView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.dimView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.panel.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.panel.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.panel.widthAnchor constraintEqualToConstant:self.panelWidth],
        self.panelTrailing,
        [self.imagesVC.view.topAnchor constraintEqualToAnchor:self.panel.topAnchor],
        [self.imagesVC.view.bottomAnchor constraintEqualToAnchor:self.panel.bottomAnchor],
        [self.imagesVC.view.leadingAnchor constraintEqualToAnchor:self.panel.leadingAnchor],
        [self.imagesVC.view.trailingAnchor constraintEqualToAnchor:self.panel.trailingAnchor],
    ]];
}

- (void)toggleSidebar { self.sidebarOpen ? [self closeSidebar] : [self openSidebar]; }

- (void)openSidebar {
    self.sidebarOpen = YES;
    self.dimView.hidden = NO;
    self.panelTrailing.constant = 0;
    [UIView animateWithDuration:0.25 animations:^{
        self.dimView.alpha = 1;
        [self.view layoutIfNeeded];
    }];
}

- (void)closeSidebar {
    self.sidebarOpen = NO;
    self.panelTrailing.constant = self.panelWidth;
    [UIView animateWithDuration:0.25 animations:^{
        self.dimView.alpha = 0;
        [self.view layoutIfNeeded];
    } completion:^(BOOL done) {
        if (!self.sidebarOpen) self.dimView.hidden = YES;
    }];
}

#pragma mark - State updates

- (void)stateChanged {
    TLModel *m = [TLModel shared];
    BOOL lost = m.connectionLost;
    NSString *phase = m.phase;
    self.statusLabel.text = lost ? @"Can't reach the computer. Retrying…" : m.message;
    self.statusDot.backgroundColor = lost ? UIColor.systemGrayColor
        : [phase isEqualToString:@"capturing"] ? UIColor.systemRedColor
        : [phase isEqualToString:@"idle"] ? UIColor.systemGrayColor
        : UIColor.systemYellowColor;

    // camera button
    NSString *name = nil;
    for (TLCamera *c in m.cameras) if ([c.ident isEqualToString:m.selectedCameraID]) name = c.name;
    self.cameraButton.enabled = m.cameras.count > 0;
    [self.cameraButton setTitle:(m.cameras.count ? (name ?: @"Select camera") : @"No cameras found")
                       forState:UIControlStateNormal];

    // feed error overlay
    NSString *err = m.cameraError;
    self.feedError.hidden = (err.length == 0);
    self.feedError.text = err;

    // start/stop button
    NSString *title = [phase isEqualToString:@"capturing"] ? @"Stop and build video"
        : [phase isEqualToString:@"idle"] ? @"Start time lapse" : @"Building video…";
    [self.startButton setTitle:title forState:UIControlStateNormal];
    BOOL busy = [phase isEqualToString:@"encoding"] || [phase isEqualToString:@"verifying"];
    self.startButton.enabled = !lost && !busy;
    self.startButton.backgroundColor = [phase isEqualToString:@"capturing"] ? UIColor.systemRedColor : self.view.tintColor;
    self.startButton.alpha = self.startButton.enabled ? 1 : 0.5;
}

- (void)videosChanged {
    NSArray<TLVideo *> *videos = [TLModel shared].videos;
    NSString *sig = [NSString stringWithFormat:@"%lu", (unsigned long)videos.count];
    for (TLVideo *v in videos) sig = [sig stringByAppendingFormat:@"|%@:%lld", v.name, v.size];
    if ([sig isEqualToString:self.lastVideoSignature]) return;
    self.lastVideoSignature = sig;

    self.videoEmpty.hidden = videos.count > 0;
    for (UIView *v in self.videoList.arrangedSubviews) { [self.videoList removeArrangedSubview:v]; [v removeFromSuperview]; }
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateStyle = NSDateFormatterMediumStyle; df.timeStyle = NSDateFormatterShortStyle;
    NSByteCountFormatter *bf = [NSByteCountFormatter new];
    NSInteger index = 0;
    for (TLVideo *v in videos) {
        [self.videoList addArrangedSubview:[self rowForVideo:v dateFormatter:df byteFormatter:bf index:index++]];
    }
}

- (UIView *)rowForVideo:(TLVideo *)video dateFormatter:(NSDateFormatter *)df
          byteFormatter:(NSByteCountFormatter *)bf index:(NSInteger)index {
    UILabel *name = [UILabel new];
    name.text = video.name; name.font = [UIFont systemFontOfSize:15]; name.numberOfLines = 0;
    UILabel *meta = [UILabel new];
    NSString *date = [df stringFromDate:[NSDate dateWithTimeIntervalSince1970:video.mtime]];
    meta.text = [NSString stringWithFormat:@"%@ · %@", date, [bf stringFromByteCount:video.size]];
    meta.font = [UIFont systemFontOfSize:12]; meta.textColor = UIColor.secondaryLabelColor;
    UIStackView *text = [[UIStackView alloc] initWithArrangedSubviews:@[name, meta]];
    text.axis = UILayoutConstraintAxisVertical; text.spacing = 2;

    UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"square.and.arrow.down"]];
    icon.tintColor = self.view.tintColor;
    icon.contentMode = UIViewContentModeScaleAspectFit;
    [icon.widthAnchor constraintEqualToConstant:22].active = YES;

    UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[text, icon]];
    row.axis = UILayoutConstraintAxisHorizontal; row.spacing = 12; row.alignment = UIStackViewAlignmentCenter;
    row.layoutMarginsRelativeArrangement = YES;
    row.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(10, 0, 10, 0);
    row.tag = index;

    UIView *divider = [UIView new];
    divider.backgroundColor = UIColor.separatorColor;
    [divider.heightAnchor constraintEqualToConstant:0.5].active = YES;
    UIStackView *cell = [[UIStackView alloc] initWithArrangedSubviews:@[row, divider]];
    cell.axis = UILayoutConstraintAxisVertical;

    row.userInteractionEnabled = YES;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(videoTapped:)];
    [row addGestureRecognizer:tap];
    return cell;
}

- (void)videoTapped:(UITapGestureRecognizer *)tap {
    if (self.downloading) return;
    NSInteger index = tap.view.tag;
    NSArray<TLVideo *> *videos = [TLModel shared].videos;
    if (index < 0 || index >= (NSInteger)videos.count) return;
    TLVideo *video = videos[index];
    self.downloading = YES;
    UIView *marker = tap.view;
    marker.alpha = 0.5;
    [[TLModel shared] downloadVideo:video completion:^(NSURL *fileURL, NSString *error) {
        self.downloading = NO;
        marker.alpha = 1;
        if (fileURL) {
            UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[fileURL]
                                                                               applicationActivities:nil];
            share.popoverPresentationController.sourceView = marker;
            share.popoverPresentationController.sourceRect = marker.bounds;
            [self presentViewController:share animated:YES completion:nil];
        } else {
            [self alert:error ?: @"Download failed."];
        }
    }];
}

#pragma mark - Actions

- (void)pickCamera {
    NSArray<TLCamera *> *cameras = [TLModel shared].cameras;
    if (cameras.count == 0) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Camera" message:nil
                                                          preferredStyle:UIAlertControllerStyleActionSheet];
    for (TLCamera *c in cameras) {
        BOOL current = [c.ident isEqualToString:[TLModel shared].selectedCameraID];
        NSString *title = current ? [@"✓ " stringByAppendingString:c.name] : c.name;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            [[TLModel shared] selectCameraID:c.ident];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = self.cameraButton;
    sheet.popoverPresentationController.sourceRect = self.cameraButton.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)rescanCameras { [[TLModel shared] refreshStateRescan:YES]; }
- (void)startStop { [[TLModel shared] startOrStop]; }

- (void)openFullScreen {
    TLFullScreenViewController *fs = [TLFullScreenViewController new];
    fs.modalPresentationStyle = UIModalPresentationFullScreen;
    fs.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [self presentViewController:fs animated:YES completion:nil];
}

- (void)showServer {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Server"
                      message:[NSString stringWithFormat:@"Connected to %@", [TLModel shared].serverDisplayName]
               preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Disconnect" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[TLModel shared] disconnect];
        if (self.onDisconnected) self.onDisconnected();
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.barButtonItem = self.navigationItem.leftBarButtonItem;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)noticed:(NSNotification *)note {
    NSString *msg = note.userInfo[@"message"];
    if (msg.length) [self alert:msg];
}

- (void)alert:(NSString *)message {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"ResinLapse" message:message
                                                      preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:a animated:YES completion:nil];
}

@end
