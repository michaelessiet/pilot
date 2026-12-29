/* Pilot's own browser, in a process of its own (`pilot --browser`): WebKit pages that a research
   reads while you go on with your work, each shown live on a small card in the corner of the
   screen. pilot/browser.uni says what to do, one line of JSON at a time on standard input, and
   is answered the same way on standard output; it holds the rules of what may be pressed.

   What is held here, because only the browser sees it: a page may not send a form unless the
   line that pressed it said it is a search (`sends`), a page of this Mac or its network is never
   opened, wherever a link or a redirect leads, nothing is downloaded, a page's own questions get
   "no", and no page gets the camera or the microphone. While you have a page open in its window
   it is yours: what you do there isn't stopped.

   Its cookies are its own, apart from Safari's and every other browser's: it is signed in only
   where you signed in here. The script it runs in a page (assets/browser/page.js) is in a world
   the page can't reach.

   Every page is in a window at all times, its card or its own: WebKit slows a page that is in
   none. Written without ARC, as the rest of the native part has no flags. */

#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#include <arpa/inet.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

/* A page is laid out at this size, however small it is shown. */
static const CGFloat PAGE_W = 1180, PAGE_H = 780;
static const CGFloat CARD_W = 304, PAD = 10, FOLDED_H = 46, EDGE = 16;

static NSString *script;
static NSMutableDictionary<NSNumber *, id> *pages;
static NSMutableArray *order; /* The pages with a card, the first at the bottom. */
static id<NSObject> awake;

static void place_cards(BOOL moving);

// ---- What is said back.

static void tell(NSDictionary *line) {
    NSData *d = [NSJSONSerialization dataWithJSONObject:line options:0 error:NULL];
    if (!d) return;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    fwrite(d.bytes, 1, d.length, stdout);
    fputc('\n', stdout);
    fflush(stdout);
    pthread_mutex_unlock(&lock);
}

static void done(NSNumber *n, NSString *text) {
    tell(@{@"n": n, @"ok": @YES, @"text": text ?: @""});
}

static void failed(NSNumber *n, NSString *why) {
    tell(@{@"n": n, @"ok": @NO, @"why": why ?: @"it didn't work"});
}

static BOOL still(void) {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

// ---- Where a page may be.

/* Whether an address is this Mac or the network it is on. WebKit has written the host out by the
   time it is asked, so a number in another form (0x7f.1) is plain here. */
static BOOL is_near(NSURL *url) {
    NSString *host = url.host.lowercaseString;
    if (host.length == 0) return YES;
    /* The tests' own pages are on this machine (pilot/browser.uni). */
    if (getenv("PILOT_BROWSER_NEAR")) return NO;
    while ([host hasSuffix:@"."]) host = [host substringToIndex:host.length - 1];
    if ([host hasPrefix:@"["] || [host containsString:@":"]) return YES;
    if (![host containsString:@"."]) return YES;
    for (NSString *end in @[@".local", @".localhost", @".internal", @".lan", @".home", @".home.arpa", @".intranet", @".corp"])
        if ([host hasSuffix:end]) return YES;
    struct in_addr a;
    return inet_pton(AF_INET, host.UTF8String, &a) == 1;
}

/* Why a page isn't opened, for the model; nil when it is. */
static NSString *refused(NSURL *url) {
    NSString *s = url.scheme.lowercaseString;
    if ([s isEqualToString:@"about"]) return nil;
    if (![s isEqualToString:@"https"] && ![s isEqualToString:@"http"]) return @"only web pages can be opened";
    if (url.user.length || url.password.length) return @"an address with a name or a password in it isn't opened";
    return is_near(url) ? @"pages of this Mac and its own network aren't opened" : nil;
}

/* What a page may not load either, in a picture, a script or a socket: the same places. A site that
   tries them (some look for what is on your network) had macOS ask you whether Pilot may find
   devices on it. Compiled once, before the first page. */
static WKContentRuleList *far_only;

static NSString *near_rules(void) {
    NSMutableArray *rules = [NSMutableArray array];
    for (NSString *host in @[@"localhost[:/]", @"[^/]*\\.localhost[:/]", @"[^/]*\\.local[:/]", @"[^/]*\\.internal[:/]", @"[^/]*\\.lan[:/]", @"[^/]*\\.home[:/]", @"[^/]*\\.home\\.arpa[:/]", @"[^/]*\\.intranet[:/]", @"[^/]*\\.corp[:/]",
                             @"\\[", @"0\\.[0-9]+\\.[0-9]+\\.[0-9]+[:/]", @"10\\.[0-9]+\\.[0-9]+\\.[0-9]+[:/]", @"127\\.[0-9]+\\.[0-9]+\\.[0-9]+[:/]", @"169\\.254\\.[0-9]+\\.[0-9]+[:/]", @"192\\.168\\.[0-9]+\\.[0-9]+[:/]",
                             @"172\\.1[6-9]\\.[0-9]+\\.[0-9]+[:/]", @"172\\.2[0-9]\\.[0-9]+\\.[0-9]+[:/]", @"172\\.3[01]\\.[0-9]+\\.[0-9]+[:/]", @"2[2-5][0-9]\\.[0-9]+\\.[0-9]+\\.[0-9]+[:/]"])
        [rules addObject:@{@"trigger": @{@"url-filter": [@"^[a-z]+://" stringByAppendingString:host]}, @"action": @{@"type": @"block"}}];
    NSData *d = [NSJSONSerialization dataWithJSONObject:rules options:0 error:NULL];
    return [[[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] autorelease];
}

/* Calls between browsers (WebRTC), which reading needs none of, announce this Mac on its network to
   find a way to the other side. Taken from every page and frame before its own scripts run. */
static NSString *const NO_CALLS = @"for (const k of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'RTCDataChannel', 'RTCIceCandidate', 'RTCSessionDescription']) { try { delete globalThis[k]; } catch (_) {} }";

// ---- Small parts of the card.

/* A button that takes the first click though another app is in front. */
@interface PilotButton : NSButton
@end

@implementation PilotButton
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}
@end

static NSButton *icon_button(NSString *symbol, NSString *says, id target, SEL action) {
    NSImage *image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:says];
    PilotButton *b = [PilotButton buttonWithImage:image target:target action:action];
    b.bordered = NO;
    b.imagePosition = NSImageOnly;
    b.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:10 weight:NSFontWeightSemibold];
    b.contentTintColor = NSColor.secondaryLabelColor;
    b.toolTip = says;
    [b setAccessibilityLabel:says];
    return b;
}

static NSTextField *label(CGFloat size, NSFontWeight weight, NSColor *color, NSInteger lines) {
    NSTextField *t = [NSTextField labelWithString:@""];
    t.font = [NSFont systemFontOfSize:size weight:weight];
    t.textColor = color;
    t.maximumNumberOfLines = lines;
    t.lineBreakMode = lines == 1 ? NSLineBreakByTruncatingTail : NSLineBreakByWordWrapping;
    t.cell.truncatesLastVisibleLine = YES;
    return t;
}

/* The page in small, live. Only a picture: the mouse never reaches the page through it. A click
   opens the page, and a drag moves the card. */
@interface PilotStage : NSView
@property(nonatomic, assign) id target;
@property(nonatomic) SEL action;
@end

@implementation PilotStage
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.wantsLayer = YES;
        self.layer.cornerRadius = 10;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.masksToBounds = YES;
        self.toolTip = @"Open the page";
        [self setAccessibilityElement:YES];
        [self setAccessibilityRole:NSAccessibilityButtonRole];
        [self setAccessibilityLabel:@"Open the page"];
    }
    return self;
}

- (void)updateLayer {
    self.layer.backgroundColor = NSColor.quaternaryLabelColor.CGColor;
}

- (BOOL)wantsUpdateLayer {
    return YES;
}

/* The page keeps its full size; its layer is drawn smaller, by the GPU, at the screen's rate. */
- (void)layout {
    [super layout];
    CGFloat k = self.bounds.size.width / PAGE_W;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    /* From the page's corner, wherever the layer is anchored. */
    CGFloat x = self.layer.anchorPoint.x * self.bounds.size.width, y = self.layer.anchorPoint.y * self.bounds.size.height;
    self.layer.sublayerTransform = CATransform3DConcat(CATransform3DMakeScale(k, k, 1), CATransform3DMakeTranslation(-x * (1 - k), -y * (1 - k), 0));
    [CATransaction commit];
    for (NSView *v in self.subviews) v.frame = NSMakeRect(0, 0, PAGE_W, PAGE_H);
}

- (NSView *)hitTest:(NSPoint)p {
    return NSPointInRect([self convertPoint:p fromView:self.superview], self.bounds) ? self : nil;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}

- (BOOL)accessibilityPerformPress {
    [NSApp sendAction:self.action to:self.target from:self];
    return YES;
}

- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:NSCursor.pointingHandCursor];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint from = event.locationInWindow;
    while (YES) {
        NSEvent *e = [self.window nextEventMatchingMask:NSEventMaskLeftMouseUp | NSEventMaskLeftMouseDragged];
        if (e.type == NSEventTypeLeftMouseUp) break;
        if (hypot(e.locationInWindow.x - from.x, e.locationInWindow.y - from.y) > 4) {
            [self.window performWindowDragWithEvent:event];
            return;
        }
    }
    [NSApp sendAction:self.action to:self.target from:self];
}
@end

/* The card's window: over the app in front, on every Space, and never the one with the keys. */
@interface PilotCard : NSPanel
@end

@implementation PilotCard
- (BOOL)canBecomeKeyWindow {
    return NO;
}
@end

@interface PilotFlipped : NSView
@end

@implementation PilotFlipped
- (BOOL)isFlipped {
    return YES;
}
@end

/* The window a page is opened in for you. It says when you do something there. */
@interface PilotWindow : NSWindow
@property(nonatomic, copy) void (^touched)(void);
@end

@implementation PilotWindow
- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown || (event.type == NSEventTypeLeftMouseDown && NSPointInRect(event.locationInWindow, self.contentLayoutRect)))
        if (self.touched) self.touched();
    [super sendEvent:event];
}

- (void)dealloc {
    [_touched release];
    [super dealloc];
}
@end

// ---- A page.

@interface PilotPage : NSObject <WKNavigationDelegate, WKUIDelegate, NSWindowDelegate, NSToolbarDelegate> {
@public
    NSNumber *number;
    WKWebView *web;
    /* What the model is told with the next look: a form stopped, a page that wouldn't open. */
    NSString *note;
    BOOL maySend, inHand, folded, moved, ended;
    /* Where the card is, or is on its way to. */
    NSRect goes;
    int64_t ask;
    NSString *title, *said, *state;
    NSMutableSet<NSString *> *touchedHosts;

    PilotCard *card;
    PilotFlipped *body;
    PilotStage *stage;
    NSImageView *sign, *empty;
    NSProgressIndicator *spinner;
    NSTextField *titleLabel, *noteLabel;
    NSButton *foldButton, *closeButton, *yes, *no;
    PilotWindow *window;
}
@end

static WKWebsiteDataStore *store(void) {
    static WKWebsiteDataStore *s;
    if (!s) {
        NSUUID *mine = [[[NSUUID alloc] initWithUUIDString:@"5B0B6E57-2C0F-4C53-9D1C-0E6E7B1F9A42"] autorelease];
        if (@available(macOS 14.0, *)) s = [[WKWebsiteDataStore dataStoreForIdentifier:mine] retain];
        /* Before macOS 14: this app's own, which is apart from every browser's too. */
        else s = [[WKWebsiteDataStore defaultDataStore] retain];
    }
    return s;
}

/* Safari's own version: this is Safari's engine, and sites give a browser they don't know a poorer
   page. */
static NSString *engine(void) {
    NSString *v = [[NSBundle bundleWithPath:@"/Applications/Safari.app"] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    return [NSString stringWithFormat:@"Version/%@ Safari/605.1.15", v.length ? v : @"26.0"];
}

@implementation PilotPage

- (instancetype)initWithNumber:(NSNumber *)n {
    if ((self = [super init])) {
        number = [n retain];
        title = [@"Research" retain];
        said = [@"" retain];
        state = [@"working" retain];
        touchedHosts = [NSMutableSet new];
        [self makeCard];
    }
    return self;
}

- (void)dealloc {
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    web.navigationDelegate = nil;
    web.UIDelegate = nil;
    [web stopLoading];
    [web removeFromSuperview];
    [web release];
    card.delegate = nil;
    [card orderOut:nil];
    [card release];
    window.delegate = nil;
    [window orderOut:nil];
    [window release];
    [number release];
    [note release];
    [title release];
    [said release];
    [state release];
    [touchedHosts release];
    [super dealloc];
}

- (void)setNote:(NSString *)text {
    [note release];
    note = [text copy];
}

// ---- The web view.

- (WKWebView *)web {
    if (web) return web;
    WKWebViewConfiguration *c = [[WKWebViewConfiguration new] autorelease];
    c.websiteDataStore = store();
    c.applicationNameForUserAgent = engine();
    c.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeAll;
    /* It works while it is covered, or on a Space you are not on. */
    if (@available(macOS 14.0, *)) c.preferences.inactiveSchedulingPolicy = WKInactiveSchedulingPolicyNone;
    WKUserScript *s = [[[WKUserScript alloc] initWithSource:script ?: @"" injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES inContentWorld:[WKContentWorld worldWithName:@"pilot"]] autorelease];
    [c.userContentController addUserScript:s];
    [c.userContentController addUserScript:[[[WKUserScript alloc] initWithSource:NO_CALLS injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO inContentWorld:WKContentWorld.pageWorld] autorelease]];
    if (far_only) [c.userContentController addContentRuleList:far_only];
    web = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, PAGE_W, PAGE_H) configuration:c];
    web.navigationDelegate = self;
    web.UIDelegate = self;
    web.allowsMagnification = NO;
    [self hold];
    return web;
}

/* The page back on its card. */
- (void)hold {
    if (!web) return;
    [web removeFromSuperview];
    web.autoresizingMask = NSViewNotSizable;
    web.frame = NSMakeRect(0, 0, PAGE_W, PAGE_H);
    [stage addSubview:web positioned:NSWindowBelow relativeTo:nil];
    stage.needsLayout = YES;
    empty.hidden = YES;
}

- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    NSURL *to = a.request.URL;
    NSString *method = a.request.HTTPMethod.uppercaseString;
    BOOL sends = method.length && ![method isEqualToString:@"GET"] && ![method isEqualToString:@"HEAD"];
    if (a.targetFrame && !a.targetFrame.isMainFrame) {
        /* A frame loads what its page gives it, but not from this Mac's network, and a form isn't
           sent into one either. */
        NSString *s = to.scheme.lowercaseString;
        BOOL web_page = [s isEqualToString:@"http"] || [s isEqualToString:@"https"];
        BOOL form = a.navigationType == WKNavigationTypeFormSubmitted && sends;
        decide((web_page && is_near(to)) || (form && !inHand && !maySend) ? WKNavigationActionPolicyCancel : WKNavigationActionPolicyAllow);
        return;
    }
    NSString *why = refused(to);
    if (why) {
        [self setNote:[NSString stringWithFormat:@"%@ wasn't opened: %@", to.host.length ? to.host : @"That address", why]];
        decide(WKNavigationActionPolicyCancel);
        return;
    }
    if (a.shouldPerformDownload && !inHand) {
        [self setNote:@"That is a file to download, which isn't done"];
        decide(WKNavigationActionPolicyCancel);
        return;
    }
    if (!inHand && !maySend && sends) {
        [self setNote:@"The page wanted to send a form, which was stopped: you only read"];
        decide(WKNavigationActionPolicyCancel);
        return;
    }
    if (a.navigationType == WKNavigationTypeLinkActivated && !sends && [to.scheme.lowercaseString isEqualToString:@"http"] && !getenv("PILOT_BROWSER_NEAR")) {
        /* macOS opens no unencrypted page in an app: the same one, encrypted. */
        NSURLComponents *c = [NSURLComponents componentsWithURL:to resolvingAgainstBaseURL:NO];
        c.scheme = @"https";
        if (c.URL) [w loadRequest:[NSURLRequest requestWithURL:c.URL]];
        decide(WKNavigationActionPolicyCancel);
        return;
    }
    if (!a.targetFrame) {
        /* A link to a new window: there is only this one. */
        [w loadRequest:a.request];
        decide(WKNavigationActionPolicyCancel);
        return;
    }
    decide(WKNavigationActionPolicyAllow);
}

- (void)webView:(WKWebView *)w decidePolicyForNavigationResponse:(WKNavigationResponse *)r decisionHandler:(void (^)(WKNavigationResponsePolicy))decide {
    if (!r.isForMainFrame || inHand) {
        decide(r.canShowMIMEType ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyCancel);
        return;
    }
    NSString *kind = r.response.MIMEType.lowercaseString;
    if (!r.canShowMIMEType || [kind isEqualToString:@"application/pdf"]) {
        [self setNote:[NSString stringWithFormat:@"%@ is a file (%@), not a page, so it wasn't opened", r.response.URL.lastPathComponent, kind ?: @"unknown"]];
        decide(WKNavigationResponsePolicyCancel);
        return;
    }
    decide(WKNavigationResponsePolicyAllow);
}

- (void)webView:(WKWebView *)w didCommitNavigation:(WKNavigation *)nav {
    window.subtitle = w.URL.host ?: @"";
}

- (void)couldnt:(NSError *)e {
    /* Cancelled, here or by the page going elsewhere. */
    if (([e.domain isEqualToString:NSURLErrorDomain] && e.code == NSURLErrorCancelled) || ([e.domain isEqualToString:@"WebKitErrorDomain"] && e.code == 102)) return;
    [self setNote:[NSString stringWithFormat:@"The page couldn't be opened: %@", e.localizedDescription]];
}

- (void)webView:(WKWebView *)w didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)e {
    [self couldnt:e];
}

- (void)webView:(WKWebView *)w didFailNavigation:(WKNavigation *)nav withError:(NSError *)e {
    [self couldnt:e];
}

- (void)webViewWebContentProcessDidTerminate:(WKWebView *)w {
    [self setNote:@"The page stopped working and was loaded again"];
    [w reload];
}

- (WKWebView *)webView:(WKWebView *)w createWebViewWithConfiguration:(WKWebViewConfiguration *)c forNavigationAction:(WKNavigationAction *)a windowFeatures:(WKWindowFeatures *)f {
    if (a.request.URL && !a.targetFrame) [w loadRequest:a.request];
    return nil;
}

/* A page's own questions: yours to answer in its window, and "no" otherwise. */
- (void)ask:(NSString *)message two:(BOOL)two then:(void (^)(BOOL))then {
    if (!inHand || !window) {
        then(NO);
        return;
    }
    NSAlert *alert = [[NSAlert new] autorelease];
    alert.messageText = [NSString stringWithFormat:@"%@ says", web.URL.host ?: @"The page"];
    alert.informativeText = message;
    [alert addButtonWithTitle:@"OK"];
    if (two) [alert addButtonWithTitle:@"Cancel"];
    void (^after)(BOOL) = [[then copy] autorelease];
    [alert beginSheetModalForWindow:window completionHandler:^(NSModalResponse r) {
        after(r == NSAlertFirstButtonReturn);
    }];
}

- (void)webView:(WKWebView *)w runJavaScriptAlertPanelWithMessage:(NSString *)m initiatedByFrame:(WKFrameInfo *)f completionHandler:(void (^)(void))then {
    void (^after)(void) = [[then copy] autorelease];
    [self ask:m two:NO then:^(BOOL ok) {
        after();
    }];
}

- (void)webView:(WKWebView *)w runJavaScriptConfirmPanelWithMessage:(NSString *)m initiatedByFrame:(WKFrameInfo *)f completionHandler:(void (^)(BOOL))then {
    [self ask:m two:YES then:then];
}

- (void)webView:(WKWebView *)w runJavaScriptTextInputPanelWithPrompt:(NSString *)p defaultText:(NSString *)d initiatedByFrame:(WKFrameInfo *)f completionHandler:(void (^)(NSString *))then {
    then(nil);
}

- (void)webView:(WKWebView *)w runOpenPanelWithParameters:(WKOpenPanelParameters *)p initiatedByFrame:(WKFrameInfo *)f completionHandler:(void (^)(NSArray<NSURL *> *))then {
    if (!inHand || !window) {
        then(nil);
        return;
    }
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.allowsMultipleSelection = p.allowsMultipleSelection;
    panel.canChooseDirectories = p.allowsDirectories;
    void (^after)(NSArray<NSURL *> *) = [[then copy] autorelease];
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse r) {
        after(r == NSModalResponseOK ? panel.URLs : nil);
    }];
}

- (void)webView:(WKWebView *)w requestMediaCapturePermissionForOrigin:(WKSecurityOrigin *)o initiatedByFrame:(WKFrameInfo *)f type:(WKMediaCaptureType)t decisionHandler:(void (^)(WKPermissionDecision))decide {
    decide(WKPermissionDecisionDeny);
}

// ---- What it is asked.

/* Runs the page's script, and answers with what it gives. A page that hangs is said to. */
- (void)run:(NSString *)code with:(NSDictionary *)given for:(NSNumber *)n {
    __block BOOL answered = NO;
    [[self web] callAsyncJavaScript:code arguments:given inFrame:nil inContentWorld:[WKContentWorld worldWithName:@"pilot"] completionHandler:^(id value, NSError *e) {
        if (answered) return;
        answered = YES;
        if (e) {
            /* The page went elsewhere as it was asked, or its script isn't there yet. */
            tell(@{@"n": n, @"ok": @YES, @"loading": @YES, @"note": @"", @"text": [NSString stringWithFormat:@"{\"url\":\"%@\",\"busy\":true,\"nodes\":[]}", [web.URL.absoluteString stringByReplacingOccurrencesOfString:@"\"" withString:@"%22"] ?: @""]});
            return;
        }
        NSString *text = [value isKindOfClass:NSString.class] ? value : @"";
        tell(@{@"n": n, @"ok": @YES, @"text": text, @"loading": @(web.isLoading), @"note": note ?: @""});
        [self setNote:nil];
    }];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (answered) return;
        answered = YES;
        failed(n, @"the page is too busy to answer");
    });
}

- (void)shotFor:(NSNumber *)n {
    WKSnapshotConfiguration *c = [[WKSnapshotConfiguration new] autorelease];
    c.snapshotWidth = @768;
    NSSize size = [self web].bounds.size;
    [web takeSnapshotWithConfiguration:c completionHandler:^(NSImage *image, NSError *e) {
        NSBitmapImageRep *bits = image ? [NSBitmapImageRep imageRepWithData:image.TIFFRepresentation] : nil;
        NSData *jpeg = [bits representationUsingType:NSBitmapImageFileTypeJPEG properties:@{NSImageCompressionFactor: @0.7}];
        if (!jpeg) {
            failed(n, e.localizedDescription ?: @"no picture could be taken");
            return;
        }
        NSString *url = [@"data:image/jpeg;base64," stringByAppendingString:[jpeg base64EncodedStringWithOptions:0]];
        tell(@{@"n": n, @"ok": @YES, @"text": url, @"w": @(bits.pixelsWide), @"h": @(bits.pixelsHigh), @"wide": @(size.width), @"tall": @(size.height)});
    }];
}

// ---- The card.

- (void)makeCard {
    card = [[PilotCard alloc] initWithContentRect:NSMakeRect(0, 0, CARD_W, 120) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
    card.releasedWhenClosed = NO;
    card.opaque = NO;
    card.backgroundColor = NSColor.clearColor;
    card.hasShadow = YES;
    card.level = NSFloatingWindowLevel;
    card.hidesOnDeactivate = NO;
    card.movableByWindowBackground = YES;
    card.animationBehavior = NSWindowAnimationBehaviorNone;
    card.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    card.delegate = self;
    card.title = @"Research";

    body = [[[PilotFlipped alloc] initWithFrame:NSMakeRect(0, 0, CARD_W, 120)] autorelease];
    body.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;

    /* Liquid Glass where the system has it, as Pilot's bar and floating chat are. */
    Class glass = NSClassFromString(@"NSGlassEffectView");
    const char *off = getenv("UNI_UI_GLASS");
    NSView *back;
    if (glass && !(off && !strcmp(off, "off"))) {
        back = [[[glass alloc] initWithFrame:body.frame] autorelease];
        [back setValue:@18 forKey:@"cornerRadius"];
        [back setValue:body forKey:@"contentView"];
    } else {
        NSVisualEffectView *v = [[[NSVisualEffectView alloc] initWithFrame:body.frame] autorelease];
        v.material = NSVisualEffectMaterialPopover;
        v.state = NSVisualEffectStateActive;
        v.wantsLayer = YES;
        v.layer.cornerRadius = 18;
        v.layer.cornerCurve = kCACornerCurveContinuous;
        v.layer.masksToBounds = YES;
        [v addSubview:body];
        back = v;
    }
    card.contentView = back;

    spinner = [[[NSProgressIndicator alloc] initWithFrame:NSMakeRect(12, 13, 14, 14)] autorelease];
    spinner.style = NSProgressIndicatorStyleSpinning;
    spinner.controlSize = NSControlSizeSmall;
    spinner.displayedWhenStopped = NO;
    [body addSubview:spinner];
    sign = [[[NSImageView alloc] initWithFrame:NSMakeRect(11, 12, 16, 16)] autorelease];
    [body addSubview:sign];
    titleLabel = label(12, NSFontWeightSemibold, NSColor.labelColor, 1);
    [body addSubview:titleLabel];
    noteLabel = label(11, NSFontWeightRegular, NSColor.secondaryLabelColor, 2);
    [body addSubview:noteLabel];
    foldButton = icon_button(@"minus", @"Make it small", self, @selector(fold:));
    [body addSubview:foldButton];
    closeButton = icon_button(@"xmark", @"Stop", self, @selector(closeCard:));
    [body addSubview:closeButton];

    stage = [[[PilotStage alloc] initWithFrame:NSMakeRect(PAD, 38, CARD_W - 2 * PAD, 188)] autorelease];
    stage.target = self;
    stage.action = @selector(open:);
    [body addSubview:stage];
    empty = [NSImageView imageViewWithImage:[NSImage imageWithSystemSymbolName:@"globe" accessibilityDescription:@""]];
    empty.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:22 weight:NSFontWeightRegular];
    empty.contentTintColor = NSColor.tertiaryLabelColor;
    [body addSubview:empty];

    no = [PilotButton buttonWithTitle:@"Don't" target:self action:@selector(answerNo:)];
    yes = [PilotButton buttonWithTitle:@"Allow" target:self action:@selector(answerYes:)];
    yes.bezelColor = NSColor.controlAccentColor;
    for (NSButton *b in @[no, yes]) {
        b.controlSize = NSControlSizeSmall;
        b.font = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
        [body addSubview:b];
    }
}

/* Whether you are looking at it with the pointer: on it, and moved in the last seconds. A pointer
   left there by itself doesn't keep a card that is done. */
- (BOOL)pointed {
    return NSPointInRect(NSEvent.mouseLocation, card.frame) && CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState, kCGEventMouseMoved) < 8;
}

/* What the card says, and how tall that makes it. */
- (CGFloat)show {
    BOOL asking = [state isEqualToString:@"asking"], working = [state isEqualToString:@"working"] || [state isEqualToString:@"queued"];
    BOOL small = folded && !asking;
    titleLabel.stringValue = title;
    noteLabel.stringValue = inHand ? @"Pilot waits while you have the page open" : said;
    if (working) [spinner startAnimation:nil];
    else [spinner stopAnimation:nil];
    sign.hidden = working;
    NSString *symbol = asking ? @"questionmark.circle.fill" : [state isEqualToString:@"done"] ? @"checkmark.circle.fill" : [state isEqualToString:@"stopped"] ? @"stop.circle.fill" : @"exclamationmark.circle.fill";
    sign.image = [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:state];
    sign.contentTintColor = asking ? NSColor.systemOrangeColor : [state isEqualToString:@"done"] ? NSColor.systemGreenColor : [state isEqualToString:@"stopped"] ? NSColor.secondaryLabelColor : NSColor.systemRedColor;
    closeButton.toolTip = working || asking ? @"Stop" : @"Close";
    [closeButton setAccessibilityLabel:closeButton.toolTip];
    foldButton.toolTip = folded ? @"Show the page" : @"Make it small";
    [foldButton setAccessibilityLabel:foldButton.toolTip];
    foldButton.image = [NSImage imageWithSystemSymbolName:folded ? @"chevron.up" : @"minus" accessibilityDescription:foldButton.toolTip];
    foldButton.hidden = asking;
    yes.hidden = no.hidden = !asking;
    empty.hidden = web && web.superview == stage;

    CGFloat top = small ? 5 : 9;
    closeButton.frame = NSMakeRect(CARD_W - 32, top, 22, 22);
    foldButton.frame = NSMakeRect(CARD_W - 54, top, 22, 22);
    if (small) {
        /* One line, with the page still live beside it. */
        stage.frame = NSMakeRect(8, 7, 48, 48 * PAGE_H / PAGE_W);
        spinner.frame = NSMakeRect(66, 9, 12, 12);
        sign.frame = NSMakeRect(65, 8, 14, 14);
        titleLabel.frame = NSMakeRect(84, 7, CARD_W - 84 - 58, 16);
        noteLabel.maximumNumberOfLines = 1;
        noteLabel.frame = NSMakeRect(65, 24, CARD_W - 65 - 14, 15);
        empty.frame = stage.frame;
        [stage setNeedsLayout:YES];
        return FOLDED_H;
    }
    CGFloat w = CARD_W - 2 * PAD, h = round(w * PAGE_H / PAGE_W);
    spinner.frame = NSMakeRect(12, 13, 14, 14);
    sign.frame = NSMakeRect(11, 12, 16, 16);
    titleLabel.frame = NSMakeRect(33, 12, CARD_W - 33 - 58, 16);
    stage.frame = NSMakeRect(PAD, 36, w, h);
    empty.frame = stage.frame;
    [stage setNeedsLayout:YES];
    noteLabel.maximumNumberOfLines = working ? 2 : 5;
    noteLabel.preferredMaxLayoutWidth = w - 4;
    CGFloat line = ceil([noteLabel.cell cellSizeForBounds:NSMakeRect(0, 0, w - 4, 200)].height);
    /* Steps come one after another: the card keeps room for two lines rather than jump. */
    line = working ? 28 : MIN(line, 70);
    noteLabel.frame = NSMakeRect(PAD + 2, 36 + h + 7, w - 4, line);
    CGFloat end = 36 + h + 7 + line;
    if (asking) {
        CGFloat half = (w - 8) / 2;
        no.frame = NSMakeRect(PAD, end + 8, half, 24);
        yes.frame = NSMakeRect(PAD + half + 8, end + 8, half, 24);
        end += 34;
    }
    return end + 11;
}

- (void)setTitle:(NSString *)t state:(NSString *)s said:(NSString *)words ask:(int64_t)q {
    [title release];
    title = [(t.length ? t : @"Research") copy];
    [state release];
    state = [s copy];
    [said release];
    said = [words copy];
    ask = q;
    ended = !([s isEqualToString:@"working"] || [s isEqualToString:@"asking"] || [s isEqualToString:@"queued"]);
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(leave) object:nil];
    if (![order containsObject:self]) {
        /* The newest shows its page; those before it make room. */
        for (PilotPage *p in order) p->folded = YES;
        [order addObject:self];
        place_cards(NO);
        card.alphaValue = 0;
        [card orderFrontRegardless];
        if (!still()) {
            NSRect to = card.frame;
            [card setFrame:NSOffsetRect(to, 0, -14) display:YES];
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
                c.duration = 0.32;
                c.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2:0.9:0.25:1];
                [card.animator setFrame:to display:YES];
                card.animator.alphaValue = 1;
            }];
        } else card.alphaValue = 1;
        return;
    }
    place_cards(YES);
}

- (void)fold:(id)sender {
    folded = !folded;
    if (!folded) for (PilotPage *p in order) if (p != self) p->folded = YES;
    place_cards(YES);
}

- (void)closeCard:(id)sender {
    if (ended) [self go];
    else tell(@{@"event": @"stop", @"page": number});
}

- (void)answerYes:(id)sender {
    [self answer:YES];
}

- (void)answerNo:(id)sender {
    [self answer:NO];
}

- (void)answer:(BOOL)on {
    if (![state isEqualToString:@"asking"]) return;
    tell(@{@"event": @"answer", @"page": number, @"on": @(on), @"ask": @(ask)});
}

/* A card moved by hand stays where it was put. */
- (void)windowDidMove:(NSNotification *)n {
    if (n.object == card && NSEvent.pressedMouseButtons & 1) moved = YES;
}

- (void)leaveAfter:(double)seconds {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(leave) object:nil];
    if (seconds <= 0) [self leave];
    else [self performSelector:@selector(leave) withObject:nil afterDelay:seconds];
}

/* The card goes, and its page with it; not while you point at it or have the page open. */
- (void)leave {
    if (inHand || [self pointed]) [self leaveAfter:2];
    else [self go];
}

- (void)go {
    [[self retain] autorelease];
    PilotCard *c = [[card retain] autorelease];
    [order removeObject:self];
    [pages removeObjectForKey:number];
    if (still()) [c orderOut:nil];
    else {
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *x) {
            x.duration = 0.2;
            c.animator.alphaValue = 0;
        } completionHandler:^{
            [c orderOut:nil];
            /* Kept until its card has gone. */
            [self self];
        }];
    }
    place_cards(YES);
}

// ---- The page in a window, for you.

- (void)open:(id)sender {
    if (!web) return;
    if (window) {
        [NSApp activateIgnoringOtherApps:YES];
        [window makeKeyAndOrderFront:nil];
        return;
    }
    NSRect screen = (card.screen ?: NSScreen.mainScreen).visibleFrame;
    NSSize size = NSMakeSize(MIN(PAGE_W, screen.size.width - 60), MIN(PAGE_H, screen.size.height - 100));
    window = [[PilotWindow alloc] initWithContentRect:NSMakeRect(0, 0, size.width, size.height) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed = NO;
    window.title = title;
    window.subtitle = web.URL.host ?: @"";
    window.minSize = NSMakeSize(520, 400);
    window.delegate = self;
    __block PilotPage *me = self;
    window.touched = ^{
        [me touched];
    };
    NSToolbar *bar = [[[NSToolbar alloc] initWithIdentifier:@"pilot.page"] autorelease];
    bar.delegate = self;
    bar.displayMode = NSToolbarDisplayModeIconOnly;
    window.toolbar = bar;
    window.toolbarStyle = NSWindowToolbarStyleUnified;

    inHand = YES;
    tell(@{@"event": @"hand", @"page": number, @"on": @YES});
    [web removeFromSuperview];
    NSView *content = window.contentView;
    web.frame = content.bounds;
    web.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:web];
    [window setFrameOrigin:NSMakePoint(NSMidX(screen) - window.frame.size.width / 2, NSMidY(screen) - window.frame.size.height / 2)];
    place_cards(YES);
    [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyAndOrderFront:nil];
    [window makeFirstResponder:web];
}

- (void)touched {
    NSString *host = web.URL.host;
    if (!host.length || [touchedHosts containsObject:host]) return;
    [touchedHosts addObject:host];
    tell(@{@"event": @"touched", @"page": number, @"host": host});
}

- (void)giveBack:(id)sender {
    [window performClose:nil];
}

- (void)goBack:(id)sender {
    [web goBack];
}

- (void)windowWillClose:(NSNotification *)n {
    if (n.object != window) return;
    PilotWindow *w = [window autorelease];
    window = nil;
    w.delegate = nil;
    w.touched = nil;
    [self hold];
    inHand = NO;
    tell(@{@"event": @"hand", @"page": number, @"on": @NO});
    place_cards(YES);
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarAllowedItemIdentifiers:(NSToolbar *)t {
    return @[@"back", NSToolbarFlexibleSpaceItemIdentifier, @"give"];
}

- (NSArray<NSToolbarItemIdentifier> *)toolbarDefaultItemIdentifiers:(NSToolbar *)t {
    return [self toolbarAllowedItemIdentifiers:t];
}

- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSToolbarItemIdentifier)id willBeInsertedIntoToolbar:(BOOL)f {
    NSToolbarItem *i = [[[NSToolbarItem alloc] initWithItemIdentifier:id] autorelease];
    i.target = self;
    i.bordered = YES;
    if ([id isEqualToString:@"back"]) {
        i.label = i.toolTip = @"Back";
        i.image = [NSImage imageWithSystemSymbolName:@"chevron.left" accessibilityDescription:@"Back"];
        i.action = @selector(goBack:);
        i.navigational = YES;
    } else {
        i.label = i.title = @"Give Back to Pilot";
        i.toolTip = @"Close the page's window: Pilot goes on from where you leave it";
        i.action = @selector(giveBack:);
    }
    return i;
}
@end

/* Where Pilot's own floating windows are on the screen: its chat and its bar, of whichever Pilot is
   running. Read from the window server, which gives any program the frames and the owner's name. */
static NSArray<NSValue *> *pilots_windows(NSScreen *screen) {
    NSMutableArray<NSValue *> *out = [NSMutableArray array];
    NSArray *all = [(NSArray *)CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID) autorelease];
    NSString *mine = NSProcessInfo.processInfo.processName;
    NSRect whole = screen.frame;
    for (NSDictionary *w in all) {
        int pid = [w[(NSString *)kCGWindowOwnerPID] intValue], layer = [w[(NSString *)kCGWindowLayer] intValue];
        if (pid == getpid() || (pid != getppid() && ![w[(NSString *)kCGWindowOwnerName] isEqual:mine])) continue;
        /* Over other apps' windows, and not the menu bar's item, a menu or the marks Pilot draws,
           which cover the screen and take no clicks. */
        if (layer < NSFloatingWindowLevel || layer >= NSMainMenuWindowLevel || [w[(NSString *)kCGWindowAlpha] doubleValue] < 0.05) continue;
        CGRect f;
        if (!CGRectMakeWithDictionaryRepresentation((CFDictionaryRef)w[(NSString *)kCGWindowBounds], &f)) continue;
        if (f.size.width < 60 || f.size.height < 24 || f.size.width * f.size.height > whole.size.width * whole.size.height * 0.6) continue;
        /* The window server counts from the top of the first screen. */
        [out addObject:[NSValue valueWithRect:NSMakeRect(f.origin.x, whole.size.height - f.origin.y - f.size.height, f.size.width, f.size.height)]];
    }
    return out;
}

static NSTimer *watching;
static NSArray *last_taken;

/* The cards, from the corner up: the newest at the bottom, with its page. */
static void place_cards(BOOL moving) {
    NSScreen *screen = NSScreen.screens.firstObject;
    if (!screen) return;
    NSRect room = NSInsetRect(screen.visibleFrame, EDGE, EDGE);
    BOOL works = NO;
    NSUInteger n = order.count;
    CGFloat tall[n + 1];
    for (NSUInteger k = 0; k < n; k++) {
        PilotPage *p = order[k];
        works = works || !p->ended;
        tall[k] = [p show];
    }
    /* In the corner; where Pilot's floating chat or bar is, above it, or else beside it. */
    NSArray<NSValue *> *taken = pilots_windows(screen);
    NSMutableArray<NSNumber *> *columns = [NSMutableArray arrayWithObject:@(NSMaxX(room) - CARD_W)];
    for (NSValue *v in taken) {
        CGFloat x = NSMinX(v.rectValue) - 10 - CARD_W;
        if (x >= NSMinX(room) && x < NSMaxX(room) - CARD_W) [columns addObject:@(x)];
    }
    CGFloat at[n + 1], column = columns[0].doubleValue;
    BOOL fits = NO;
    for (NSUInteger c = 0; c <= columns.count && !fits; c++) {
        /* The last time round, with no room anywhere: the corner, over whatever is there. */
        BOOL over = c == columns.count;
        column = columns[over ? 0 : c].doubleValue;
        CGFloat y = NSMinY(room);
        for (NSInteger k = (NSInteger)n - 1; k >= 0; k--) {
            PilotPage *p = order[(NSUInteger)k];
            if (p->moved) continue;
            for (NSUInteger tries = 0; !over && tries <= taken.count; tries++) {
                NSRect card = NSMakeRect(column, y, CARD_W, tall[k]);
                for (NSValue *v in taken)
                    if (NSIntersectsRect(NSInsetRect(v.rectValue, -8, -8), card)) y = MAX(y, NSMaxY(v.rectValue) + 10);
            }
            at[k] = y;
            y += tall[k] + 10;
        }
        fits = y - 10 <= NSMaxY(room);
    }
    for (NSUInteger k = 0; k < n; k++) {
        PilotPage *p = order[k];
        NSRect to = p->moved ? NSMakeRect(NSMinX(p->card.frame), NSMaxY(p->card.frame) - tall[k], CARD_W, tall[k]) : NSMakeRect(column, at[k], CARD_W, tall[k]);
        if (NSEqualRects(to, p->goes)) continue;
        p->goes = to;
        if (moving && !still()) {
            [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
                c.duration = 0.26;
                c.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2:0.9:0.25:1];
                [p->card.animator setFrame:to display:YES];
            }];
        } else [p->card setFrame:to display:YES];
    }
    /* The floating chat is opened, moved and closed without a word to this process. */
    if (n && !watching) watching = [[NSTimer scheduledTimerWithTimeInterval:0.7 repeats:YES block:^(NSTimer *t) {
        (void)t;
        NSScreen *first = NSScreen.screens.firstObject;
        if (!first || NSEvent.pressedMouseButtons) return;
        NSArray *now = pilots_windows(first);
        if ([now isEqualToArray:last_taken]) return;
        place_cards(YES);
    }] retain];
    if (!n && watching) {
        [watching invalidate];
        [watching release];
        watching = nil;
    }
    [last_taken release];
    last_taken = [taken copy];
    /* Not put to sleep by App Nap while something is being looked up. */
    if (works && !awake) awake = [[NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep reason:@"Pilot is researching"] retain];
    if (!works && awake) {
        [NSProcessInfo.processInfo endActivity:awake];
        [awake release];
        awake = nil;
    }
}

// ---- The lines.

static NSString *text_of(NSDictionary *m, NSString *key) {
    id v = m[key];
    return [v isKindOfClass:NSString.class] ? v : @"";
}

static NSNumber *number_of(NSDictionary *m, NSString *key) {
    id v = m[key];
    return [v isKindOfClass:NSNumber.class] ? v : @0;
}

static PilotPage *page_for(NSNumber *n, BOOL make) {
    PilotPage *p = pages[n];
    if (!p && make) {
        p = [[[PilotPage alloc] initWithNumber:n] autorelease];
        pages[n] = p;
    }
    return p;
}

static void handle(NSDictionary *m) {
    NSNumber *n = number_of(m, @"n"), *which = number_of(m, @"page");
    NSString *what = text_of(m, @"do");
    if ([what isEqualToString:@"start"]) {
        [script release];
        script = [text_of(m, @"script") copy];
        if (far_only || getenv("PILOT_BROWSER_NEAR")) {
            done(n, @"");
            return;
        }
        [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:@"pilot-far-only" encodedContentRuleList:near_rules() completionHandler:^(WKContentRuleList *list, NSError *error) {
            far_only = [list retain];
            if (list) done(n, @"");
            else failed(n, error.localizedDescription ?: @"its rules didn't compile");
        }];
        return;
    }
    if ([what isEqualToString:@"forget"]) {
        [store() removeDataOfTypes:WKWebsiteDataStore.allWebsiteDataTypes modifiedSince:NSDate.distantPast completionHandler:^{
            done(n, @"");
        }];
        return;
    }
    if ([what isEqualToString:@"card"]) {
        [page_for(which, YES) setTitle:text_of(m, @"title") state:text_of(m, @"state") said:text_of(m, @"note") ask:number_of(m, @"ask").longLongValue];
        return;
    }
    if ([what isEqualToString:@"open"]) {
        NSURL *url = [NSURL URLWithString:text_of(m, @"url")];
        NSString *why = url ? refused(url) : @"that isn't an address";
        if (why) {
            failed(n, why);
            return;
        }
        PilotPage *p = page_for(which, YES);
        p->maySend = NO;
        [p setNote:nil];
        [[p web] loadRequest:[NSURLRequest requestWithURL:url cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:25]];
        done(n, @"");
        return;
    }
    PilotPage *p = page_for(which, NO);
    if ([what isEqualToString:@"close"]) {
        [p leaveAfter:number_of(m, @"after").doubleValue / 1000];
        return;
    }
    if (!p || !p->web) {
        failed(n, @"there is no page open");
        return;
    }
    if ([what isEqualToString:@"look"]) {
        [p run:@"return globalThis.pilotPage ? pilotPage.look() : JSON.stringify({ url: location.href, title: document.title, busy: true, nodes: [] })" with:@{} for:n];
    } else if ([what isEqualToString:@"act"]) {
        p->maySend = number_of(m, @"sends").boolValue;
        [p run:@"return pilotPage.act(i, op, text)" with:@{@"i": number_of(m, @"i"), @"op": text_of(m, @"op"), @"text": text_of(m, @"text")} for:n];
    } else if ([what isEqualToString:@"at"]) {
        [p run:@"return pilotPage.at(x, y)" with:@{@"x": number_of(m, @"x"), @"y": number_of(m, @"y")} for:n];
    } else if ([what isEqualToString:@"back"]) {
        [p->web goBack];
        done(n, @"");
    } else if ([what isEqualToString:@"forward"]) {
        [p->web goForward];
        done(n, @"");
    } else if ([what isEqualToString:@"reload"]) {
        [p->web reload];
        done(n, @"");
    } else if ([what isEqualToString:@"shot"]) {
        [p shotFor:n];
    } else if ([what isEqualToString:@"show"]) {
        [p open:nil];
        done(n, @"");
    } else failed(n, @"the browser doesn't do that");
}

static void *read_lines(void *unused) {
    (void)unused;
    char *line = NULL;
    size_t room = 0;
    ssize_t got;
    while ((got = getline(&line, &room, stdin)) > 0) {
        @autoreleasepool {
            NSData *d = [NSData dataWithBytes:line length:(NSUInteger)got];
            NSDictionary *m = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
            if ([m isKindOfClass:NSDictionary.class]) dispatch_async(dispatch_get_main_queue(), ^{
                handle(m);
            });
        }
    }
    /* Pilot closed it, or ended. */
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSApp terminate:nil];
    });
    return NULL;
}

/* The menus a window needs for its keys to work: copy and paste, close, and the page's zoom. */
static NSMenu *menus(void) {
    NSMenu *bar = [[NSMenu new] autorelease];
    NSMenuItem *app = [bar addItemWithTitle:@"" action:nil keyEquivalent:@""];
    app.submenu = [[NSMenu new] autorelease];
    [app.submenu addItemWithTitle:@"Give Back to Pilot" action:@selector(performClose:) keyEquivalent:@"w"];
    NSMenuItem *edit = [bar addItemWithTitle:@"Edit" action:nil keyEquivalent:@""];
    edit.submenu = [[[NSMenu alloc] initWithTitle:@"Edit"] autorelease];
    [edit.submenu addItemWithTitle:@"Undo" action:NSSelectorFromString(@"undo:") keyEquivalent:@"z"];
    [edit.submenu addItemWithTitle:@"Redo" action:NSSelectorFromString(@"redo:") keyEquivalent:@"Z"];
    [edit.submenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [edit.submenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [edit.submenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    [edit.submenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    return bar;
}

/* Runs the browser until its input ends. */
int32_t pb_serve(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        /* No Dock icon, no menu bar of its own, and never the app in front by itself. */
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        /* `--browser` is this program's own argument: AppKit is not to open it as a file. */
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"NSTreatUnknownArgumentsAsOpen": @"NO"}];
        NSApp.mainMenu = menus();
        pages = [NSMutableDictionary new];
        order = [NSMutableArray new];
        [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidChangeScreenParametersNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *x) {
            (void)x;
            for (PilotPage *p in order) {
                p->moved = NO;
                p->goes = NSZeroRect;
            }
            place_cards(NO);
        }];
        pthread_t reader;
        pthread_create(&reader, NULL, read_lines, NULL);
        pthread_detach(reader);
        [NSApp run];
    }
    return 0;
}
