// LockStyle — restyles the REAL lock screen clock/date in place. Made by Khaled (@khaledfatah9)
// No overlay window: finds SpringBoard's own lock screen labels and moves/restyles them.
let logged = false;
const originals = new Map();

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
  const name = String(pref("font") || "Thin");
  if (name === "Rounded" || name === "Serif") {
    try {
      const d = f.systemFontOfSize_weight_(size, -0.4).fontDescriptor()
        .fontDescriptorWithDesign_(name === "Rounded" ? "rounded" : "serif");
      if (d) return f.fontWithDescriptor_size_(d, size);
    } catch (e) {}
  }
  const w = name === "Thin" ? -0.8 : name === "Light" ? -0.4 : name === "Bold" ? 0.4 : 0;
  return f.systemFontOfSize_weight_(size, w);
}
function remember(l) {
  const k = String(l);
  if (!originals.has(k)) {
    try { originals.set(k, { frame: l.frame(), font: l.font(), color: l.textColor(), align: l.textAlignment() }); } catch (e) {}
  }
}
function restore() {
  try {
    for (const l of views("UILabel")) {
      const o = originals.get(String(l));
      if (o) { l.setFrame_(o.frame); l.setFont_(o.font); l.setTextColor_(o.color); l.setTextAlignment_(o.align); }
    }
  } catch (e) {}
  originals.clear();
}
function apply() {
  const W = device.width, H = device.height;
  const size = Number(pref("clockSize") || 64);
  const x = W * Number(pref("posX") == null ? 8 : pref("posX")) / 100;
  const y = H * Number(pref("posY") == null ? 14 : pref("posY")) / 100;
  const alignName = String(pref("align") || "Left");
  const align = alignName === "Center" ? 1 : alignName === "Right" ? 2 : 0;
  let timeLabel = null, dateLabel = null;
  const seen = [];
  try {
    for (const l of views("UILabel")) {
      let txt = "", fs = 0;
      try { txt = String(l.text() || "").trim(); fs = l.font().pointSize(); } catch (e) {}
      if (!txt) continue;
      if (fs >= 28) seen.push(txt + " @" + Math.round(fs));
      if (/^\d{1,2}:\d{2}$/.test(txt) && fs >= 28) timeLabel = l;
      else if (/(Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday)/.test(txt) && txt.length < 40 && fs >= 12) dateLabel = l;
    }
  } catch (e) { log("LockStyle scan failed: " + e); }
  if (!logged) { logged = true; log("LockStyle big labels: " + seen.join(" | ")); }
  if (timeLabel) {
    remember(timeLabel);
    // move in its superview's coordinates: use window coords via convertRect if available
    try {
      const sup = timeLabel.superview();
      const target = [x, y, W - x - 16, size * 1.3];
      const local = sup ? sup.convertRect_fromView_(target, null) : target;
      timeLabel.setFrame_(local);
    } catch (e) { timeLabel.setFrame_([x, y, W - x - 16, size * 1.3]); }
    timeLabel.setFont_(font(size));
    timeLabel.setTextColor_(color());
    timeLabel.setTextAlignment_(align);
    if (pref("shadow")) {
      timeLabel.layer().setShadowColor_(cls("UIColor").blackColor().CGColor());
      timeLabel.layer().setShadowOpacity_(0.35);
      timeLabel.layer().setShadowRadius_(4);
      timeLabel.layer().setShadowOffset_([0, 1]);
      timeLabel.layer().setMasksToBounds_(false);
    }
  }
  if (dateLabel && pref("showDate")) {
    remember(dateLabel);
    try {
      const sup = dateLabel.superview();
      const target = [x + 2, y + size * 1.28, W - x - 16, 26];
      const local = sup ? sup.convertRect_fromView_(target, null) : target;
      dateLabel.setFrame_(local);
    } catch (e) {}
    dateLabel.setFont_(font(16));
    dateLabel.setTextColor_(color());
    dateLabel.setTextAlignment_(align);
  }
}
onPrefs(() => apply());
onSwitch((on) => { if (on) apply(); else restore(); });
every(1, () => apply());
apply();
log("LockStyle loaded — restyling stock lock screen (made by Khaled @khaledfatah9)");
