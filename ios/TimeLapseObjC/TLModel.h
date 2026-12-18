#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// A camera offered by the computer.
@interface TLCamera : NSObject
@property (nonatomic, copy) NSString *ident;
@property (nonatomic, copy) NSString *name;
+ (instancetype)fromDict:(NSDictionary *)d;
@end

// One captured image.
@interface TLImage : NSObject
@property (nonatomic, copy) NSString *session;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) double mtime;
@property (nonatomic) long long size;
@property (nonatomic, readonly) NSString *ident;   // session/name
+ (instancetype)fromDict:(NSDictionary *)d;
@end

// One finished video.
@interface TLVideo : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) double mtime;
@property (nonatomic) long long size;
+ (instancetype)fromDict:(NSDictionary *)d;
@end

extern NSString * const TLModelStateChanged;   // state/cameras/connection changed
extern NSString * const TLModelImagesChanged;
extern NSString * const TLModelVideosChanged;
extern NSString * const TLModelNotice;         // userInfo[@"message"]

// Talks to the ResinLapse desktop web API and keeps the UI's data current.
@interface TLModel : NSObject

@property (nonatomic, readonly, nullable) NSURL *baseURL;
@property (nonatomic, readonly) NSString *serverDisplayName;

// Latest state
@property (nonatomic, readonly) NSString *phase;      // idle|capturing|encoding|verifying
@property (nonatomic, readonly) NSString *message;
@property (nonatomic, readonly) NSString *cameraError;
@property (nonatomic, readonly) NSString *selectedCameraID;
@property (nonatomic, readonly) NSArray<TLCamera *> *cameras;
@property (nonatomic, readonly) NSArray<TLImage *> *images;
@property (nonatomic, readonly) NSArray<TLVideo *> *videos;
@property (nonatomic, readonly) BOOL connectionLost;
@property (nonatomic, readonly) BOOL hasServer;

+ (instancetype)shared;

// Validates and probes the address; completion gets nil on success or an error message.
- (void)connectTo:(NSString *)address completion:(void (^)(NSString * _Nullable error))completion;
- (void)disconnect;

- (void)startPolling;
- (void)stopPolling;
- (void)refreshStateRescan:(BOOL)rescan;

- (void)selectCameraID:(NSString *)cameraID;
- (void)startOrStop;

- (NSURL *)streamURL;
- (NSURL *)thumbnailURLForImage:(TLImage *)image;
- (NSURL *)fullURLForImage:(TLImage *)image;

// Downloads a video to a temp file; completion runs on the main thread.
- (void)downloadVideo:(TLVideo *)video
           completion:(void (^)(NSURL * _Nullable fileURL, NSString * _Nullable error))completion;

@end

NS_ASSUME_NONNULL_END
