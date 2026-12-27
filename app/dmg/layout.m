// Writes the .DS_Store that gives the disk window its size, picture and icon places.
// layout <mounted volume> <app name>
#import <Foundation/Foundation.h>
#import <CoreServices/CoreServices.h>

static void u32(NSMutableData *d, uint32_t v) { v = CFSwapInt32HostToBig(v); [d appendBytes:&v length:4]; }
static void put(NSMutableData *d, NSUInteger at, uint32_t v) { v = CFSwapInt32HostToBig(v); [d replaceBytesInRange:NSMakeRange(at, 4) withBytes:&v]; }
static void name(NSMutableData *d, NSString *s) { u32(d, (uint32_t)s.length); [d appendData:[s dataUsingEncoding:NSUTF16BigEndianStringEncoding]]; }
static void blob(NSMutableData *d, NSString *file, const char *code, NSData *value) {
    name(d, file); [d appendBytes:code length:4]; [d appendBytes:"blob" length:4]; u32(d, (uint32_t)value.length); [d appendData:value];
}
static NSData *plist(id o) { return [NSPropertyListSerialization dataWithPropertyList:o format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil]; }
static NSData *place(uint32_t x, uint32_t y) { NSMutableData *d = [NSMutableData data]; u32(d, x); u32(d, y); u32(d, 0xffffffff); u32(d, 0xffff0000); return d; }

int main(int argc, char **argv) { @autoreleasepool {
    if (argc != 3) return 2;
    NSString *volume = @(argv[1]), *app = @(argv[2]);
    NSString *picture = [volume stringByAppendingPathComponent:@".background/background.tiff"];
    AliasHandle alias = NULL; FSRef ref, base;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    if (FSPathMakeRef((const UInt8 *)picture.fileSystemRepresentation, &ref, NULL) || FSPathMakeRef((const UInt8 *)volume.fileSystemRepresentation, &base, NULL) || FSNewAlias(&base, &ref, &alias)) { fprintf(stderr, "no picture\n"); return 1; }
    NSData *link = [NSData dataWithBytes:*alias length:GetAliasSize(alias)];
#pragma clang diagnostic pop
    NSDictionary *window = @{@"WindowBounds": @"{{300, 200}, {640, 428}}", @"ShowSidebar": @NO, @"ShowToolbar": @NO, @"ShowTabView": @NO, @"ShowStatusBar": @NO, @"ShowPathbar": @NO, @"ContainerShowSidebar": @NO, @"SidebarWidth": @0};
    NSDictionary *icons = @{@"viewOptionsVersion": @1, @"arrangeBy": @"none", @"iconSize": @112.0, @"textSize": @13.0, @"gridSpacing": @100.0, @"gridOffsetX": @0.0, @"gridOffsetY": @0.0,
        @"labelOnBottom": @YES, @"showIconPreview": @YES, @"showItemInfo": @NO, @"backgroundType": @2, @"backgroundColorRed": @1.0, @"backgroundColorGreen": @1.0, @"backgroundColorBlue": @1.0, @"backgroundImageAlias": link};

    // One leaf of a B-tree; records go by file name, then by code.
    NSMutableData *records = [NSMutableData data]; uint32_t count = 0;
    blob(records, @".", "bwsp", plist(window)); count++;
    blob(records, @".", "icvp", plist(icons)); count++;
    name(records, @"."); [records appendBytes:"vSrnlong" length:8]; u32(records, 1); count++;
    blob(records, @"Applications", "Iloc", place(470, 190)); count++;
    blob(records, app, "Iloc", place(170, 190)); count++;
    NSMutableData *leaf = [NSMutableData data]; u32(leaf, 0); u32(leaf, count); [leaf appendData:records];
    if (leaf.length > 4096) { fprintf(stderr, "too long\n"); return 1; }

    // Buddy allocator: header 0..32, table 32..64, root block 2048..4096, leaf 4096..8192 (addresses skip the first four bytes).
    NSMutableData *file = [NSMutableData dataWithLength:4 + 8192];
    put(file, 0, 1); [file replaceBytesInRange:NSMakeRange(4, 4) withBytes:"Bud1"]; put(file, 8, 2048); put(file, 12, 2048); put(file, 16, 2048);
    uint32_t table[5] = {2, 0, count, 1, 4096};
    for (int i = 0; i < 5; i++) put(file, 4 + 32 + i * 4, table[i]);
    NSUInteger r = 4 + 2048;
    put(file, r, 3); put(file, r + 8, 2048 | 11); put(file, r + 12, 32 | 5); put(file, r + 16, 4096 | 12);
    r += 8 + 256 * 4;
    put(file, r, 1); [file replaceBytesInRange:NSMakeRange(r + 4, 5) withBytes:"\4DSDB"]; put(file, r + 9, 1); r += 13;
    // Free space by size: 64, 128, 256, 512, 1024, then everything after 8192.
    for (int i = 0; i < 32; i++) {
        BOOL free = (i >= 6 && i <= 10) || (i >= 13 && i <= 30);
        put(file, r, free); r += 4; if (free) { put(file, r, 1u << i); r += 4; }
    }
    [file replaceBytesInRange:NSMakeRange(4 + 4096, leaf.length) withBytes:leaf.bytes];
    return [file writeToFile:[volume stringByAppendingPathComponent:@".DS_Store"] atomically:NO] ? 0 : 1;
} }
