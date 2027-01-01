// EdgeLauncher Lite - made by Khaled (@khaledfatah9).
// JavaScript source version for the original jinsb app: add Khaled's source,
// switch it on, Inject. Tap or swipe in from the edge, slide onto an app,
// release to launch; release anywhere else and the panel closes.
// Full native version: https://github.com/Echtar/EdgeLauncher

let enabled = true;
let win = null, pill = null, blurView = null, panel = null;
let iconViews = [];        // {view, bundleId, rect}
let panelOpen = false;
let tracking = false, startX = 0, openedBySwipe = false, highlighted = null;
let pillRect = [0,0,0,0], panelRect = [0,0,0,0];
let screenW = device.width, screenH = device.height;

function accentColor() {
  const c = cls("UIColor");
  switch (String(pref("accent") || "Black")) {
    case "Orange": return c.systemOrangeColor();
    case "Blue": return c.systemBlueColor();
    case "Purple": return c.systemPurpleColor();
    case "Pink": return c.systemPinkColor();
    case "Green": return c.systemGreenColor();
    case "White": return c.whiteColor();
    default: return c.blackColor();
  }
}
function outlineColor() {
  const c = cls("UIColor");
  switch (String(pref("edgeOutline") || "White")) {
    case "Yellow": return c.systemYellowColor();
    case "Red": return c.systemRedColor();
    case "Green": return c.systemGreenColor();
    case "Blue": return c.systemBlueColor();
    case "None": return null;
    default: return c.whiteColor();
  }
}
function rightSide() { return String(pref("side") || "Right") !== "Left"; }
function favorites() {
  return String(pref("favorites") || "").split(",").map(s => s.trim()).filter(Boolean).slice(0, 10);
}
function appIcon(bundleId) {
  try {
    return cls("UIImage").call("_applicationIconImageForBundleIdentifier:format:scale:",
                              bundleId, 2, device.scale || 3);
  } catch (e) { return null; }
}
function launch(bundleId) {
  try {
    const ok = cls("UIApplication").sharedApplication()
      .call("launchApplicationWithIdentifier:suspended:", bundleId, false);
    log("EdgeLauncherLite launch " + bundleId + ": " + (ok ? "ok" : "refused"));
  } catch (e) { log("EdgeLauncherLite launch failed", bundleId, String(e)); }
}
function makeView(className, frame) {
  const v = cls(className).alloc().initWithFrame_(frame);
  return v;
}
function ensureWindow() {
  if (win) return true;
  try {
    const screen = cls("UIScreen").mainScreen();
    const b = screen.bounds();
    screenW = b[2]; screenH = b[3];
    win = makeView("UIWindow", [0, 0, screenW, screenH]);
    // Attach to SpringBoard's window scene, or the window never shows.
    try {
      for (const w of views("UIWindow")) {
        const scene = w.windowScene();
        if (scene) { win.setWindowScene_(scene); break; }
      }
    } catch (e) { log("EdgeLauncherLite scene attach failed:", String(e)); }
    win.setWindowLevel_(1100);
    win.setBackgroundColor_(cls("UIColor").clearColor());
    const vc = cls("UIViewController").alloc().init();
    win.setRootViewController_(vc);
    // Full-screen blur behind the panel.
    const effect = cls("UIBlurEffect").effectWithStyle_(8);   // system thin material dark-ish
    blurView = cls("UIVisualEffectView").alloc().initWithEffect_(effect);
    blurView.setFrame_([0, 0, screenW, screenH]);
    blurView.setAlpha_(0);
    blurView.setUserInteractionEnabled_(false);
    vc.view().addSubview_(blurView);
    // Dock strip panel.
    panel = makeView("UIView", [0, 0, 80, 200]);
    panel.setBackgroundColor_(accentColor());
    panel.layer().setCornerRadius_(20);
    panel.layer().setMasksToBounds_(true);
    panel.setAlpha_(0);
    panel.setUserInteractionEnabled_(false);
    vc.view().addSubview_(panel);
    // Edge pill.
    pill = makeView("UIView", [0, 0, 15, 200]);
    pill.setBackgroundColor_(accentColor());
    pill.layer().setCornerRadius_(7);
    pill.setUserInteractionEnabled_(false);
    vc.view().addSubview_(pill);
    win.setHidden_(false);
    whenGone(win, "setHidden:", 1);
    layout(false);
    log("EdgeLauncherLite window ready " + screenW + "x" + screenH);
    return true;
  } catch (e) {
    log("EdgeLauncherLite window failed:", String(e));
    win = null;
    return false;
  }
}
function layout(open) {
  if (!win) return;
  const ew = Number(pref("edgeWidth") || 15);
  const eh = screenH * Number(pref("edgeHeight") || 36) / 100;
  const cy = screenH * Number(pref("edgePosition") || 45) / 100;
  const px = rightSide() ? screenW - ew : 0;
  pillRect = [px, cy - eh / 2, ew, eh];
  pill.setFrame_(pillRect);
  pill.setBackgroundColor_(accentColor());
  pill.setAlpha_(open ? 0 : Number(pref("edgeOpacity") || 100) / 100);
  const oc = outlineColor();
  if (oc) {
    pill.layer().setBorderWidth_(2);
    pill.layer().setBorderColor_(oc.CGColor());
    pill.layer().setShadowColor_(oc.CGColor());
    const glow = Number(pref("glowAmount") == null ? 60 : pref("glowAmount")) / 100;
    pill.layer().setShadowOpacity_(glow * 0.95);
    pill.layer().setShadowRadius_(glow * 12);
    pill.layer().setShadowOffset_([0, 0]);
    pill.layer().setMasksToBounds_(false);
  } else {
    pill.layer().setBorderWidth_(0);
    pill.layer().setShadowOpacity_(0);
  }
  // Panel sized to fit its icons, centred on the edge position.
  const size = Number(pref("iconSize") || 54);
  const spacing = Number(pref("iconSpacing") || 14);
  const favs = favorites();
  const pw = size + 28;
  const ph = favs.length * size + (favs.length + 1) * spacing;
  const panelX = rightSide() ? screenW - pw - 10 : 10;
  const panelY = Math.max(40, Math.min(screenH - ph - 40, cy - ph / 2));
  panelRect = [panelX, panelY, pw, ph];
  panel.setFrame_(panelRect);
  panel.setBackgroundColor_(accentColor());
  panel.setAlpha_(open ? 1 : 0);
  blurView.setAlpha_(open && pref("blur") ? 1 : 0);
  // (Re)build icons.
  for (const item of iconViews) { try { item.view.removeFromSuperview(); } catch (e) {} }
  iconViews = [];
  favs.forEach((bundleId, i) => {
    const y = spacing + i * (size + spacing);
    const iv = makeView("UIImageView", [14, y, size, size]);
    const img = appIcon(bundleId);
    if (img) iv.setImage_(img);
    iv.setContentMode_(1);                       // scale aspect fit
    iv.layer().setCornerRadius_(size * 0.22);
    iv.layer().setMasksToBounds_(true);
    iv.setUserInteractionEnabled_(false);
    panel.addSubview_(iv);
    iconViews.push({ view: iv, bundleId,
                     rect: [panelX + 14, panelY + y, size, size] });
  });
  win.setFrame_([0, 0, screenW, screenH]);
}
function setOpen(open) {
  panelOpen = open;
  highlighted = null;
  if (!open) layout(false);
  else layout(true);
}
function iconAt(x, y) {
  for (const item of iconViews) {
    const r = item.rect, pad = 8;
    if (x >= r[0] - pad && x <= r[0] + r[2] + pad &&
        y >= r[1] - pad && y <= r[1] + r[3] + pad) return item;
  }
  return null;
}
function setHighlight(item) {
  if (highlighted === item) return;
  if (highlighted) { try { highlighted.view.setAlpha_(1); } catch (e) {} }
  highlighted = item;
  if (item) {
    try { item.view.setAlpha_(0.65); } catch (e) {}
    try { cls("UIImpactFeedbackGenerator").alloc().initWithStyle_(1).impactOccurred(); } catch (e) {}
  }
}
// The fullscreen window must only take touches on the pill (closed) or
// anywhere (open, so tap-outside closes); everything else passes through.
hook("UIWindow", "hitTest:withEvent:", (self, orig, point, event) => {
  try {
    if (!enabled || !win || String(self) !== String(win)) return orig(point, event);
    if (panelOpen) return orig(point, event);
    const x = point[0], y = point[1], pad = 6;
    if (x >= pillRect[0] - pad && x <= pillRect[0] + pillRect[2] + pad &&
        y >= pillRect[1] && y <= pillRect[1] + pillRect[3]) return orig(point, event);
    return null;
  } catch (e) { return orig(point, event); }
});
// All touch handling in one hook on our own window.
hook("UIWindow", "sendEvent:", (self, orig, event) => {
  try {
    if (!enabled || !win || String(self) !== String(win)) { orig(event); return; }
    const touches = event.allTouches();
    const touch = touches && touches.anyObject();
    if (!touch) { orig(event); return; }
    const phase = touch.phase();                 // 0 began, 1 moved, 2 stationary, 3 ended, 4 cancelled
    const loc = touch.locationInView_(null);     // screen coordinates
    const x = loc[0], y = loc[1];
    if (phase === 0) {
      tracking = true; openedBySwipe = false; startX = x;
      if (!panelOpen) {
        // Touch began on the pill: open on swipe-in or on release (tap).
      }
    } else if (phase === 1 && tracking) {
      const inward = rightSide() ? (startX - x) : (x - startX);
      if (!panelOpen && inward > 12) { openedBySwipe = true; setOpen(true); }
      if (panelOpen) setHighlight(iconAt(x, y));
    } else if ((phase === 3 || phase === 4) && tracking) {
      tracking = false;
      if (!panelOpen) {
        setOpen(true);                           // tap on the pill
      } else if (highlighted) {
        const id = highlighted.bundleId;
        setOpen(false);
        launch(id);
      } else if (openedBySwipe || phase === 3) {
        setOpen(false);                          // released anywhere else: close
      }
    }
  } catch (e) {
    log("EdgeLauncherLite touch error:", String(e));
    orig(event);
  }
});
function apply() {
  if (!enabled) {
    if (win) { try { win.setHidden_(true); } catch (e) {} }
    return;
  }
  if (ensureWindow()) {
    try { win.setHidden_(false); } catch (e) {}
    layout(panelOpen);
  }
}
apply();
every(5, () => { if (enabled && !panelOpen) apply(); });   // rotation / display changes
onPrefs(apply);
onSwitch(on => { enabled = on; panelOpen = false; apply(); });
log("EdgeLauncherLite loaded (made by Khaled @khaledfatah9)");
