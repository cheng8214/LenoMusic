#import <AppKit/AppKit.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

static void *lm_cocoa_window(void *sdlwin) {
    unsigned (*getprops)(void *) = dlsym((void *)-2, "SDL_GetWindowProperties");
    void *(*getptr)(unsigned, const char *, void *) = dlsym((void *)-2, "SDL_GetPointerProperty");
    if (!getprops || !getptr || !sdlwin) return NULL;
    return getptr(getprops(sdlwin), "SDL.window.cocoa.window", NULL);
}
static void *lm_objc_msg(void) {
    void *objc = dlopen("/usr/lib/libobjc.A.dylib", 1);
    return objc ? dlsym(objc, "objc_msgSend") : NULL;
}
static void *lm_sel(const char *name) {
    void *objc = dlopen("/usr/lib/libobjc.A.dylib", 1);
    void *(*sel)(const char *) = objc ? dlsym(objc, "sel_registerName") : NULL;
    return sel ? sel(name) : NULL;
}

int lm_is_fullscreen(void *sdlwin) {
    void *win = lm_cocoa_window(sdlwin);
    void *(*msg)(void *, void *, void *) = lm_objc_msg();
    if (!win || !msg) return 0;
    long mask = (long)msg(win, lm_sel("styleMask"), NULL);
    return (mask & (1 << 14)) ? 1 : 0;
}
int lm_close_only(void *sdlwin) {
    void *win = lm_cocoa_window(sdlwin);
    void *(*msg)(void *, void *, void *) = lm_objc_msg();
    if (!win || !msg) return 0;
    long mask = (long)msg(win, lm_sel("styleMask"), NULL);
    mask &= ~(1 << 2);  // miniaturizable
    mask &= ~(1 << 3);  // resizable
    msg(win, lm_sel("setStyleMask:"), (void *)mask);
    for (long i = 1; i <= 2; i++) {
        void *btn = msg(win, lm_sel("standardWindowButton:"), (void *)i);
        if (btn) msg(btn, lm_sel("setHidden:"), (void *)1);
    }
    return 1;
}
int lm_enable_fullscreen(void *sdlwin) {
    void *win = lm_cocoa_window(sdlwin);
    void *(*msg)(void *, void *, void *) = lm_objc_msg();
    if (!win || !msg) return 0;
    long behavior = (long)msg(win, lm_sel("collectionBehavior"), NULL);
    behavior |= (1 << 7);  // NSWindowCollectionBehaviorFullScreenPrimary
    msg(win, lm_sel("setCollectionBehavior:"), (void *)behavior);
    return 1;
}
int lm_reapply_titlebar(void *sdlwin) {
    int (*tb)(void *) = dlsym((void *)-2, "l3_mac_titlebar");
    return tb ? tb(sdlwin) : 0;
}

// Menu-bar callbacks queue natively; the Leno main loop drains indices.
// This avoids ffi.callback trampolines, blocked by W^X on ARM64 macOS.
static int lm_tray_queue[64];
static int lm_tray_head = 0, lm_tray_tail = 0;
static void lm_tray_cb(void *userdata, void *entry) {
    (void)entry;
    int idx = userdata ? *(int *)userdata : -1;
    int next = (lm_tray_tail + 1) % 64;
    if (next != lm_tray_head) { lm_tray_queue[lm_tray_tail] = idx; lm_tray_tail = next; }
}
int lm_tray_bind(void *entry, int idx) {
    void (*setcb)(void *, void (*)(void *, void *), void *) =
        dlsym((void *)-2, "SDL_SetTrayEntryCallback");
    if (!setcb || !entry) return 0;
    int *ud = malloc(sizeof(int)); if (!ud) return 0;
    *ud = idx;
    setcb(entry, lm_tray_cb, ud);
    return 1;
}
int lm_tray_take(void) {
    if (lm_tray_head == lm_tray_tail) return -1;
    int v = lm_tray_queue[lm_tray_head];
    lm_tray_head = (lm_tray_head + 1) % 64;
    return v;
}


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

// SDL macOS does not deliver TEXT_EDITING in this setup, so capture the
// AppKit marked text and let the Edit control draw the composition string.
static char lm_ime_buf[512] = "";
static IMP lm_orig_setMarked = NULL;
static IMP lm_orig_unmark = NULL;
static IMP lm_orig_insert = NULL;
static void lm_ime_store(id str) {
    lm_ime_buf[0] = 0;
    if (!str) return;
    NSString *ns = [str isKindOfClass:[NSAttributedString class]] ? [str string] : (NSString *)str;
    if (ns) strncpy(lm_ime_buf, [ns UTF8String], sizeof(lm_ime_buf) - 1);
}
static void lm_setMarked(id self, SEL _cmd, id str, NSRange sel, NSRange repl) {
    lm_ime_store(str);
    if (lm_orig_setMarked) ((void (*)(id, SEL, id, NSRange, NSRange))lm_orig_setMarked)(self, _cmd, str, sel, repl);
}
static void lm_unmark(id self, SEL _cmd) {
    lm_ime_buf[0] = 0;
    if (lm_orig_unmark) ((void (*)(id, SEL))lm_orig_unmark)(self, _cmd);
}
static void lm_insert(id self, SEL _cmd, id str, NSRange repl) {
    lm_ime_buf[0] = 0;
    if (lm_orig_insert) ((void (*)(id, SEL, id, NSRange))lm_orig_insert)(self, _cmd, str, repl);
}
int lm_ime_install(void) {
    static int done = 0; if (done) return 1;
    NSMutableArray *stack = [NSMutableArray array];
    for (NSWindow *w in [NSApp windows]) { if ([w contentView]) [stack addObject:[w contentView]]; }
    while ([stack count]) {
        NSView *v = [stack lastObject]; [stack removeLastObject];
        for (NSView *sub in [v subviews]) [stack addObject:sub];
        Class c = [v class];
        Method m1 = class_getInstanceMethod(c, @selector(setMarkedText:selectedRange:replacementRange:));
        if (!m1) continue;
        lm_orig_setMarked = method_setImplementation(m1, (IMP)lm_setMarked);
        Method m2 = class_getInstanceMethod(c, @selector(unmarkText));
        if (m2) lm_orig_unmark = method_setImplementation(m2, (IMP)lm_unmark);
        Method m3 = class_getInstanceMethod(c, @selector(insertText:replacementRange:));
        if (m3) lm_orig_insert = method_setImplementation(m3, (IMP)lm_insert);
        done = 1; return 1;
    }
    return 0;
}
const char* lm_ime_ptr(void) { return lm_ime_buf; }
int lm_visible_w(void) { return (int)[[NSScreen mainScreen] visibleFrame].size.width; }
int lm_visible_h(void) { return (int)[[NSScreen mainScreen] visibleFrame].size.height; }

static NSRect lm_saved_frame; static BOOL lm_zoomed = NO;
int lm_dblclick_install(void) {
    static BOOL done = NO; if (done) return 1; done = YES;
    [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown handler:^NSEvent*(NSEvent *e) {
        if ([e clickCount] == 2 && [e window]) {
            NSWindow *w = [e window]; NSPoint pt = [e locationInWindow];
            if (pt.y > [w frame].size.height - 44) {
                if (lm_zoomed) { [w setFrame:lm_saved_frame display:YES]; lm_zoomed = NO; }
                else { lm_saved_frame = [w frame]; [w setFrame:[[w screen] visibleFrame] display:YES]; lm_zoomed = YES; }
                return nil;
            }
        }
        return e;
    }];
    return 1;
}
