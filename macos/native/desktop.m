#import <AppKit/AppKit.h>

// SDL 已经拥有 NSApplication 的 delegate。仅接收 Dock/Finder 的 reopen 事件。
// 主线程在正常的 UI tick 中取走标记，避免从 AppKit 回调重入虚拟机。
@interface LenoReopen : NSObject
@property(nonatomic) BOOL pending;
@end
@implementation LenoReopen
- (void)reopen:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    self.pending = YES;
}
@end
static LenoReopen *observer;

void lm_listen(void) {
    @autoreleasepool {
        if (observer) return;
        observer = [LenoReopen new];
        [[NSAppleEventManager sharedAppleEventManager]
            setEventHandler:observer andSelector:@selector(reopen:reply:)
            forEventClass:kCoreEventClass andEventID:kAEReopenApplication];
    }
}
int lm_take_reopen(void) {
    BOOL pending = observer.pending;
    observer.pending = NO;
    return pending;
}
int lm_finder(const char *utf8, int reveal) {
    @autoreleasepool {
        if (!utf8 || !*utf8) return 0;
        NSString *path = [NSString stringWithUTF8String:utf8];
        BOOL directory = NO;
        if (!path || ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&directory]) return 0;
        NSURL *url = [NSURL fileURLWithPath:path isDirectory:directory];
        if (reveal) {
            [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[url]];
            return 1;
        }
        return directory && [[NSWorkspace sharedWorkspace] openURL:url];
    }
}
