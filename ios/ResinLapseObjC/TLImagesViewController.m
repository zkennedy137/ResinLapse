#import "TLImagesViewController.h"
#import "TLModel.h"

// Shared thumbnail cache + loader, so scrolling doesn't refetch.
static NSCache *TLThumbCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 600; });
    return cache;
}

#pragma mark - Cell

@interface TLThumbCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *thumb;
@property (nonatomic, strong) UILabel *caption;
@property (nonatomic, copy) NSString *loadingKey;   // guards against reused-cell races
@end

@implementation TLThumbCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _thumb = [UIImageView new];
        _thumb.contentMode = UIViewContentModeScaleAspectFill;
        _thumb.clipsToBounds = YES;
        _thumb.backgroundColor = UIColor.secondarySystemFillColor;
        _thumb.layer.cornerRadius = 6;
        _thumb.translatesAutoresizingMaskIntoConstraints = NO;
        _caption = [UILabel new];
        _caption.font = [UIFont systemFontOfSize:11];
        _caption.textColor = UIColor.secondaryLabelColor;
        _caption.translatesAutoresizingMaskIntoConstraints = NO;
        [self.contentView addSubview:_thumb];
        [self.contentView addSubview:_caption];
        [NSLayoutConstraint activateConstraints:@[
            [_thumb.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
            [_thumb.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_thumb.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
            [_thumb.heightAnchor constraintEqualToAnchor:_thumb.widthAnchor multiplier:0.75],
            [_caption.topAnchor constraintEqualToAnchor:_thumb.bottomAnchor constant:3],
            [_caption.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor],
            [_caption.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor],
        ]];
    }
    return self;
}
- (void)prepareForReuse { [super prepareForReuse]; self.thumb.image = nil; self.loadingKey = nil; }
@end

#pragma mark - Viewer

@interface TLImageViewer : UIViewController
@property (nonatomic, strong) TLImage *image;
@end

@implementation TLImageViewer
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    self.title = self.image.name;
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self action:@selector(done)];
    UIImageView *iv = [[UIImageView alloc] initWithFrame:self.view.bounds];
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:iv];
    UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    spin.color = UIColor.whiteColor;
    spin.center = CGPointMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds));
    spin.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin |
                            UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    [self.view addSubview:spin];
    [spin startAnimating];
    NSURL *url = [[TLModel shared] fullURLForImage:self.image];
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *img = data ? [UIImage imageWithData:data] : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            [spin stopAnimating];
            if (img) { iv.image = img; }
            else {
                UILabel *l = [UILabel new];
                l.text = @"This image is no longer available. It may have been deleted after the video was built.";
                l.numberOfLines = 0; l.textColor = UIColor.whiteColor; l.textAlignment = NSTextAlignmentCenter;
                l.frame = CGRectInset(self.view.bounds, 24, 0);
                l.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
                [self.view addSubview:l];
            }
        });
    }] resume];
}
- (void)done { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

#pragma mark - Images grid

@interface TLImagesViewController () <UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) UISegmentedControl *sort;
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) NSArray<TLImage *> *sorted;
@end

@implementation TLImagesViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.secondarySystemBackgroundColor;

    UILabel *title = [UILabel new];
    title.text = @"Images";
    title.font = [UIFont boldSystemFontOfSize:17];
    self.countLabel = [UILabel new];
    self.countLabel.font = [UIFont systemFontOfSize:15];
    self.countLabel.textColor = UIColor.secondaryLabelColor;

    NSInteger saved = [[NSUserDefaults standardUserDefaults] integerForKey:@"imageSort"];
    self.sort = [[UISegmentedControl alloc] initWithItems:@[@"Newest", @"Oldest", @"Name"]];
    self.sort.selectedSegmentIndex = (saved >= 0 && saved <= 2) ? saved : 0;
    [self.sort addTarget:self action:@selector(sortChanged) forControlEvents:UIControlEventValueChanged];

    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[title, self.countLabel, [UIView new]]];
    header.axis = UILayoutConstraintAxisHorizontal; header.spacing = 6; header.alignment = UIStackViewAlignmentCenter;

    UICollectionViewFlowLayout *layout = [UICollectionViewFlowLayout new];
    layout.minimumInteritemSpacing = 8;
    layout.minimumLineSpacing = 10;
    layout.sectionInset = UIEdgeInsetsMake(10, 10, 10, 10);
    self.grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.grid.backgroundColor = UIColor.clearColor;
    self.grid.dataSource = self;
    self.grid.delegate = self;
    self.grid.alwaysBounceVertical = YES;
    [self.grid registerClass:TLThumbCell.class forCellWithReuseIdentifier:@"cell"];

    self.emptyLabel = [UILabel new];
    self.emptyLabel.text = @"No images yet. Images appear here while a time lapse is recording.";
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.textColor = UIColor.secondaryLabelColor;
    self.emptyLabel.font = [UIFont systemFontOfSize:14];

    // Every view must be in the hierarchy before its constraints are activated,
    // otherwise Auto Layout throws "no common ancestor" and the app crashes.
    for (UIView *v in @[header, self.sort, self.grid, self.emptyLabel]) {
        v.translatesAutoresizingMaskIntoConstraints = NO;
        [self.view addSubview:v];
    }
    UILayoutGuide *g = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:g.topAnchor constant:10],
        [header.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],
        [header.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],
        [self.sort.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:8],
        [self.sort.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],
        [self.sort.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],
        [self.grid.topAnchor constraintEqualToAnchor:self.sort.bottomAnchor constant:8],
        [self.grid.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.grid.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.grid.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.emptyLabel.centerYAnchor constraintEqualToAnchor:self.grid.centerYAnchor],
        [self.emptyLabel.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:24],
        [self.emptyLabel.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-24],
    ]];

    [self resort];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(imagesChanged)
                                                 name:TLModelImagesChanged object:nil];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver:self]; }

- (void)imagesChanged { [self resort]; [self.grid reloadData]; }
- (void)sortChanged {
    [[NSUserDefaults standardUserDefaults] setInteger:self.sort.selectedSegmentIndex forKey:@"imageSort"];
    [self resort];
    [self.grid reloadData];
}

- (void)resort {
    NSArray<TLImage *> *items = [TLModel shared].images;
    NSComparator cmp;
    switch (self.sort.selectedSegmentIndex) {
        case 1: cmp = ^(TLImage *a, TLImage *b) {  // oldest first
            if (a.mtime != b.mtime) return a.mtime < b.mtime ? NSOrderedAscending : NSOrderedDescending;
            return [a.ident compare:b.ident]; }; break;
        case 2: cmp = ^(TLImage *a, TLImage *b) { return [a.ident compare:b.ident]; }; break;
        default: cmp = ^(TLImage *a, TLImage *b) {  // newest first
            if (a.mtime != b.mtime) return a.mtime > b.mtime ? NSOrderedAscending : NSOrderedDescending;
            return [b.ident compare:a.ident]; }; break;
    }
    self.sorted = [items sortedArrayUsingComparator:cmp];
    self.countLabel.text = items.count ? [NSString stringWithFormat:@"(%lu)", (unsigned long)items.count] : @"";
    self.emptyLabel.hidden = items.count > 0;
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return self.sorted.count; }

- (UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    TLThumbCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"cell" forIndexPath:ip];
    TLImage *image = self.sorted[ip.item];
    cell.caption.text = image.name;
    NSString *key = image.ident;
    cell.loadingKey = key;
    UIImage *cached = [TLThumbCache() objectForKey:key];
    if (cached) { cell.thumb.image = cached; return cell; }
    cell.thumb.image = nil;
    NSURL *url = [[TLModel shared] thumbnailURLForImage:image];
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *r, NSError *e) {
        UIImage *img = data ? [UIImage imageWithData:data] : nil;
        if (!img) return;
        [TLThumbCache() setObject:img forKey:key];
        dispatch_async(dispatch_get_main_queue(), ^{
            if ([cell.loadingKey isEqualToString:key]) cell.thumb.image = img;
        });
    }] resume];
    return cell;
}

- (CGSize)collectionView:(UICollectionView *)cv layout:(UICollectionViewLayout *)layout
  sizeForItemAtIndexPath:(NSIndexPath *)ip {
    CGFloat available = cv.bounds.size.width - 20;
    NSInteger cols = MAX(2, (NSInteger)(available / 120));
    CGFloat w = floorf((available - (cols - 1) * 8) / cols);
    return CGSizeMake(w, w * 0.75 + 18);
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    [cv deselectItemAtIndexPath:ip animated:YES];
    TLImageViewer *viewer = [TLImageViewer new];
    viewer.image = self.sorted[ip.item];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:viewer];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
