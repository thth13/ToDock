// Prints what macOS shows as "Now Playing", one JSON line per change, until stdin closes.
// macOS answers this only to its own programs, so the app runs it inside /usr/bin/perl (see NowPlaying.swift).
#import <Foundation/Foundation.h>
#import <dlfcn.h>

static void *lib;
static NSString *lastArt;
static int pending;

static void send(NSDictionary *d) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    if (!json) return;
    fwrite(json.bytes, 1, json.length, stdout); fputc('\n', stdout); fflush(stdout);
}

static NSString *text(id v) { return [v isKindOfClass:NSString.class] ? v : @""; }
static NSNumber *number(id v) { return [v isKindOfClass:NSNumber.class] && isfinite([v doubleValue]) ? v : @0; }

static NSString *client(void) {
    @try {
        id c = [[NSClassFromString(@"MRNowPlayingRequest") valueForKey:@"localNowPlayingPlayerPath"] valueForKey:@"client"];
        NSString *parent = text([c valueForKey:@"parentApplicationBundleIdentifier"]);
        return parent.length ? parent : text([c valueForKey:@"bundleIdentifier"]);
    } @catch (id e) { return @""; }
}

static void report(void) {
    void (*get)(dispatch_queue_t, void (^)(NSDictionary *)) = dlsym(lib, "MRMediaRemoteGetNowPlayingInfo");
    if (!get) exit(3);
    get(dispatch_get_main_queue(), ^(NSDictionary *info) {
        id (^v)(NSString *) = ^id(NSString *k) { return info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:k]]; };
        if (!text(v(@"Title")).length) { lastArt = nil; send(@{}); return; }
        NSDate *at = v(@"Timestamp");
        NSMutableDictionary *d = [@{
            @"title": text(v(@"Title")), @"artist": text(v(@"Artist")), @"album": text(v(@"Album")),
            @"length": number(v(@"Duration")), @"position": number(v(@"ElapsedTime")), @"rate": number(v(@"PlaybackRate")),
            @"at": @([at isKindOfClass:NSDate.class] ? at.timeIntervalSince1970 : NSDate.date.timeIntervalSince1970), @"app": client() } mutableCopy];
        NSData *art = v(@"ArtworkData");
        if ([art isKindOfClass:NSData.class] && art.length) {
            NSString *key = [NSString stringWithFormat:@"%lu-%lu", (unsigned long)art.length, (unsigned long)[art hash]];
            d[@"artID"] = key;
            if (![key isEqual:lastArt]) { d[@"art"] = [art base64EncodedStringWithOptions:0]; lastArt = key; }
        }
        send(d);
    });
}

static void soon(void) {
    int n = ++pending;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ if (n == pending) report(); });
}

__attribute__((visibility("default"))) void now_playing(void *perl, void *cv) {
    @autoreleasepool {
        lib = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        if (!lib) exit(2);
        void (*listen)(dispatch_queue_t) = dlsym(lib, "MRMediaRemoteRegisterForNowPlayingNotifications");
        if (listen) listen(dispatch_get_main_queue());
        for (NSString *n in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification", @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                              @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"])
            [NSNotificationCenter.defaultCenter addObserverForName:n object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *x) { soon(); }];
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            char c[16]; while (read(0, c, sizeof c) > 0) {} exit(0);
        });
        report();
        [NSRunLoop.mainRunLoop addPort:NSMachPort.port forMode:NSDefaultRunLoopMode];
        while (YES) @autoreleasepool { [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:NSDate.distantFuture]; }
    }
}
