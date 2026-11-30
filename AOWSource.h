#pragma once
// Include in a single ARC implementation file. Link Foundation, UIKit and ImageIO.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>

static const NSUInteger AOWImageLimit = 16 * 1024 * 1024;
static const NSUInteger AOWMetadataLimit = 256 * 1024;
typedef void (^AOWImageResult)(UIImage *);
typedef void (^AOWBytesResult)(NSData *);

static NSString *AOWSourceString(id value) {
    return [value isKindOfClass:NSString.class] ? value : nil;
}

static NSDictionary *AOWSourceDictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static BOOL AOWIsHTTPS(NSURL *url) {
    return [url.scheme.lowercaseString isEqualToString:@"https"] && url.host.length && !url.user && !url.password;
}

static NSURL *AOWSourceURL(id value, NSURL *base) {
    NSString *text = AOWSourceString(value);
    if (!text.length) return nil;
    NSURL *url = [NSURL URLWithString:text relativeToURL:base].absoluteURL;
    return AOWIsHTTPS(url) ? url : nil;
}

// One task per delegate. NSURLSession delivers its callbacks on a serial queue.
@interface AOWSourceTransfer : NSObject <NSURLSessionDataDelegate>
@property(nonatomic) NSUInteger limit;
@property(nonatomic, strong) NSMutableData *bytes;
@property(nonatomic, copy) AOWBytesResult completion;
@end

@implementation AOWSourceTransfer
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))handler {
    // Authenticated API requests must never forward the key in a redirect.
    handler(AOWIsHTTPS(request.URL) && ![task.originalRequest valueForHTTPHeaderField:@"Authorization"] ? request : nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))handler {
    NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
    BOOL allow = AOWIsHTTPS(response.URL) && status >= 200 && status < 300 && response.expectedContentLength <= (int64_t)self.limit;
    if (allow) self.bytes = [NSMutableData data];
    handler(allow ? NSURLSessionResponseAllow : NSURLSessionResponseCancel);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (!self.bytes) return;
    if (data.length > self.limit - self.bytes.length) {
        self.bytes = nil;
        [task cancel];
        return;
    }
    [self.bytes appendData:data];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    [session finishTasksAndInvalidate];
    AOWBytesResult done = self.completion;
    self.completion = nil;
    if (done) done(!error && self.bytes.length ? self.bytes : nil);
}
@end

static void AOWLoadBytes(NSURL *url, NSString *key, NSUInteger limit, AOWBytesResult done) {
    if (!AOWIsHTTPS(url)) { done(nil); return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    if (key) [request setValue:[@"Client-ID " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.URLCredentialStorage = nil;
    config.URLCache = nil;
    config.HTTPShouldSetCookies = NO;
    config.timeoutIntervalForRequest = 15;
    config.timeoutIntervalForResource = 35;
    AOWSourceTransfer *delegate = [AOWSourceTransfer new];
    delegate.limit = limit;
    delegate.completion = done;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:delegate delegateQueue:nil];
    [[session dataTaskWithRequest:request] resume];
}

static UIImage *AOWThumbnail(CGImageSourceRef source) {
    if (!source) return nil;
    NSDictionary *options = @{
        (__bridge NSString *)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (__bridge NSString *)kCGImageSourceCreateThumbnailWithTransform: @YES,
        (__bridge NSString *)kCGImageSourceShouldCacheImmediately: @YES,
        (__bridge NSString *)kCGImageSourceThumbnailMaxPixelSize: @2048
    };
    CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
    CFRelease(source);
    if (!thumbnail) return nil;
    UIImage *image = [UIImage imageWithCGImage:thumbnail];
    CGImageRelease(thumbnail);
    return image;
}

static UIImage *AOWDecodeBytes(NSData *data) {
    return data.length ? AOWThumbnail(CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL)) : nil;
}

static NSDictionary *AOWSourceJSON(NSData *data) {
    if (!data.length || data.length > AOWMetadataLimit) return nil;
    return AOWSourceDictionary([NSJSONSerialization JSONObjectWithData:data options:0 error:NULL]);
}

static void AOWLoadImage(NSURL *url, AOWImageResult done) {
    AOWLoadBytes(url, nil, AOWImageLimit, ^(NSData *data) { done(AOWDecodeBytes(data)); });
}

static void AOWBing(AOWImageResult done) {
    NSURL *api = [NSURL URLWithString:@"https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=8&mkt=zh-CN"];
    AOWLoadBytes(api, nil, AOWMetadataLimit, ^(NSData *data) {
        id entries = AOWSourceJSON(data)[@"images"];
        NSMutableOrderedSet<NSURL *> *urls = [NSMutableOrderedSet orderedSet];
        if ([entries isKindOfClass:NSArray.class]) {
            for (id entry in entries) {
                NSURL *url = AOWSourceURL(AOWSourceDictionary(entry)[@"url"], api);
                if (url) [urls addObject:url];
            }
        }
        if (!urls.count) { done(nil); return; }
        static NSURL *previousChoice;
        static NSURL *previousSuccess;
        NSURL *choice;
        @synchronized (AOWSourceTransfer.class) {
            NSUInteger last = previousChoice ? [urls indexOfObject:previousChoice] : NSNotFound;
            NSUInteger index = last == NSNotFound ? 0 : (last + 1) % urls.count;
            if (urls.count > 1 && [urls[index] isEqual:previousSuccess]) index = (index + 1) % urls.count;
            choice = urls[index];
            previousChoice = choice;
        }
        AOWLoadImage(choice, ^(UIImage *image) {
            if (image) { @synchronized (AOWSourceTransfer.class) { previousSuccess = choice; } }
            done(image);
        });
    });
}

static UIImage *AOWLocalImage(id value) {
    NSString *path = AOWSourceString(value);
    if (!path.isAbsolutePath) return nil;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if (![attributes.fileType isEqual:NSFileTypeRegular] || !attributes.fileSize) return nil;
    return AOWThumbnail(CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL));
}

static void AOWFetch(NSDictionary *prefs, void (^done)(UIImage *image)) {
    if (!done) return;
    NSDictionary *settings = [prefs copy];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *source = AOWSourceString(settings[@"source"]);
        if ([source isEqualToString:@"local"]) {
            NSArray *paths = settings[@"libraryPaths"];
            if ([paths isKindOfClass:NSArray.class] && paths.count) {
                NSUInteger start = arc4random_uniform((uint32_t)MIN(paths.count, UINT32_MAX));
                for (NSUInteger i = 0; i < paths.count; i++) {
                    @autoreleasepool {
                        UIImage *image = AOWLocalImage(paths[(start + i) % paths.count]);
                        if (image) { done(image); return; }
                    }
                }
            }
            UIImage *image = AOWLocalImage(settings[@"localPath"]);
            if (image) { done(image); return; }
            AOWBing(done);
        } else if ([source isEqualToString:@"unsplash"]) {
            NSString *key = AOWSourceString(settings[@"apiKey"]);
            if (!key.length || [key rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location != NSNotFound) { done(nil); return; }
            NSURLComponents *api = [NSURLComponents componentsWithString:@"https://api.unsplash.com/photos/random"];
            NSString *query = AOWSourceString(settings[@"query"]) ?: @"nature landscape";
            api.queryItems = @[[NSURLQueryItem queryItemWithName:@"query" value:query]];
            AOWLoadBytes(api.URL, key, AOWMetadataLimit, ^(NSData *data) {
                NSDictionary *urls = AOWSourceDictionary(AOWSourceJSON(data)[@"urls"]);
                AOWLoadImage(AOWSourceURL(urls[@"regular"], nil), done);
            });
        } else if ([source isEqualToString:@"custom"]) {
            NSURL *url = AOWSourceURL(settings[@"url"], nil);
            AOWLoadBytes(url, nil, AOWImageLimit, ^(NSData *data) {
                UIImage *image = AOWDecodeBytes(data);
                if (image) { done(image); return; }
                NSDictionary *json = AOWSourceJSON(data);
                NSDictionary *nested = AOWSourceDictionary(json[@"data"]);
                id path = json[@"url"] ?: nested[@"url"] ?: AOWSourceString(json[@"data"]);
                AOWLoadImage(AOWSourceURL(path, url), done);
            });
        } else {
            AOWBing(done);
        }
    });
}
