// LockStyle — minimal lock screen clock, made by Khaled (@khaledfatah9)
let win = null, weatherL = null, clockL = null, dateL = null, customL = null, batteryL = null;
const hidden = new Map();

function color() {
  const c = cls("UIColor");
  switch (String(pref("color") || "White")) {
    case "Black": return c.blackColor();
    case "Yellow": return c.systemYellowColor();
    case "Orange": return c.systemOrangeColor();
    case "Pink": return c.systemPinkColor();
    case "Blue": return c.systemBlueColor();
    case "Green": return c.systemGreenColor();
    default: return c.whiteColor();
  }
}
function font(size) {
  const f = cls("UIFont");
  switch (String(pref("font") || "Thin")) {
    case "Light": return f.systemFontOfSize_weight_(size, -0.4);
    case "Regular": return f.systemFontOfSize_weight_(size, 0);
    case "Bold": return f.systemFontOfSize_weight_(size, 0.4);
    case "Rounded": {
      const d = f.systemFontOfSize_weight_(size, -0.4).fontDescriptor().fontDescriptorWithDesign_("rounded");
      return d ? f.fontWithDescriptor_size_(d, size) : f.systemFontOfSize_weight_(size, -0.4);
    }
    case "Serif": {
      const d = f.systemFontOfSize_weight_(size, -0.4).fontDescriptor().fontDescriptorWithDesign_("serif");
      return d ? f.fontWithDescriptor_size_(d, size) : f.systemFontOfSize_weight_(size, -0.4);
    }
    default: return f.systemFontOfSize_weight_(size, -0.8); // Thin
  }
}
function label(size) {
  const l = cls("UILabel").alloc().init();
  l.setTextColor_(color());
  l.setFont_(font(size));
  if (pref("shadow")) {
    l.layer().setShadowColor_(cls("UIColor").blackColor().CGColor());
    l.layer().setShadowOpacity_(0.35);
    l.layer().setShadowRadius_(4);
    l.layer().setShadowOffset_([0, 1]);
    l.layer().setMasksToBounds_(false);
  }
  win.addSubview_(l);
  return l;
}
function alignValue() {
  const a = String(pref("align") || "Left");
  return a === "Center" ? 1 : a === "Right" ? 2 : 0;
}
function place(l, x, y, w, h) {
  l.setFrame_([x, y, w, h]);
  l.setTextAlignment_(alignValue());
}
function pad(n) { return (n < 10 ? "0" : "") + n; }
let lockLogged = false;
function isLocked() {
  try {
    const m = cls("SBLockScreenManager").sharedInstance();
    if (m) return !!m.isUILocked();
  } catch (e) {}
  try {
    const m2 = cls("SBAssistantController");
  } catch (e) {}
  if (!lockLogged) { lockLogged = true; log("LockStyle: lock manager not found, showing always"); }
  return true;
}
function update() {
  if (!win) return;
  const locked = isLocked();
  win.setHidden_(locked ? 0 : 1);
  if (!locked) { restore(); return; }
  const W = device.width, H = device.height;
  const size = Number(pref("clockSize") || 64);
  const x = W * Number(pref("posX") == null ? 8 : pref("posX")) / 100;
  const y = H * Number(pref("posY") == null ? 14 : pref("posY")) / 100;
  const w = W - x - 16;
  const now = new Date();
  let h = now.getHours();
  if (!pref("hour24")) { h = h % 12; if (h === 0) h = 12; }
  let t = pad(h) + ":" + pad(now.getMinutes());
  if (pref("showSeconds")) t += ":" + pad(now.getSeconds());
  clockL.setText_(t);
  clockL.setFont_(font(size));
  clockL.setTextColor_(color());
  place(clockL, x, y, w, size * 1.25);
  const days = ["Sun","Mon","Tue","Wed","Thu","Fri","Sat"];
  const months = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"];
  dateL.setText_("• " + days[now.getDay()] + " " + pad(now.getDate()) + "." + pad(now.getMonth() + 1) + ".");
  dateL.setHidden_(pref("showDate") ? 0 : 1);
  place(dateL, x + 2, y + size * 1.22, w, 24);
  weatherL.setText_(String(pref("weatherText") || ""));
  weatherL.setHidden_(pref("showWeather") ? 0 : 1);
  place(weatherL, x + 2, y - 30, w, 26);
  const ct = String(pref("customText") || "");
  customL.setText_(ct);
  customL.setHidden_(ct ? 0 : 1);
  place(customL, x + 2, y + size * 1.22 + 26, w, 24);
  if (pref("showBattery")) {
    try {
      const d = cls("UIDevice").currentDevice();
      d.setBatteryMonitoringEnabled_(1);
      const lvl = Math.round(d.batteryLevel() * 100);
      batteryL.setText_("🔋 " + (lvl >= 0 ? lvl + "%" : ""));
    } catch (e) { batteryL.setText_(""); }
    batteryL.setHidden_(0);
  } else batteryL.setHidden_(1);
  place(batteryL, x + 2, y - 58, w, 26);
  hideStock();
}
function hideStock() {
  if (!pref("hideStock")) { restore(); return; }
  try {
    for (const l of views("UILabel")) {
      if (l === clockL || l === dateL || l === weatherL || l === customL || l === batteryL) continue;
      let txt = "";
      try { txt = String(l.text() || ""); } catch (e) {}
      const isTime = /^\d{1,2}:\d{2}$/.test(txt.trim());
      const isDate = /(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday|January|February|March|April|May|June|July|August|September|October|November|December)/.test(txt) && txt.length < 40;
      if (isTime || isDate) {
        const key = String(l);
        if (!hidden.has(key)) hidden.set(key, l.alpha());
        l.setAlpha_(0);
      }
    }
  } catch (e) {}
}
function restore() {
  try {
    for (const l of views("UILabel")) {
      const key = String(l);
      if (hidden.has(key)) l.setAlpha_(hidden.get(key));
    }
  } catch (e) {}
  hidden.clear();
}
function build() {
  if (win) { update(); return; }
  win = cls("UIWindow").alloc().initWithFrame_([0, 0, device.width, device.height]);
  try {
    const scenes = views("UIWindow");
    if (scenes.length && scenes[0].windowScene()) win.setWindowScene_(scenes[0].windowScene());
  } catch (e) { log("LockStyle scene attach failed: " + e); }
  win.setWindowLevel_(1050);
  win.setBackgroundColor_(cls("UIColor").clearColor());
  win.setUserInteractionEnabled_(0);
  weatherL = label(18); clockL = label(64); dateL = label(16); customL = label(16); batteryL = label(16);
  win.setHidden_(0);
  whenGone(win, "setHidden:", 1);
  update();
  log("LockStyle window ready (made by Khaled @khaledfatah9)");
}
hook("UIWindow", "hitTest:withEvent:", (self, orig, point, event) => {
  if (win && String(self) === String(win)) return null;
  return orig(point, event);
});
onPrefs(() => { if (win) { weatherL.setTextColor_(color()); dateL.setTextColor_(color()); customL.setTextColor_(color()); batteryL.setTextColor_(color()); update(); } });
onSwitch((on) => {
  if (on) build();
  else { restore(); if (win) win.setHidden_(1); }
});
every(1, () => { if (win) update(); });
build();
log("LockStyle loaded (made by Khaled @khaledfatah9)");
