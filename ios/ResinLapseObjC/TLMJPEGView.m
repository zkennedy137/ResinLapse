#import "TLMJPEGView.h"

@interface TLMJPEGView () <NSURLSessionDataDelegate>
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong, nullable) NSURLSession *session;
@property (nonatomic, strong, nullable) NSURL *url;
@property (nonatomic, strong) NSMutableData *buffer;
@property (nonatomic) long long expected;
@property (nonatomic) NSUInteger generation;   // guards against stale reconnects
@end

@implementation TLMJPEGView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.blackColor;
        self.clipsToBounds = YES;
        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFit;
        _imageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_imageView];
        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        _spinner.color = UIColor.whiteColor;
        _spinner.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin |
                                    UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
        _spinner.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
        [self addSubview:_spinner];
        [_spinner startAnimating];
        _buffer = [NSMutableData data];
        _expected = -1;
    }
    return self;
}

- (void)startWithURL:(NSURL *)url {
    if (self.url && [self.url isEqual:url] && self.session) return;
    [self stop];
    self.url = url;
    [self open];
}

- (void)open {
    if (!self.url) return;
    self.generation++;
    [self.buffer setLength:0];
    self.expected = -1;
    NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    cfg.timeoutIntervalForRequest = 15;
    cfg.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    NSOperationQueue *q = [NSOperationQueue new];
    q.maxConcurrentOperationCount = 1;
    self.session = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:q];
    [[self.session dataTaskWithURL:self.url] resume];
}

- (void)stop {
    self.generation++;
    [self.session invalidateAndCancel];
    self.session = nil;
    self.url = nil;
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
didReceiveResponse:(NSURLResponse *)response
 completionHandler:(void (^)(NSURLSessionResponseDisposition))completionHandler {
    [self flush];
    self.expected = response.expectedContentLength;
    completionHandler(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    [self.buffer appendData:data];
    if (self.expected > 0 && (long long)self.buffer.length >= self.expected) [self flush];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    NSUInteger gen = self.generation;
    // Stream ended (computer asleep, Wi-Fi blip, or camera idle): retry shortly.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gen != self.generation || !self.url) return;
        [self.session invalidateAndCancel];
        self.session = nil;
        [self open];
    });
}

- (void)flush {
    if (self.buffer.length == 0) return;
    NSData *frame = [self.buffer copy];
    [self.buffer setLength:0];
    UIImage *img = [UIImage imageWithData:frame];
    if (!img) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        self.imageView.image = img;
        [self.spinner stopAnimating];
    });
}

- (void)dealloc { [self.session invalidateAndCancel]; }

@end
