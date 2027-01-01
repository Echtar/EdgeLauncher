// EdgeLauncher 0.4.0 - an original edge-swipe app launcher, written from scratch for jinsb.
//
// What it does: a slim indicator sits at the left or right edge of the screen, over any app.
// Tap it, press it firmly, or swipe inward from it, and a panel slides in with your favourite
// apps, the apps you launched recently from here, your Shortcuts, and every installed app in
// alphabetical order. Keep swiping onto an app and release to launch it, or flick the indicator
// to keep the panel open and then tap / scroll. Swipe a row (classic style) or long-press an icon
// (dock/drawer styles) to star or unstar it. Three panel styles: Classic (alphabetical list with
// a letter index), Dock (a narrow column of favourites/recents) and Drawer (an icon grid you can
// scroll through every app). Themes: system/dark/light, accent colour, panel opacity and corner
// radius, small or fullscreen panel, right- or left-handed edge.
//
// How it fits jinsb: this is a native tweak source. On a Mac, tools/add_tweak.sh compiles it to
// arm64e assembly in jinsb/Tweaks/EdgeLauncher/, Xcode assembles that into the app, and the
// constructor below runs when EdgeLauncher is switched on in the Tweaks tab and Inject is tapped.
// The code runs in the jinsb app; the windows, views and SpringBoard objects it creates live in
// SpringBoard (see RLTweak.h in the jinsb repo). Settings come from rl_pref_*() - add the schema
// snippet in jinsb/Prefs-schema.txt to jinsb/Prefs.m to edit them in the Tweaks tab. Without that
// snippet the defaults below are used. It also builds as a plain Theos tweak (defaults only, no
// preference bundle), which is handy for testing the UI on a jailbroken device.
//
// No code, assets or text from any existing launcher tweak are used here. Favourites and recents
// are kept in Library/EdgeLauncher/state.plist of the process this runs in (the jinsb app, or
// SpringBoard for a standalone build). Nothing leaves the device; there is no network code.
#import <UIKit/UIKit.h>
#import <notify.h>
#include <sys/stat.h>
#include <math.h>

#define EL "EdgeLauncher"
#define EL_TAG 0x454C41

// Private SpringBoard / UIKit surface used here, declared (not implemented) so no private headers
// are needed. Every call site checks respondsToSelector: first and is wrapped in @try, so a
// missing or renamed method on a given iOS version degrades to a log line, not a crash.
@interface NSObject (EdgeLauncherPrivate)
+ (id)sharedInstance;                                            // SBApplicationController
+ (id)defaultWorkspace;                                          // LSApplicationWorkspace
- (NSArray *)allApplications;                                    // both of the above
- (NSString *)bundleIdentifier;                                  // SBApplication / LSApplicationProxy
- (NSString *)displayName;                                       // SBApplication
- (NSString *)localizedName;                                     // LSApplicationProxy
- (NSString *)itemName;                                          // LSApplicationProxy
- (BOOL)isHidden;                                                // SBApplication / LSApplicationProxy (when present)
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;   // SpringBoard's UIApplication
- (id)windowSceneManager;                                        // SpringBoard's UIApplication
- (id)activeDisplayWindowScene;
- (long)activeInterfaceOrientation;
- (id)displayIdentity;                                           // UIScreen
@end
@interface UIImage (EdgeLauncherPrivate)
+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier format:(int)format scale:(double)scale;
@end

// ---------------- settings ----------------
// Defaults are used whenever a value is missing, so the tweak works before its settings page
// exists in jinsb. Keys must match jinsb/Prefs-schema.txt.
static id elPref(NSString *key) {
#ifdef RL_TWEAK_H
    return rl_pref(EL, key.UTF8String);
#else
    (void)key;
    return nil;
#endif
}
static BOOL elPrefBool(NSString *key, BOOL fallback) {
    id v = elPref(key);
    return [v respondsToSelector:@selector(boolValue)] ? [v boolValue] : fallback;
}
static double elPrefDouble(NSString *key, double fallback) {
    id v = elPref(key);
    return [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : fallback;
}
static NSString *elPrefString(NSString *key, NSString *fallback) {
    id v = elPref(key);
    return [v isKindOfClass:[NSString class]] ? v : fallback;
}
static int elPrefChoice(NSString *key, int fallback, int count) {
#ifdef RL_TWEAK_H
    if (elPref(key)) {
        int v = rl_pref_choice(EL, key.UTF8String);
        if (v >= 0 && v < count) return v;
    }
#else
    (void)key; (void)count;
#endif
    return fallback;
}
static BOOL elEnabled(void)        { return elPrefBool(@"enabled", YES); }
static BOOL elSideIsLeft(void)     { return elPrefChoice(@"side", 0, 2) == 1; }        // 0 right, 1 left
static int  elStyle(void)          { return elPrefChoice(@"style", 1, 3); }            // 0 classic, 1 dock (default), 2 drawer
static double elIndicatorWidth(void) {
    double w = elPrefDouble(@"indicatorWidth", 12);
    return w < 4 ? 12 : MIN(w, 32);
}
static double elIndicatorHeight(void) {   // length of the edge pill, % of screen height
    double h = elPrefDouble(@"indicatorHeight", 36);
    return (h < 8 || h > 90 ? 36 : h) / 100.0;
}
static BOOL elReleaseToClose(void) { return elPrefBool(@"releaseToClose", YES); }
static double elIndicatorOpacity(void) {
    double o = elPrefDouble(@"indicatorOpacity", 55);
    return (o < 5 ? 55 : MIN(o, 100)) / 100.0;
}
static double elIndicatorPosition(void) {                                               // centre, % of screen height
    double p = elPrefDouble(@"indicatorPosition", 50);
    return (p < 10 || p > 90 ? 50 : p) / 100.0;
}
static BOOL elShowFavorites(void)  { return elPrefBool(@"showFavorites", YES); }
static BOOL elShowRecents(void)    { return elPrefBool(@"showRecents", YES); }
static BOOL elHaptics(void)        { return elPrefBool(@"haptics", YES); }
static int  elTheme(void)          { return elPrefChoice(@"theme", 0, 3); }            // 0 system, 1 dark, 2 light
static int  elAccent(void)         { return elPrefChoice(@"accent", 0, 7); }           // blue, purple, pink, orange, green, black, white
static double elPanelWidth(void) {
    double w = elPrefDouble(@"panelWidth", 290);
    return w < 200 ? 290 : MIN(w, 400);
}
static double elPanelHeightPct(void) {
    double h = elPrefDouble(@"panelHeight", 62);
    return (h < 30 || h > 100 ? 62 : h) / 100.0;
}
static double elIconSize(void) {
    double i = elPrefDouble(@"iconSize", 48);
    return i < 32 ? 48 : MIN(i, 72);
}
static BOOL elFullscreen(void)     { return elPrefChoice(@"panelSize", 0, 2) == 1; }    // 0 small, 1 fullscreen
static double elPanelOpacity(void) {
    double o = elPrefDouble(@"panelOpacity", 100);
    return (o < 40 ? 100 : MIN(o, 100)) / 100.0;
}
static BOOL elShowAppNames(void)   { return elPrefBool(@"showAppNames", NO); }
static BOOL elShowStarBadges(void) { return elPrefBool(@"showStarBadges", NO); }
static int  elIconShape(void)      { return elPrefChoice(@"iconShape", 0, 3); }      // rounded, square, circle
static int  elIconBackground(void) { return elPrefChoice(@"iconBackground", 0, 4); } // none, white, black, accent
static double elIconSpacing(void) {
    double v = elPrefDouble(@"iconSpacing", 16);
    return v < 4 ? 16 : MIN(v, 40);
}
static CGFloat elIconCorner(CGFloat size) {
    return elIconShape() == 1 ? 2 : elIconShape() == 2 ? size / 2 : size * 0.24;
}
static BOOL elBackgroundBlur(void) { return elPrefBool(@"backgroundBlur", YES); }
static double elBlurAmount(void) {          // 0-1, how strong the blur looks
    double b = elPrefDouble(@"blurAmount", 70);
    return (b < 0 ? 70 : MIN(b, 100)) / 100.0;
}
static double elBackgroundDim(void) {       // 0-1 darkening over the blur
    double d = elPrefDouble(@"backgroundDim", 15);
    return (d < 0 ? 15 : MIN(d, 80)) / 100.0;
}
static UIBlurEffect *elBlurEffect(void) {
    UIBlurEffectStyle style = elTheme() == 1 ? UIBlurEffectStyleSystemThinMaterialDark
        : elTheme() == 2 ? UIBlurEffectStyleSystemThinMaterialLight
        : UIBlurEffectStyleSystemThinMaterial;
    return [UIBlurEffect effectWithStyle:style];
}
static double elCornerRadius(void) {
    double r = elPrefDouble(@"cornerRadius", 24);
    return r < 0 ? 24 : MIN(r, 40);
}
static UIColor *elAccentColor(void) {
    switch (elAccent()) {
        case 1: return [UIColor systemPurpleColor];
        case 2: return [UIColor systemPinkColor];
        case 3: return [UIColor systemOrangeColor];
        case 4: return [UIColor systemGreenColor];
        case 5: return [UIColor blackColor];
        case 6: return [UIColor whiteColor];
        default: return [UIColor systemBlueColor];
    }
}

// ---------------- state: favourites and recents ----------------
static NSMutableArray<NSString *> *elFavorites;     // bundle identifiers, in the order starred
static NSMutableArray<NSString *> *elRecents;       // bundle identifiers, most recent first

static NSString *elStateFolder(void) {
    return [[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES).firstObject
             stringByAppendingPathComponent:@"EdgeLauncher"] copy];
}
static NSString *elStatePath(void) {
    return [elStateFolder() stringByAppendingPathComponent:@"state.plist"];
}
static void elSaveState(void) {
    @try {
        mkdir(elStateFolder().fileSystemRepresentation, 0755);
        [@{ @"favorites": elFavorites ?: @[], @"recents": elRecents ?: @[] }
            writeToFile:elStatePath() atomically:YES];
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] saving state: %@", e);
    }
}
static NSMutableArray<NSString *> *elStringList(id value) {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    if ([value isKindOfClass:[NSArray class]]) {
        for (id item in (NSArray *)value) {
            if ([item isKindOfClass:[NSString class]] && [(NSString *)item length] &&
                ![out containsObject:item]) {
                [out addObject:item];
            }
        }
    }
    return out;
}
static void elLoadState(void) {
    NSDictionary *saved = nil;
    @try { saved = [NSDictionary dictionaryWithContentsOfFile:elStatePath()]; } @catch (NSException *e) {}
    elFavorites = elStringList(saved[@"favorites"]);
    elRecents = elStringList(saved[@"recents"]);
    if (!saved) {
        // First run: seed favourites from the settings text field, if the user filled it in.
        NSString *seed = elPrefString(@"favoritesSeed", @"");
        NSCharacterSet *separators = [NSCharacterSet characterSetWithCharactersInString:@",; \t\n"];
        for (NSString *part in [seed componentsSeparatedByCharactersInSet:separators]) {
            if (part.length && ![elFavorites containsObject:part]) [elFavorites addObject:part];
        }
        if (elFavorites.count) elSaveState();
    }
    NSLog(@"[EdgeLauncher] state: %lu favourites, %lu recents",
          (unsigned long)elFavorites.count, (unsigned long)elRecents.count);
}
static BOOL elIsFavorite(NSString *bundleID) {
    return bundleID && [elFavorites containsObject:bundleID];
}
static void elToggleFavorite(NSString *bundleID) {
    if (!bundleID.length) return;
    if ([elFavorites containsObject:bundleID]) [elFavorites removeObject:bundleID];
    else [elFavorites addObject:bundleID];
    elSaveState();
}
static void elNoteLaunched(NSString *bundleID) {
    if (!bundleID.length) return;
    [elRecents removeObject:bundleID];
    [elRecents insertObject:bundleID atIndex:0];
    while (elRecents.count > 8) [elRecents removeLastObject];
    elSaveState();
}

// ---------------- the app list ----------------
@interface ELApp : NSObject
@property (nonatomic, copy) NSString *bundleID;     // nil for a Shortcut entry
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *shortcutName; // set instead of bundleID for Shortcuts
@end
@implementation ELApp
@end

static NSArray<ELApp *> *elApps;                    // every app found, sorted by name
static NSDictionary<NSString *, ELApp *> *elAppsByID;
static CFAbsoluteTime elAppsLoadedAt;
static NSCache<NSString *, UIImage *> *elIconCache;

static void elAddApp(NSMutableDictionary<NSString *, ELApp *> *found, NSString *bundleID, NSString *name) {
    if (!bundleID.length || !name.length) return;
    if ([bundleID isEqualToString:@"com.apple.springboard"]) return;
    if (found[bundleID]) return;
    ELApp *app = [ELApp new];
    app.bundleID = bundleID;
    app.name = name;
    found[bundleID] = app;
}

static void elReloadAppsIfNeeded(BOOL force) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (!force && elApps.count && now - elAppsLoadedAt < 60) return;
    NSMutableDictionary<NSString *, ELApp *> *found = [NSMutableDictionary dictionary];
    // First choice: SpringBoard's own application controller.
    @try {
        Class controllerClass = objc_getClass("SBApplicationController");
        id controller = [controllerClass respondsToSelector:@selector(sharedInstance)]
            ? [controllerClass sharedInstance] : nil;
        NSArray *apps = [controller respondsToSelector:@selector(allApplications)]
            ? [controller allApplications] : nil;
        for (id app in apps) {
            @try {
                if ([app respondsToSelector:@selector(isHidden)] && [app isHidden]) continue;
                NSString *bundleID = [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
                NSString *name = [app respondsToSelector:@selector(displayName)] ? [app displayName] : nil;
                elAddApp(found, bundleID, name);
            } @catch (NSException *e) {}
        }
        if (found.count) NSLog(@"[EdgeLauncher] %lu apps from SBApplicationController", (unsigned long)found.count);
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] SBApplicationController: %@", e);
    }
    // Fallback: LaunchServices.
    if (!found.count) {
        @try {
            Class workspaceClass = objc_getClass("LSApplicationWorkspace");
            id workspace = [workspaceClass respondsToSelector:@selector(defaultWorkspace)]
                ? [workspaceClass defaultWorkspace] : nil;
            NSArray *apps = [workspace respondsToSelector:@selector(allApplications)]
                ? [workspace allApplications] : nil;
            for (id app in apps) {
                @try {
                    if ([app respondsToSelector:@selector(isHidden)] && [app isHidden]) continue;
                    NSString *bundleID = [app respondsToSelector:@selector(bundleIdentifier)] ? [app bundleIdentifier] : nil;
                    NSString *name = nil;
                    if ([app respondsToSelector:@selector(localizedName)]) name = [app localizedName];
                    if (!name.length && [app respondsToSelector:@selector(itemName)]) name = [app itemName];
                    elAddApp(found, bundleID, name);
                } @catch (NSException *e) {}
            }
            if (found.count) NSLog(@"[EdgeLauncher] %lu apps from LSApplicationWorkspace", (unsigned long)found.count);
        } @catch (NSException *e) {
            NSLog(@"[EdgeLauncher] LSApplicationWorkspace: %@", e);
        }
    }
    if (!found.count) {
        NSLog(@"[EdgeLauncher] no apps found - enumeration needs a look on this iOS version");
        if (!elApps) { elApps = @[]; elAppsByID = @{}; }
        return;
    }
    elAppsByID = [found copy];
    elApps = [[found allValues] sortedArrayUsingComparator:^NSComparisonResult(ELApp *a, ELApp *b) {
        return [a.name localizedCaseInsensitiveCompare:b.name];
    }];
    elAppsLoadedAt = now;
}

static UIImage *elIconForApp(ELApp *app) {
    if (!app.bundleID.length) return nil;
    UIImage *icon = [elIconCache objectForKey:app.bundleID];
    if (icon) return icon;
    @try {
        if ([UIImage respondsToSelector:@selector(_applicationIconImageForBundleIdentifier:format:scale:)]) {
            icon = [UIImage _applicationIconImageForBundleIdentifier:app.bundleID
                                                               format:2
                                                                scale:[UIScreen mainScreen].scale];
        }
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] icon for %@: %@", app.bundleID, e);
    }
    if (icon) [elIconCache setObject:icon forKey:app.bundleID];
    return icon;
}

static void elHaptic(void) {
    if (!elHaptics()) return;
    @try {
        UIImpactFeedbackGenerator *generator =
            [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
        [generator prepare];
        [generator impactOccurred];
    } @catch (NSException *e) {}
}

static NSArray<ELApp *> *elShortcutEntries(void) {
    NSString *text = elPrefString(@"shortcutsText", @"");
    NSMutableArray<ELApp *> *out = [NSMutableArray array];
    for (NSString *part in [text componentsSeparatedByString:@","]) {
        NSString *name = [part stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (!name.length) continue;
        ELApp *entry = [ELApp new];
        entry.name = name;
        entry.shortcutName = name;
        [out addObject:entry];
    }
    return out;
}

// Sections for the current style: an array of { @"title": NSString, @"apps": [ELApp] }.
static NSArray<NSDictionary *> *elSections(int style) {
    elReloadAppsIfNeeded(NO);
    NSMutableArray<NSDictionary *> *sections = [NSMutableArray array];
    NSMutableArray<ELApp *> *favorites = [NSMutableArray array];
    for (NSString *bundleID in elFavorites) {
        ELApp *app = elAppsByID[bundleID];
        if (app) [favorites addObject:app];
    }
    NSMutableArray<ELApp *> *recents = [NSMutableArray array];
    for (NSString *bundleID in elRecents) {
        ELApp *app = elAppsByID[bundleID];
        if (app && ![favorites containsObject:app]) [recents addObject:app];
        if (recents.count >= 5) break;
    }
    NSArray<ELApp *> *shortcuts = elShortcutEntries();
    if (style == 1) {           // Dock: favourites, recents and shortcuts, alphabetical fallback
        if (elShowFavorites() && favorites.count)
            [sections addObject:@{ @"title": @"Favourites", @"apps": favorites }];
        if (elShowRecents() && recents.count)
            [sections addObject:@{ @"title": @"Recent", @"apps": recents }];
        if (shortcuts.count)
            [sections addObject:@{ @"title": @"Shortcuts", @"apps": shortcuts }];
        if (!sections.count && elApps.count) {
            NSUInteger count = MIN(elApps.count, (NSUInteger)14);
            [sections addObject:@{ @"title": @"Apps",
                                   @"apps": [elApps subarrayWithRange:NSMakeRange(0, count)] }];
        }
        return sections;
    }
    if (elShowFavorites() && favorites.count)
        [sections addObject:@{ @"title": @"Favourites", @"apps": favorites }];
    if (style == 0 && elShowRecents() && recents.count)
        [sections addObject:@{ @"title": @"Recent", @"apps": recents }];
    if (shortcuts.count)
        [sections addObject:@{ @"title": @"Shortcuts", @"apps": shortcuts }];
    if (style == 0) {           // Classic: every app, grouped under its first letter
        NSMutableDictionary<NSString *, NSMutableArray<ELApp *> *> *byLetter =
            [NSMutableDictionary dictionary];
        for (ELApp *app in elApps) {
            NSString *letter = @"#";
            if (app.name.length) {
                NSString *first = [[app.name substringToIndex:1] uppercaseString];
                unichar c = [first characterAtIndex:0];
                if ((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) letter = first;
            }
            if (!byLetter[letter]) byLetter[letter] = [NSMutableArray array];
            [byLetter[letter] addObject:app];
        }
        for (NSString *letter in [byLetter.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            [sections addObject:@{ @"title": letter, @"apps": byLetter[letter] }];
        }
    } else if (elApps.count) {  // Drawer: every app in one scrollable grid
        [sections addObject:@{ @"title": @"All Apps", @"apps": elApps }];
    }
    return sections;
}

// ---------------- screen, scene and orientation ----------------
// A window created from here does not turn with the interface: its frame is always in the upright
// display's coordinates. The helpers below convert a rectangle of the interface (size `screen`)
// into such a fixed frame, and the panel itself is rotated to match.
static UIWindowScene *elScene(void) {
    @try {
        id manager = [(id)[UIApplication sharedApplication] windowSceneManager];
        id scene = [manager respondsToSelector:@selector(activeDisplayWindowScene)]
            ? [manager activeDisplayWindowScene] : nil;
        if ([scene isKindOfClass:[UIWindowScene class]]) return scene;
    } @catch (NSException *e) {}
    UIWindowScene *best = nil;
    int bestScore = -1;
    @try {
        for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            int score = (scene.activationState == UISceneActivationStateForegroundActive ? 1 : 0) +
                        ([scene.session.role isEqualToString:UIWindowSceneSessionRoleApplication] ? 2 : 0);
            if (score > bestScore) { bestScore = score; best = (UIWindowScene *)scene; }
        }
    } @catch (NSException *e) {}
#ifdef RL_TWEAK_H
    if (!best) {
        for (UIView *view in rl_find_views("SBRootFolderView")) {
            UIWindowScene *scene = view.window.windowScene;
            if (!scene) continue;
            if (!best) best = scene;
            if (scene.activationState == UISceneActivationStateForegroundActive) return scene;
        }
    }
#endif
    return best;
}
static long elOrientation(UIWindowScene *scene) {
    long orientation = 0;
    @try { orientation = [(id)[UIApplication sharedApplication] activeInterfaceOrientation]; } @catch (NSException *e) {}
    if (orientation < 1 || orientation > 4) {
        @try { orientation = scene.interfaceOrientation; } @catch (NSException *e) {}
    }
    return orientation >= 1 && orientation <= 4 ? orientation : 1;
}
static CGFloat elAngle(long orientation) {
    return orientation == 2 ? M_PI : orientation == 3 ? M_PI_2 : orientation == 4 ? -M_PI_2 : 0;
}
static CGRect elFixedRect(CGRect rect, CGSize screen, long orientation) {
    CGFloat dx = CGRectGetMidX(rect) - screen.width / 2;
    CGFloat dy = CGRectGetMidY(rect) - screen.height / 2;
    CGFloat w = rect.size.width, h = rect.size.height;
    CGFloat W = screen.width, H = screen.height;
    CGFloat x = dx, y = dy;
    if (orientation == 2)      { x = -dx; y = -dy; }
    else if (orientation == 3) { x = -dy; y = dx; }
    else if (orientation == 4) { x = dy;  y = -dx; }
    if (orientation >= 3) {
        CGFloat t = w; w = h; h = t;
        t = W; W = H; H = t;
    }
    return CGRectMake(W / 2 + x - w / 2, H / 2 + y - h / 2, w, h);
}
// A movement measured in fixed window coordinates, as the interface sees it.
static CGPoint elInterfaceVector(CGPoint fixed, long orientation) {
    if (orientation == 2) return CGPointMake(-fixed.x, -fixed.y);
    if (orientation == 3) return CGPointMake(fixed.y, -fixed.x);
    if (orientation == 4) return CGPointMake(-fixed.y, fixed.x);
    return fixed;
}

// ---------------- the panel ----------------
@class ELPanel;
static void elShowPanel(void);
static void elClosePanel(void);
static void elLaunchApp(ELApp *app);
static void elRefreshPanel(void);

@interface ELAppCell : UICollectionViewCell
@property (nonatomic, strong) UIView *backdropView;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *starLabel;
@end
@implementation ELAppCell
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backdropView = [[UIView alloc] initWithFrame:CGRectZero];
    self.backdropView.layer.cornerCurve = kCACornerCurveContinuous;
    self.backdropView.layer.shadowColor = [UIColor blackColor].CGColor;
    self.backdropView.layer.shadowOpacity = 0.18;
    self.backdropView.layer.shadowRadius = 6;
    self.backdropView.layer.shadowOffset = CGSizeMake(0, 2);
    [self.contentView addSubview:self.backdropView];
    self.iconView = [[UIImageView alloc] initWithFrame:CGRectZero];
    self.iconView.contentMode = UIViewContentModeScaleAspectFit;
    self.iconView.layer.cornerRadius = 12;
    self.iconView.layer.cornerCurve = kCACornerCurveContinuous;
    self.iconView.clipsToBounds = YES;
    [self.contentView addSubview:self.iconView];
    self.nameLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.nameLabel.font = [UIFont systemFontOfSize:11];
    self.nameLabel.textAlignment = NSTextAlignmentCenter;
    self.nameLabel.numberOfLines = 2;
    [self.contentView addSubview:self.nameLabel];
    self.starLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.starLabel.text = @"★";
    self.starLabel.font = [UIFont systemFontOfSize:12];
    self.starLabel.textColor = elAccentColor();
    self.starLabel.textAlignment = NSTextAlignmentCenter;
    [self.contentView addSubview:self.starLabel];
    return self;
}
- (void)el_configureWithApp:(ELApp *)app dock:(BOOL)dock {
    CGFloat w = self.bounds.size.width;
    CGFloat iconSize = elIconSize() + (dock ? 4 : 0);
    BOOL names = elShowAppNames();
    CGFloat iconY = names ? 4 : (self.bounds.size.height - iconSize) / 2;
    self.iconView.frame = CGRectMake((w - iconSize) / 2, iconY, iconSize, iconSize);
    self.iconView.layer.cornerRadius = elIconCorner(iconSize);
    int bg = elIconBackground();
    self.backdropView.hidden = bg == 0;
    self.backdropView.frame = CGRectInset(self.iconView.frame, -6, -6);
    self.backdropView.layer.cornerRadius = elIconCorner(iconSize) + 6;
    self.backdropView.backgroundColor = bg == 1 ? [UIColor whiteColor]
        : bg == 2 ? [UIColor blackColor] : elAccentColor();
    self.iconView.image = app.shortcutName
        ? [UIImage systemImageNamed:@"bolt.circle.fill"] : elIconForApp(app);
    self.iconView.tintColor = elAccentColor();
    self.nameLabel.frame = CGRectMake(2, 4 + iconSize + 3, w - 4, 28);
    self.nameLabel.text = app.name;
    self.nameLabel.hidden = !elShowAppNames();   // minimal: no words unless asked
    self.starLabel.frame = CGRectMake(w - 20, 0, 18, 18);
    self.starLabel.hidden = !elShowStarBadges() || !elIsFavorite(app.bundleID);
}
@end

@interface ELPanel : UIView <UITableViewDataSource, UITableViewDelegate,
                              UICollectionViewDataSource, UICollectionViewDelegate>
@property (nonatomic, strong) UIVisualEffectView *blur;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, strong) UISegmentedControl *styleControl;
@property (nonatomic, strong) UIButton *styleButton;    // dock style only: cycles List/Dock/Drawer
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UICollectionView *collection;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<NSDictionary *> *sections;
@property (nonatomic, assign) int style;
@end

static ELPanel *elPanel;
static BOOL elPanelOpen;
static ELApp *elTrackingApp;                // app under the finger during a swipe-in
static BOOL elPanOpenedPanel;
static BOOL elKeepIndicatorForPan;          // swipe-to-select needs the gesture to keep tracking
static CFAbsoluteTime elLastStarAt;         // a long press that starred must not also launch
static int elPanelStyleOverride = -1;       // chosen in the panel itself; -1 = follow settings

static int elCurrentStyle(void) {
    return elPanelStyleOverride >= 0 ? elPanelStyleOverride : elStyle();
}
static ELApp *elAppAt(NSArray<NSDictionary *> *sections, NSIndexPath *indexPath) {
    if (indexPath.section >= (NSInteger)sections.count) return nil;
    NSArray<ELApp *> *apps = sections[indexPath.section][@"apps"];
    return indexPath.row < (NSInteger)apps.count ? apps[indexPath.row] : nil;
}

@implementation ELPanel
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = [UIColor clearColor];
    self.clipsToBounds = YES;
    self.layer.cornerRadius = 24;
    self.layer.cornerCurve = kCACornerCurveContinuous;

    self.blur = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
    [self addSubview:self.blur];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.text = @"EdgeLauncher";
    self.titleLabel.font = [UIFont boldSystemFontOfSize:19];
    [self addSubview:self.titleLabel];

    self.closeButton = [UIButton buttonWithType:UIButtonTypeClose];
    [self.closeButton addTarget:self action:@selector(el_close:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.closeButton];

    self.styleControl = [[UISegmentedControl alloc] initWithItems:@[ @"Classic", @"Dock", @"Drawer" ]];
    [self.styleControl addTarget:self action:@selector(el_styleChanged:) forControlEvents:UIControlEventValueChanged];
    [self addSubview:self.styleControl];

    self.styleButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.styleButton setTitle:@"Style" forState:UIControlStateNormal];
    self.styleButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
    [self.styleButton addTarget:self action:@selector(el_cycleStyle:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:self.styleButton];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = [UIColor clearColor];
    self.table.rowHeight = 56;   // adjusted in el_layoutForSize
    self.table.dataSource = self;
    self.table.delegate = self;
    [self addSubview:self.table];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 6;
    layout.minimumLineSpacing = 10;
    layout.sectionInset = UIEdgeInsetsMake(6, 10, 12, 10);
    self.collection = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collection.backgroundColor = [UIColor clearColor];
    self.collection.dataSource = self;
    self.collection.delegate = self;
    [self.collection registerClass:[ELAppCell class] forCellWithReuseIdentifier:@"app"];
    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(el_longPress:)];
    longPress.minimumPressDuration = 0.45;
    [self.collection addGestureRecognizer:longPress];
    [self addSubview:self.collection];

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.text = @"No apps found.\nCheck the jinsb log for [EdgeLauncher] lines.";
    self.emptyLabel.font = [UIFont systemFontOfSize:14];
    self.emptyLabel.textColor = [UIColor secondaryLabelColor];
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.numberOfLines = 0;
    [self addSubview:self.emptyLabel];
    return self;
}
- (void)el_close:(id)sender { elClosePanel(); }
- (void)el_styleChanged:(UISegmentedControl *)sender {
    elPanelStyleOverride = (int)sender.selectedSegmentIndex;
    elHaptic();
    elRefreshPanel();
}
- (void)el_cycleStyle:(id)sender {
    elPanelStyleOverride = (elCurrentStyle() + 1) % 3;
    elHaptic();
    elRefreshPanel();
}
- (void)el_longPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    @try {
        NSIndexPath *indexPath =
            [self.collection indexPathForItemAtPoint:[gesture locationInView:self.collection]];
        ELApp *app = indexPath ? elAppAt(self.sections, indexPath) : nil;
        if (!app || app.shortcutName) return;
        elLastStarAt = CFAbsoluteTimeGetCurrent();
        elToggleFavorite(app.bundleID);
        elHaptic();
        NSLog(@"[EdgeLauncher] %@ %@", elIsFavorite(app.bundleID) ? @"starred" : @"unstarred", app.bundleID);
        elRefreshPanel();
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] long press: %@", e);
    }
}
// Lay the panel's contents out for a given panel size and style. Called from tweak code whenever
// the size or style changes, rather than from layoutSubviews.
- (void)el_layoutForSize:(CGSize)size style:(int)style {
    self.style = style;
    self.overrideUserInterfaceStyle = elTheme() == 1 ? UIUserInterfaceStyleDark
        : elTheme() == 2 ? UIUserInterfaceStyleLight : UIUserInterfaceStyleUnspecified;
    self.alpha = elPanelOpacity();
    self.layer.cornerRadius = elFullscreen() ? 0 : elCornerRadius();
    self.titleLabel.textColor = elAccentColor();
    self.styleControl.selectedSegmentTintColor = elAccentColor();
    [self.styleButton setTitleColor:elAccentColor() forState:UIControlStateNormal];
    self.blur.frame = CGRectMake(0, 0, size.width, size.height);
    BOOL dock = style == 1;
    self.blur.hidden = dock;
    self.backgroundColor = dock ? elAccentColor() : [UIColor clearColor];
    if (dock) self.layer.cornerRadius = MIN(elCornerRadius(), 20);
    self.titleLabel.hidden = YES;      // minimal: no words, no buttons on the panel
    self.styleControl.hidden = YES;
    self.styleButton.hidden = YES;
    self.closeButton.hidden = YES;
    self.emptyLabel.hidden = YES;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
    CGFloat headerHeight = 10;
    self.table.rowHeight = elIconSize() + elIconSpacing();
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.titleLabel.frame = CGRectMake(18, 14, size.width - 70, 26);
    self.closeButton.frame = CGRectMake(size.width - 46, 12, 30, 30);
    self.styleButton.frame = CGRectMake(8, 10, 52, 28);
    self.styleControl.frame = CGRectMake(14, 48, size.width - 28, 32);
    self.styleControl.selectedSegmentIndex = style;
    CGRect body = CGRectMake(0, headerHeight, size.width, size.height - headerHeight);
    self.table.frame = body;
    self.collection.frame = body;
    self.table.hidden = style != 0;
    self.collection.hidden = style == 0;
    self.emptyLabel.frame = CGRectInset(body, 18, 18);
    UICollectionViewFlowLayout *layout =
        (UICollectionViewFlowLayout *)self.collection.collectionViewLayout;
    layout.minimumLineSpacing = MAX(4, elIconSpacing() / 2);
    if (dock) {
        layout.itemSize = CGSizeMake(size.width - 16,
            elIconSize() + elIconSpacing() + (elShowAppNames() ? 34 : 0));
        layout.scrollDirection = UICollectionViewScrollDirectionVertical;
    } else {
        CGFloat columns = 4;
        CGFloat itemWidth = floor((size.width - 20 - (columns - 1) * 6) / columns);
        layout.itemSize = CGSizeMake(itemWidth,
            elIconSize() + elIconSpacing() + (elShowAppNames() ? 34 : 0));
        layout.scrollDirection = UICollectionViewScrollDirectionVertical;
    }
    [layout invalidateLayout];
}
// ---- table (list style) ----
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section < (NSInteger)self.sections.count
        ? (NSInteger)[self.sections[section][@"apps"] count] : 0;
}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return nil;   // minimal: no section words
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return 0.01;
}
- (NSArray<NSString *> *)sectionIndexTitlesForTableView:(UITableView *)tableView {
    NSMutableArray<NSString *> *titles = [NSMutableArray array];
    for (NSDictionary *section in self.sections) {
        NSString *title = section[@"title"];
        [titles addObject:title.length == 1 ? title : @"•"];
    }
    (void)titles; return nil;   // no letter index
}
- (NSInteger)tableView:(UITableView *)tableView
    sectionForSectionIndexTitle:(NSString *)title atIndex:(NSInteger)index {
    return index;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    ELApp *app = elAppAt(self.sections, indexPath);
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"app"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"app"];
    cell.backgroundColor = [UIColor clearColor];
    cell.textLabel.text = elShowAppNames() ? app.name : nil;
    cell.textLabel.font = [UIFont systemFontOfSize:16];
    cell.detailTextLabel.text = nil;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:11];
    cell.imageView.image = app.shortcutName
        ? [UIImage systemImageNamed:@"bolt.circle.fill"] : elIconForApp(app);
    cell.imageView.tintColor = elAccentColor();
    cell.imageView.layer.cornerRadius = elIconCorner(elIconSize());
    cell.imageView.layer.cornerCurve = kCACornerCurveContinuous;
    cell.imageView.clipsToBounds = YES;
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    ELApp *app = elAppAt(self.sections, indexPath);
    if (app) elLaunchApp(app);
}
- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView
    trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    ELApp *app = elAppAt(self.sections, indexPath);
    if (!app || app.shortcutName) return nil;
    NSString *title = elIsFavorite(app.bundleID) ? @"Unstar" : @"Star";
    UIContextualAction *star = [UIContextualAction
        contextualActionWithStyle:UIContextualActionStyleNormal
                            title:title
                          handler:^(UIContextualAction *action, UIView *view, void (^done)(BOOL)) {
                              elToggleFavorite(app.bundleID);
                              elHaptic();
                              elRefreshPanel();
                              done(YES);
                          }];
    star.backgroundColor = elAccentColor();
    return [UISwipeActionsConfiguration configurationWithActions:@[ star ]];
}
// ---- collection (dock and drawer styles) ----
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return self.sections.count;
}
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return section < (NSInteger)self.sections.count
        ? (NSInteger)[self.sections[section][@"apps"] count] : 0;
}
- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView
                  cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    ELAppCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"app"
                                                                forIndexPath:indexPath];
    ELApp *app = elAppAt(self.sections, indexPath);
    if (app) [cell el_configureWithApp:app dock:self.style == 1];
    return cell;
}
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if (CFAbsoluteTimeGetCurrent() - elLastStarAt < 0.7) return;
    ELApp *app = elAppAt(self.sections, indexPath);
    if (app) elLaunchApp(app);
}
@end

// ---------------- windows: the edge indicator and the panel ----------------
static UIWindow *elIndicatorWindow;
static UIView *elIndicatorPill;
static UIWindow *elPanelWindow;
static UIView *elPanelContent;              // full-screen, rotated with the interface
static UIView *elDimView;
static UIVisualEffectView *elBlurView;   // full-screen blur behind the panel
static CGSize elScreenSize;
static long elScreenOrientation = 1;
static unsigned elPanelTurn;                // invalidates watchers of an earlier opening

static ELPanel *elEnsurePanel(void) {
    if (!elPanel) {
        elPanel = [[ELPanel alloc] initWithFrame:CGRectMake(0, 0, 320, 560)];
        elPanel.tag = EL_TAG;
    }
    return elPanel;
}
static CGSize elPanelSize(CGSize screen, int style) {
    if (elFullscreen() && style != 1) {   // dock is always the compact strip
        return CGSizeMake(screen.width, screen.height);
    }
    CGFloat height = screen.height * elPanelHeightPct();
    if (style == 1) {
        NSUInteger count = 0;
        for (NSDictionary *section in elSections(1)) count += [section[@"apps"] count];
        CGFloat fit = count * (elIconSize() + elIconSpacing() + 8) + 16;
        return CGSizeMake(elIconSize() + 28, MIN(MAX(fit, elIconSize() + 40), height));
    }
    CGFloat width = MIN(elPanelWidth(), screen.width - 24);
    return CGSizeMake(width, height);
}
static CGRect elPanelFrame(CGSize screen, int style, BOOL shown) {
    CGSize size = elPanelSize(screen, style);
    CGFloat margin = elFullscreen() ? 0 : 10;
    CGFloat x = elSideIsLeft() ? margin : screen.width - margin - size.width;
    if (!shown) x = elSideIsLeft() ? -size.width - margin : screen.width + margin;
    CGFloat centerY = elFullscreen() ? screen.height / 2
                                     : screen.height * elIndicatorPosition();
    CGFloat y = MIN(MAX(centerY - size.height / 2, margin),
                    MAX(margin, screen.height - margin - size.height));
    return CGRectMake(x, y, size.width, size.height);
}
static void elLayoutPanelContent(void) {
    if (!elPanelContent) return;
    CGSize screen = elScreenSize;
    long orientation = elScreenOrientation;
    CGSize fixed = orientation >= 3 ? CGSizeMake(screen.height, screen.width) : screen;
    elPanelWindow.frame = CGRectMake(0, 0, fixed.width, fixed.height);
    elPanelContent.transform = CGAffineTransformIdentity;
    elPanelContent.bounds = CGRectMake(0, 0, screen.width, screen.height);
    elPanelContent.center = CGPointMake(fixed.width / 2, fixed.height / 2);
    elPanelContent.transform = CGAffineTransformMakeRotation(elAngle(orientation));
    elDimView.frame = CGRectMake(0, 0, screen.width, screen.height);
    elBlurView.frame = elDimView.frame;
    int style = elCurrentStyle();
    [elEnsurePanel() el_layoutForSize:elPanelSize(screen, style) style:style];
    elPanel.frame = elPanelFrame(screen, style, elPanelOpen);
}
static void elRefreshPanel(void) {
    @try {
        ELPanel *panel = elEnsurePanel();
        panel.sections = elSections(elCurrentStyle());
        panel.emptyLabel.hidden = panel.sections.count > 0;
        elLayoutPanelContent();
        [panel.table reloadData];
        [panel.collection reloadData];
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] refreshing panel: %@", e);
    }
}
static void elClosePanel(void) {
    if (!elPanelOpen) return;
    elPanelOpen = NO;
    elPanelTurn++;
    @try {
        CGRect frame = elPanelFrame(elScreenSize, elCurrentStyle(), NO);
        UIWindow *window = elPanelWindow;
        [UIView animateWithDuration:0.25
                         animations:^{ elPanel.frame = frame; elDimView.alpha = 0; elBlurView.alpha = 0; }
                         completion:^(BOOL finished) {
                             if (!elPanelOpen) window.hidden = YES;
                         }];
    } @catch (NSException *e) {
        elPanelWindow.hidden = YES;
    }
    if (elEnabled()) elIndicatorWindow.hidden = NO;
}
// While the panel is open the phone may turn, fold, or switch display: follow it, or close.
static void elWatchPanel(unsigned turn) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!elPanelOpen || turn != elPanelTurn) return;
        @try {
            UIWindowScene *scene = elScene();
            if (!scene || ![scene isEqual:elPanelWindow.windowScene]) {
                elPanelOpen = NO;
                elPanelWindow.hidden = YES;
                if (elEnabled()) elIndicatorWindow.hidden = NO;
                return;
            }
            CGSize size = scene.screen.bounds.size;
            long orientation = elOrientation(scene);
            if (!CGSizeEqualToSize(size, elScreenSize) || orientation != elScreenOrientation) {
                elScreenSize = size;
                elScreenOrientation = orientation;
                elLayoutPanelContent();
            }
        } @catch (NSException *e) {
            NSLog(@"[EdgeLauncher] watching panel: %@", e);
        }
        elWatchPanel(turn);
    });
}
static void elShowPanel(void) {
    if (!elEnabled()) return;
    if (elPanelOpen) { elClosePanel(); return; }
    @try {
        UIWindowScene *scene = elScene();
        if (!scene) {
            NSLog(@"[EdgeLauncher] no scene to show the panel in yet");
            return;
        }
        elScreenSize = scene.screen.bounds.size;
        elScreenOrientation = elOrientation(scene);
        ELPanel *panel = elEnsurePanel();
        if (!elPanelWindow) {
            elPanelWindow = [[UIWindow alloc] initWithWindowScene:scene];
            elPanelWindow.windowLevel = 1101;
            elPanelWindow.tag = EL_TAG;
            elPanelWindow.backgroundColor = [UIColor clearColor];
            elPanelContent = [[UIView alloc] initWithFrame:CGRectZero];
            elPanelContent.backgroundColor = [UIColor clearColor];
            [elPanelWindow addSubview:elPanelContent];
            elBlurView = [[UIVisualEffectView alloc] initWithEffect:elBlurEffect()];
            elBlurView.alpha = 0;
            elBlurView.userInteractionEnabled = NO;
            [elPanelContent addSubview:elBlurView];
            elDimView = [[UIView alloc] initWithFrame:CGRectZero];
            elDimView.backgroundColor = [UIColor blackColor];
            elDimView.alpha = 0;
            UITapGestureRecognizer *tap =
                [[UITapGestureRecognizer alloc] initWithTarget:panel action:@selector(el_close:)];
            [elDimView addGestureRecognizer:tap];
            [elPanelContent addSubview:elDimView];
            [elPanelContent addSubview:panel];
#ifdef RL_TWEAK_H
            rl_when_app_gone(elPanelWindow, @selector(setHidden:), YES);
#endif
        }
        if (elPanelWindow.windowScene != scene) elPanelWindow.windowScene = scene;
        panel.sections = elSections(elCurrentStyle());
        panel.emptyLabel.hidden = panel.sections.count > 0;
        elPanelOpen = YES;
        elLayoutPanelContent();
        [panel.table reloadData];
        [panel.collection reloadData];
        // Start off the edge, then slide in.
        panel.frame = elPanelFrame(elScreenSize, elCurrentStyle(), NO);
        elDimView.alpha = 0;
        elBlurView.effect = elBlurEffect();   // follow theme changes
        elBlurView.alpha = 0;
        elPanelWindow.hidden = NO;
        if (!elKeepIndicatorForPan) elIndicatorWindow.hidden = YES;
        elHaptic();
        CGRect shown = elPanelFrame(elScreenSize, elCurrentStyle(), YES);
        [UIView animateWithDuration:0.32
                              delay:0
             usingSpringWithDamping:0.88
              initialSpringVelocity:0
                            options:0
                         animations:^{ panel.frame = shown; elDimView.alpha = elBackgroundDim();
                                 elBlurView.alpha = elBackgroundBlur() ? elBlurAmount() : 0; }
                         completion:nil];
        NSLog(@"[EdgeLauncher] panel open: style %d, screen %.0fx%.0f, orientation %ld, %lu sections",
              elCurrentStyle(), elScreenSize.width, elScreenSize.height, elScreenOrientation,
              (unsigned long)panel.sections.count);
        elWatchPanel(++elPanelTurn);
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] showing panel: %@", e);
        elPanelOpen = NO;
        elPanelWindow.hidden = YES;
        if (elEnabled()) elIndicatorWindow.hidden = NO;
    }
}
static void elLaunchApp(ELApp *app) {
    if (app.shortcutName.length) {
        elClosePanel();
        NSString *name = [app.shortcutName
            stringByAddingPercentEncodingWithAllowedCharacters:
                [NSCharacterSet URLQueryAllowedCharacterSet]];
        NSURL *url = [NSURL URLWithString:
            [@"shortcuts://run-shortcut?name=" stringByAppendingString:name]];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            @try {
                [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
                NSLog(@"[EdgeLauncher] ran shortcut %@", app.shortcutName);
            } @catch (NSException *e) {
                NSLog(@"[EdgeLauncher] shortcut %@: %@", app.shortcutName, e);
            }
        });
        return;
    }
    if (!app.bundleID.length) return;
    elNoteLaunched(app.bundleID);
    elClosePanel();
    NSString *bundleID = app.bundleID;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        @try {
            id springBoard = [UIApplication sharedApplication];
            BOOL launched = NO;
            if ([springBoard respondsToSelector:@selector(launchApplicationWithIdentifier:suspended:)]) {
                launched = [springBoard launchApplicationWithIdentifier:bundleID suspended:NO];
            }
            NSLog(@"[EdgeLauncher] launch %@: %@", bundleID, launched ? @"ok" : @"refused");
        } @catch (NSException *e) {
            NSLog(@"[EdgeLauncher] launching %@: %@", bundleID, e);
        }
    });
}

static CGPoint elInterfacePoint(CGPoint fixedPoint, CGSize screen, long orientation) {
    CGSize fixed = orientation >= 3 ? CGSizeMake(screen.height, screen.width) : screen;
    CGPoint offset = elInterfaceVector(
        CGPointMake(fixedPoint.x - fixed.width / 2, fixedPoint.y - fixed.height / 2), orientation);
    return CGPointMake(screen.width / 2 + offset.x, screen.height / 2 + offset.y);
}
// During a swipe-in, highlight whatever is under the finger; releasing launches it.
static void elTrackFinger(CGPoint interfacePoint) {
    @try {
        ELApp *found = nil;
        NSIndexPath *indexPath = nil;
        if (elPanelOpen && elPanel && CGRectContainsPoint(elPanel.frame, interfacePoint)) {
            CGPoint local = CGPointMake(interfacePoint.x - elPanel.frame.origin.x,
                                        interfacePoint.y - elPanel.frame.origin.y);
            if (elCurrentStyle() == 0) {
                CGPoint inTable = CGPointMake(local.x - elPanel.table.frame.origin.x,
                                              local.y - elPanel.table.frame.origin.y +
                                                  elPanel.table.contentOffset.y);
                indexPath = [elPanel.table indexPathForRowAtPoint:inTable];
            } else {
                CGPoint inGrid = CGPointMake(local.x - elPanel.collection.frame.origin.x,
                                             local.y - elPanel.collection.frame.origin.y +
                                                 elPanel.collection.contentOffset.y);
                indexPath = [elPanel.collection indexPathForItemAtPoint:inGrid];
            }
            if (indexPath) found = elAppAt(elPanel.sections, indexPath);
        }
        if (found != elTrackingApp) {
            elTrackingApp = found;
            if (elHaptics() && found) {
                UISelectionFeedbackGenerator *tick = [UISelectionFeedbackGenerator new];
                [tick selectionChanged];
            }
            if (elCurrentStyle() == 0) {
                if (indexPath) {
                    [elPanel.table selectRowAtIndexPath:indexPath animated:NO
                                         scrollPosition:UITableViewScrollPositionNone];
                } else {
                    NSIndexPath *selected = elPanel.table.indexPathForSelectedRow;
                    if (selected) [elPanel.table deselectRowAtIndexPath:selected animated:NO];
                }
            }
        }
    } @catch (NSException *e) {}
}

// The indicator: a narrow window at the chosen edge. It takes the touches that begin on it, so
// keep it narrow (settings). A tap opens the panel; so does a swipe inward from it.
@interface ELIndicatorView : UIView
@end
@implementation ELIndicatorView
// Haptic touch: a firm press on the indicator opens the panel (devices with force sensing).
- (void)el_checkForce:(NSSet<UITouch *> *)touches {
    for (UITouch *touch in touches) {
        if (touch.maximumPossibleForce > 0 &&
            touch.force / touch.maximumPossibleForce > 0.75 && !elPanelOpen) {
            elHaptic();
            elShowPanel();
            return;
        }
    }
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self el_checkForce:touches];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self el_checkForce:touches];
}
@end
static ELIndicatorView *elIndicatorView;

@interface ELIndicatorTarget : NSObject
@end
@implementation ELIndicatorTarget
- (void)el_tapped:(id)sender { elShowPanel(); }
- (void)el_longPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan && !elPanelOpen) {
        elHaptic();
        elShowPanel();
    }
}
// Swipe from the indicator, continue onto an app, release to launch it.
// A fast flick inward instead keeps the panel open for tapping/scrolling.
- (void)el_panned:(UIPanGestureRecognizer *)gesture {
    @try {
        CGPoint fixed = [gesture translationInView:elIndicatorWindow];
        CGPoint movement = elInterfaceVector(fixed, elScreenOrientation);
        CGFloat inward = elSideIsLeft() ? movement.x : -movement.x;
        if (gesture.state == UIGestureRecognizerStateBegan) {
            elTrackingApp = nil;
            elPanOpenedPanel = NO;
            elKeepIndicatorForPan = YES;
        } else if (gesture.state == UIGestureRecognizerStateChanged) {
            if (!elPanelOpen && inward > 24) {
                elShowPanel();
                elPanOpenedPanel = elPanelOpen;
            }
            if (elPanelOpen) {
                CGPoint inWindow = [gesture locationInView:elIndicatorWindow];
                CGPoint fixedPoint = CGPointMake(elIndicatorWindow.frame.origin.x + inWindow.x,
                                                 elIndicatorWindow.frame.origin.y + inWindow.y);
                elTrackFinger(elInterfacePoint(fixedPoint, elScreenSize, elScreenOrientation));
            }
        } else if (gesture.state == UIGestureRecognizerStateEnded ||
                   gesture.state == UIGestureRecognizerStateCancelled) {
            CGPoint velocity = elInterfaceVector([gesture velocityInView:elIndicatorWindow],
                                                 elScreenOrientation);
            CGFloat inwardVelocity = elSideIsLeft() ? velocity.x : -velocity.x;
            ELApp *tracked = elTrackingApp;
            elTrackingApp = nil;
            elKeepIndicatorForPan = NO;
            if (elPanelOpen && tracked) {
                elLaunchApp(tracked);       // released on an app: launch it
            } else if (elPanelOpen && elPanOpenedPanel && elReleaseToClose()) {
                elTrackFinger(CGPointMake(-100, -100));
                elClosePanel();             // released anywhere else: close directly
            } else if (elPanelOpen && inwardVelocity > 900) {
                // Flicked open: stay open, clear the highlight.
                elTrackFinger(CGPointMake(-100, -100));
                elIndicatorWindow.hidden = YES;
            } else if (elPanelOpen) {
                elIndicatorWindow.hidden = YES;
            }
            elPanOpenedPanel = NO;
        }
    } @catch (NSException *e) {
        elKeepIndicatorForPan = NO;
        NSLog(@"[EdgeLauncher] indicator pan: %@", e);
    }
}
@end
static ELIndicatorTarget *elIndicatorTarget;

static NSString *elIndicatorSignature(UIWindowScene *scene, CGSize size, long orientation) {
    return [NSString stringWithFormat:@"%@ %.0fx%.0f %ld %d %.0f %.0f %.0f %.0f %d",
            scene, size.width, size.height, orientation, elSideIsLeft() ? 1 : 0,
            elIndicatorWidth(), elIndicatorOpacity() * 100, elIndicatorPosition() * 100,
            elIndicatorHeight() * 100,
            elAccent()];
}
static NSString *elPlacedSignature;

static void elPlaceIndicator(void) {
    @try {
        if (!elEnabled()) {
            elIndicatorWindow.hidden = YES;
            if (elPanelOpen) elClosePanel();
            return;
        }
        UIWindowScene *scene = elScene();
        if (!scene) return;
        CGSize screen = scene.screen.bounds.size;
        long orientation = elOrientation(scene);
        NSString *signature = elIndicatorSignature(scene, screen, orientation);
        if (elIndicatorWindow && [signature isEqualToString:elPlacedSignature] &&
            elIndicatorWindow.windowScene == scene) {
            if (!elPanelOpen) elIndicatorWindow.hidden = NO;
            return;
        }
        elScreenSize = screen;
        elScreenOrientation = orientation;
        if (!elIndicatorTarget) elIndicatorTarget = [ELIndicatorTarget new];
        if (!elIndicatorWindow) {
            elIndicatorWindow = [[UIWindow alloc] initWithWindowScene:scene];
            elIndicatorWindow.windowLevel = 1100;
            elIndicatorWindow.tag = EL_TAG;
            elIndicatorWindow.backgroundColor = [UIColor clearColor];
            elIndicatorView = [[ELIndicatorView alloc] initWithFrame:CGRectZero];
            elIndicatorView.backgroundColor = [UIColor clearColor];
            [elIndicatorWindow addSubview:elIndicatorView];
            elIndicatorPill = [[UIView alloc] initWithFrame:CGRectZero];
            elIndicatorPill.backgroundColor = [UIColor whiteColor];   // recoloured on placement
            elIndicatorPill.layer.cornerCurve = kCACornerCurveContinuous;
            elIndicatorPill.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.25].CGColor;
            elIndicatorPill.layer.borderWidth = 0.5;
            elIndicatorPill.userInteractionEnabled = NO;
            [elIndicatorView addSubview:elIndicatorPill];
            UITapGestureRecognizer *tap =
                [[UITapGestureRecognizer alloc] initWithTarget:elIndicatorTarget
                                                        action:@selector(el_tapped:)];
            [elIndicatorWindow addGestureRecognizer:tap];
            UIPanGestureRecognizer *pan =
                [[UIPanGestureRecognizer alloc] initWithTarget:elIndicatorTarget
                                                        action:@selector(el_panned:)];
            [elIndicatorWindow addGestureRecognizer:pan];
            UILongPressGestureRecognizer *longPress =
                [[UILongPressGestureRecognizer alloc] initWithTarget:elIndicatorTarget
                                                              action:@selector(el_longPressed:)];
            longPress.minimumPressDuration = 0.35;
            [elIndicatorWindow addGestureRecognizer:longPress];
#ifdef RL_TWEAK_H
            rl_when_app_gone(elIndicatorWindow, @selector(setHidden:), YES);
#endif
        }
        if (elIndicatorWindow.windowScene != scene) elIndicatorWindow.windowScene = scene;
        CGFloat touchWidth = MAX(elIndicatorWidth(), 18);
        CGFloat height = round(screen.height * elIndicatorHeight());
        CGFloat centreY = screen.height * elIndicatorPosition();
        CGRect interfaceRect = CGRectMake(elSideIsLeft() ? 0 : screen.width - touchWidth,
                                          centreY - height / 2, touchWidth, height);
        elIndicatorWindow.frame = elFixedRect(interfaceRect, screen, orientation);
        elIndicatorView.frame = elIndicatorWindow.bounds;
        // The pill inside its window, in fixed coordinates: a vertical bar on an upright display,
        // a horizontal one when the interface is sideways.
        CGRect bounds = elIndicatorWindow.bounds;
        CGFloat pillWidth = elIndicatorWidth();
        if (orientation >= 3) {
            CGFloat pillHeight = pillWidth;
            elIndicatorPill.frame = CGRectMake(6, elSideIsLeft() ? 0 : bounds.size.height - pillHeight,
                                               bounds.size.width - 12, pillHeight);
            elIndicatorPill.layer.cornerRadius = pillHeight / 2;
        } else {
            elIndicatorPill.frame = CGRectMake(elSideIsLeft() ? 0 : bounds.size.width - pillWidth, 6,
                                               pillWidth, bounds.size.height - 12);
            elIndicatorPill.layer.cornerRadius = pillWidth / 2;
        }
        elIndicatorPill.alpha = elIndicatorOpacity();
        elIndicatorPill.backgroundColor = elAccentColor();
        elPlacedSignature = signature;
        if (!elPanelOpen) elIndicatorWindow.hidden = NO;
        NSLog(@"[EdgeLauncher] indicator placed: %@ edge, screen %.0fx%.0f, orientation %ld",
              elSideIsLeft() ? @"left" : @"right", screen.width, screen.height, orientation);
    } @catch (NSException *e) {
        NSLog(@"[EdgeLauncher] placing indicator: %@", e);
    }
}

%ctor {
    elIconCache = [NSCache new];
    elIconCache.countLimit = 240;
    elLoadState();
    static int toggleToken, openToken, closeToken;
    notify_register_dispatch("com.edgelauncher.toggle", &toggleToken, dispatch_get_main_queue(),
                             ^(int token) { elShowPanel(); });
    notify_register_dispatch("com.edgelauncher.open", &openToken, dispatch_get_main_queue(),
                             ^(int token) { if (!elPanelOpen) elShowPanel(); });
    notify_register_dispatch("com.edgelauncher.close", &closeToken, dispatch_get_main_queue(),
                             ^(int token) { elClosePanel(); });
#ifdef RL_TWEAK_H
    rl_pref_changed(EL, ^{
        elPlacedSignature = nil;
        elPlaceIndicator();
        if (elPanelOpen) elRefreshPanel();
    });
#endif
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        elReloadAppsIfNeeded(NO);
        elPlaceIndicator();
        // Rotation, folding, display switches and lock/unlock can strand the indicator:
        // check every two seconds and put it back where it belongs.
        static dispatch_source_t timer;
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC),
                                  2 * NSEC_PER_SEC, NSEC_PER_SEC / 2);
        dispatch_source_set_event_handler(timer, ^{ elPlaceIndicator(); });
        dispatch_resume(timer);
    });
    NSLog(@"[EdgeLauncher] started (style %d, %@ edge)", elCurrentStyle(),
          elSideIsLeft() ? @"left" : @"right");
}
