#import "TLModel.h"

NSString * const TLModelStateChanged = @"TLModelStateChanged";
NSString * const TLModelImagesChanged = @"TLModelImagesChanged";
NSString * const TLModelVideosChanged = @"TLModelVideosChanged";
NSString * const TLModelNotice = @"TLModelNotice";

static NSString * const kServerKey = @"serverAddress";

@implementation TLCamera
+ (instancetype)fromDict:(NSDictionary *)d {
    TLCamera *c = [TLCamera new];
    c.ident = [d[@"id"] isKindOfClass:NSString.class] ? d[@"id"] : @"";
    c.name = [d[@"name"] isKindOfClass:NSString.class] ? d[@"name"] : c.ident;
    return c;
}
@end

@implementation TLImage
+ (instancetype)fromDict:(NSDictionary *)d {
    TLImage *i = [TLImage new];
    i.session = [d[@"session"] isKindOfClass:NSString.class] ? d[@"session"] : @"";
    i.name = [d[@"name"] isKindOfClass:NSString.class] ? d[@"name"] : @"";
    i.mtime = [d[@"mtime"] respondsToSelector:@selector(doubleValue)] ? [d[@"mtime"] doubleValue] : 0;
    i.size = [d[@"size"] respondsToSelector:@selector(longLongValue)] ? [d[@"size"] longLongValue] : 0;
    return i;
}
- (NSString *)ident { return [NSString stringWithFormat:@"%@/%@", self.session, self.name]; }
@end

@implementation TLVideo
+ (instancetype)fromDict:(NSDictionary *)d {
    TLVideo *v = [TLVideo new];
    v.name = [d[@"name"] isKindOfClass:NSString.class] ? d[@"name"] : @"";
    v.mtime = [d[@"mtime"] respondsToSelector:@selector(doubleValue)] ? [d[@"mtime"] doubleValue] : 0;
    v.size = [d[@"size"] respondsToSelector:@selector(longLongValue)] ? [d[@"size"] longLongValue] : 0;
    return v;
}
@end

@interface TLModel ()
@property (nonatomic, strong, nullable) NSURL *baseURL;
@property (nonatomic, copy) NSString *phase;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, copy) NSString *cameraError;
@property (nonatomic, copy) NSString *selectedCameraID;
@property (nonatomic, strong) NSArray<TLCamera *> *cameras;
@property (nonatomic, strong) NSArray<TLImage *> *images;
@property (nonatomic, strong) NSArray<TLVideo *> *videos;
@property (nonatomic) BOOL connectionLost;
@property (nonatomic, strong) NSURLSession *session;
@property (nonatomic, strong, nullable) NSTimer *timer;
@property (nonatomic) NSInteger tick;
@end

@implementation TLModel

+ (instancetype)shared {
    static TLModel *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [TLModel new]; });
    return m;
}

- (instancetype)init {
    if ((self = [super init])) {
        _phase = @"idle"; _message = @"Connecting…"; _cameraError = @"";
        _selectedCameraID = @""; _cameras = @[]; _images = @[]; _videos = @[];
        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 8;
        cfg.waitsForConnectivity = NO;
        _session = [NSURLSession sessionWithConfiguration:cfg];
        NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kServerKey];
        if (saved) _baseURL = [self normalizeAddress:saved];
    }
    return self;
}

- (BOOL)hasServer { return self.baseURL != nil; }
- (NSString *)serverDisplayName {
    if (!self.baseURL) return @"";
    NSNumber *port = self.baseURL.port;
    return port ? [NSString stringWithFormat:@"%@:%@", self.baseURL.host, port] : self.baseURL.host;
}

// Accepts "192.168.1.20", "host:8080" or a full http(s):// URL. Defaults port 8080.
- (nullable NSURL *)normalizeAddress:(NSString *)address {
    NSString *text = [address stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length == 0) return nil;
    if ([text rangeOfString:@"://"].location == NSNotFound) text = [@"http://" stringByAppendingString:text];
    NSURLComponents *c = [NSURLComponents componentsWithString:text];
    NSString *scheme = c.scheme.lowercaseString;
    if (!c || !([scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"])) return nil;
    if (c.host.length == 0) return nil;
    if (c.port == nil) c.port = @8080;
    c.path = @""; c.query = nil; c.fragment = nil;
    return c.URL;
}

#pragma mark - Requests

- (void)getJSON:(NSString *)path query:(nullable NSString *)query
     completion:(void (^)(id _Nullable json, BOOL ok))completion {
    if (!self.baseURL) { completion(nil, NO); return; }
    NSURLComponents *c = [NSURLComponents componentsWithURL:[self.baseURL URLByAppendingPathComponent:path]
                                   resolvingAgainstBaseURL:NO];
    if (query) c.query = query;
    NSURLSessionDataTask *task = [self.session dataTaskWithURL:c.URL
            completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
        if (err || http.statusCode != 200 || !data) { completion(nil, NO); return; }
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        completion(json, json != nil);
    }];
    [task resume];
}

- (void)post:(NSString *)path body:(NSDictionary *)body
  completion:(void (^)(NSDictionary * _Nullable result, BOOL ok))completion {
    if (!self.baseURL) { completion(nil, NO); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[self.baseURL URLByAppendingPathComponent:path]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];
    NSURLSessionDataTask *task = [self.session dataTaskWithRequest:req
            completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
        if (err || http.statusCode != 200 || !data) { completion(nil, NO); return; }
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        completion([json isKindOfClass:NSDictionary.class] ? json : nil, YES);
    }];
    [task resume];
}

#pragma mark - Connecting

- (void)connectTo:(NSString *)address completion:(void (^)(NSString * _Nullable))completion {
    NSURL *candidate = [self normalizeAddress:address];
    if (!candidate) {
        completion(@"That doesn't look like an address. Try something like 192.168.1.20:8080.");
        return;
    }
    NSURL *previous = self.baseURL;
    self.baseURL = candidate;
    // Make the request directly so the underlying error can be shown — it tells
    // apart a blocked connection, a refused port, a DNS failure and a bad reply.
    NSURL *url = [candidate URLByAppendingPathComponent:@"api/state"];
    NSURLSessionDataTask *task = [self.session dataTaskWithURL:url
            completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
        id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        BOOL good = !err && http.statusCode == 200 && [json isKindOfClass:NSDictionary.class];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (good) {
                [[NSUserDefaults standardUserDefaults] setObject:candidate.absoluteString forKey:kServerKey];
                [self applyState:json];
                self.connectionLost = NO;
                [self post:TLModelStateChanged];
                completion(nil);
            } else {
                self.baseURL = previous;
                NSString *why = err ? err.localizedDescription
                    : http ? [NSString stringWithFormat:@"server replied %ld", (long)http.statusCode]
                    : @"no response";
                completion([NSString stringWithFormat:@"Could not reach ResinLapse at %@\n(%@)", candidate.host, why]);
            }
        });
    }];
    [task resume];
}

- (void)disconnect {
    [self stopPolling];
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:kServerKey];
    self.baseURL = nil;
    self.cameras = @[]; self.images = @[]; self.videos = @[];
    self.connectionLost = NO;
    [self post:TLModelStateChanged];
}

#pragma mark - Polling

- (void)startPolling {
    if (self.timer || !self.baseURL) return;
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer *t) {
        [self refreshStateRescan:NO];
        if (self.tick % 2 == 0) [self refreshImages];
        if (self.tick % 3 == 0) [self refreshVideos];
        self.tick++;
    }];
    [self.timer fire];
}

- (void)stopPolling { [self.timer invalidate]; self.timer = nil; }

- (void)refreshStateRescan:(BOOL)rescan {
    [self getJSON:@"api/state" query:(rescan ? @"refresh=1" : nil) completion:^(id json, BOOL ok) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok && [json isKindOfClass:NSDictionary.class]) {
                [self applyState:json];
                if (self.connectionLost) self.connectionLost = NO;
            } else {
                self.connectionLost = YES;
            }
            [self post:TLModelStateChanged];
        });
    }];
}

- (void)refreshImages {
    [self getJSON:@"api/images" query:nil completion:^(id json, BOOL ok) {
        if (!ok || ![json isKindOfClass:NSArray.class]) return;
        NSMutableArray *list = [NSMutableArray array];
        for (NSDictionary *d in json) if ([d isKindOfClass:NSDictionary.class]) [list addObject:[TLImage fromDict:d]];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.images = list;
            [[NSNotificationCenter defaultCenter] postNotificationName:TLModelImagesChanged object:self];
        });
    }];
}

- (void)refreshVideos {
    [self getJSON:@"api/videos" query:nil completion:^(id json, BOOL ok) {
        if (!ok || ![json isKindOfClass:NSArray.class]) return;
        NSMutableArray *list = [NSMutableArray array];
        for (NSDictionary *d in json) if ([d isKindOfClass:NSDictionary.class]) [list addObject:[TLVideo fromDict:d]];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.videos = list;
            [[NSNotificationCenter defaultCenter] postNotificationName:TLModelVideosChanged object:self];
        });
    }];
}

- (void)applyState:(NSDictionary *)d {
    self.phase = [d[@"phase"] isKindOfClass:NSString.class] ? d[@"phase"] : @"idle";
    self.message = [d[@"message"] isKindOfClass:NSString.class] ? d[@"message"] : @"";
    self.cameraError = [d[@"camera_error"] isKindOfClass:NSString.class] ? d[@"camera_error"] : @"";
    self.selectedCameraID = [d[@"camera_id"] isKindOfClass:NSString.class] ? d[@"camera_id"] : @"";
    NSMutableArray *cams = [NSMutableArray array];
    if ([d[@"cameras"] isKindOfClass:NSArray.class])
        for (NSDictionary *c in d[@"cameras"]) if ([c isKindOfClass:NSDictionary.class]) [cams addObject:[TLCamera fromDict:c]];
    self.cameras = cams;
}

#pragma mark - Actions

- (void)selectCameraID:(NSString *)cameraID {
    [self post:@"api/camera" body:@{@"id": cameraID ?: @""} completion:^(NSDictionary *r, BOOL ok) {
        [self afterAction:r ok:ok];
    }];
}

- (void)startOrStop {
    NSString *path = [self.phase isEqualToString:@"capturing"] ? @"api/stop" : @"api/start";
    [self post:path body:@{} completion:^(NSDictionary *r, BOOL ok) {
        [self afterAction:r ok:ok];
    }];
}

- (void)afterAction:(nullable NSDictionary *)r ok:(BOOL)ok {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *msg = ([r[@"ok"] boolValue] == NO && [r[@"message"] isKindOfClass:NSString.class]) ? r[@"message"] : nil;
        if (!ok) msg = @"The computer did not respond.";
        if (msg.length) [[NSNotificationCenter defaultCenter] postNotificationName:TLModelNotice object:self
                                                                          userInfo:@{@"message": msg}];
        [self refreshStateRescan:NO];
    });
}

#pragma mark - URLs

- (NSURL *)streamURL { return [self.baseURL URLByAppendingPathComponent:@"stream.mjpg"]; }
- (NSURL *)thumbnailURLForImage:(TLImage *)image {
    return [[[self.baseURL URLByAppendingPathComponent:@"thumb"]
             URLByAppendingPathComponent:image.session] URLByAppendingPathComponent:image.name];
}
- (NSURL *)fullURLForImage:(TLImage *)image {
    return [[[self.baseURL URLByAppendingPathComponent:@"img"]
             URLByAppendingPathComponent:image.session] URLByAppendingPathComponent:image.name];
}

- (void)downloadVideo:(TLVideo *)video completion:(void (^)(NSURL * _Nullable, NSString * _Nullable))completion {
    if (!self.baseURL) { completion(nil, @"Not connected."); return; }
    NSURL *url = [self.baseURL URLByAppendingPathComponent:@"video"];
    url = [url URLByAppendingPathComponent:video.name];
    NSURLSessionDownloadTask *task = [self.session downloadTaskWithURL:url
            completionHandler:^(NSURL *location, NSURLResponse *resp, NSError *err) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)resp;
        if (err || http.statusCode != 200 || !location) {
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil, @"Download failed."); });
            return;
        }
        NSURL *dest = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:video.name];
        [NSFileManager.defaultManager removeItemAtURL:dest error:NULL];
        NSError *moveErr = nil;
        [NSFileManager.defaultManager moveItemAtURL:location toURL:dest error:&moveErr];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (moveErr) completion(nil, @"Could not save the download.");
            else completion(dest, nil);
        });
    }];
    [task resume];
}

- (void)post:(NSString *)name {
    [[NSNotificationCenter defaultCenter] postNotificationName:name object:self];
}

@end
