// Alarm Countdown - made by Khaled (@khaledfatah9).
// Runs in the stock Clock app ("app": "com.apple.mobiletimer" in package.json).
// Shows how long is left until each alarm, and the next alarm in a banner on top.

let enabled = true;
const originals = new WeakMap();   // detail label -> its text before we appended a countdown
let banner = null;
let loggedOnce = false;

function accent() {
  const c = cls("UIColor");
  const name = String(pref("color") || "Orange");
  if (name === "Blue") return c.systemBlueColor();
  if (name === "Green") return c.systemGreenColor();
  if (name === "White") return c.whiteColor();
  return c.systemOrangeColor();
}
function fmt(ms) {
  const mins = Math.max(0, Math.round(ms / 60000));
  if (mins < 1) return "in less than a minute";
  if (mins < 60) return "in " + mins + "m";
  const h = Math.floor(mins / 60), m = mins % 60;
  if (h < 24) return "in " + h + "h" + (m ? " " + m + "m" : "");
  const d = Math.floor(h / 24);
  return "in " + d + "d " + (h % 24) + "h";
}
// "7:00", "7:00 AM", "٧:٠٠ ص" -> {hour, minute} in 24h, or null.
function parseTime(text) {
  if (!text) return null;
  const t = String(text).replace(/[٠-٩]/g, d => "٠١٢٣٤٥٦٧٨٩".indexOf(d)).trim();
  const m = t.match(/^(\d{1,2})[:.](\d{2})\s*(AM|PM|ص|م)?$/i);
  if (!m) return null;
  let hour = Number(m[1]); const minute = Number(m[2]);
  const suffix = (m[3] || "").toUpperCase();
  if (suffix === "PM" || suffix === "م") { if (hour < 12) hour += 12; }
  if (suffix === "AM" || suffix === "ص") { if (hour === 12) hour = 0; }
  if (hour > 23 || minute > 59) return null;
  return { hour, minute, hasSuffix: !!suffix };
}
// Which weekdays an alarm repeats on, from its detail text. null = every day / one-time.
function repeatDays(detail) {
  const t = String(detail || "").toLowerCase();
  if (/every day|daily|كل يوم|يوميًا|يوميا/.test(t)) return null;
  if (/weekday|أيام الأسبوع|ايام الأسبوع/.test(t)) return [1, 2, 3, 4, 5];
  if (/weekend|نهاية الأسبوع/.test(t)) return [0, 6];
  const names = [["sun", 0], ["الأحد", 0], ["mon", 1], ["الاثنين", 1], ["tue", 2], ["الثلاثاء", 2],
                 ["wed", 3], ["الأربعاء", 3], ["thu", 4], ["الخميس", 4], ["fri", 5], ["الجمعة", 5],
                 ["sat", 6], ["السبت", 6]];
  const days = [];
  for (const [name, day] of names) if (t.includes(name) && !days.includes(day)) days.push(day);
  return days.length ? days : null;
}
function nextOccurrence(time, days) {
  const now = new Date();
  for (let add = 0; add < 8; add++) {
    const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() + add, time.hour, time.minute, 0, 0);
    if (d <= now) continue;
    if (days && !days.includes(d.getDay())) continue;
    return d;
  }
  return null;
}
function rectInWindow(view) {
  try { return view.convertRect_toView_(view.bounds(), null); } catch (e) { return view.frame(); }
}
function centerIn(rect, outer) {
  const cx = rect[0] + rect[2] / 2, cy = rect[1] + rect[3] / 2;
  return cx >= outer[0] && cx <= outer[0] + outer[2] && cy >= outer[1] && cy <= outer[1] + outer[3];
}
function ancestorCell(view) {
  let v = view;
  for (let i = 0; i < 10 && v; i++) {
    if (String(v.class()).includes("Cell")) return v;
    v = v.superview();
  }
  return null;
}
function restore() {
  for (const label of views("UILabel")) {
    if (originals.has(label)) { try { label.setText_(originals.get(label)); } catch (e) {} }
  }
  if (banner) { try { banner.setHidden_(true); } catch (e) {} }
}
function ensureBanner(window) {
  if (banner) return banner;
  try {
    banner = cls("UILabel").alloc().init();
    banner.setAccessibilityIdentifier_("AlarmCountdownBanner");
    banner.setTextAlignment_(1);                       // center
    banner.setFont_(cls("UIFont").systemFontOfSize_weight_(15, 0.3));
    banner.setTextColor_(cls("UIColor").whiteColor());
    banner.layer().setCornerRadius_(16);
    banner.layer().setMasksToBounds_(true);
    banner.setUserInteractionEnabled_(false);
    window.addSubview_(banner);
  } catch (e) { log("AlarmCountdown: banner failed", String(e)); banner = null; }
  return banner;
}
function update() {
  try {
    if (!enabled) { restore(); return; }
    const labels = views("UILabel");
    const switches = views("UISwitch");
    const alarms = [];
    for (const label of labels) {
      let text = null;
      try { text = label.text(); } catch (e) {}
      const time = parseTime(text);
      if (!time) continue;
      const cell = ancestorCell(label);
      if (!cell) continue;
      const cellRect = rectInWindow(cell);
      // AM/PM may be its own small label next to the time.
      if (!time.hasSuffix) {
        for (const other of labels) {
          if (other === label) continue;
          let ot = null; try { ot = other.text(); } catch (e) {}
          if (/^(AM|PM|ص|م)$/i.test(String(ot || "").trim()) && centerIn(rectInWindow(other), cellRect)) {
            const fixed = parseTime(text + " " + ot);
            if (fixed) { time.hour = fixed.hour; }
            break;
          }
        }
      }
      // The switch and the detail label ("Alarm", "Alarm, Mon-Fri", ...) in the same cell.
      let isOn = true, detailLabel = null, detailText = "";
      for (const sw of switches) {
        if (centerIn(rectInWindow(sw), cellRect)) { try { isOn = !!sw.isOn(); } catch (e) {} break; }
      }
      for (const other of labels) {
        if (other === label) continue;
        let ot = null; try { ot = other.text(); } catch (e) {}
        if (!ot || parseTime(ot) || /^(AM|PM|ص|م)$/i.test(String(ot).trim())) continue;
        if (centerIn(rectInWindow(other), cellRect) && String(ot).length > detailText.length) {
          detailLabel = other; detailText = String(ot);
        }
      }
      const baseDetail = detailLabel && originals.has(detailLabel)
        ? originals.get(detailLabel) : detailText;
      const when = isOn ? nextOccurrence(time, repeatDays(baseDetail)) : null;
      alarms.push({ label, cell, detailLabel, baseDetail, isOn, when, time });
    }
    if (!loggedOnce) {
      loggedOnce = true;
      log("AlarmCountdown: found " + alarms.length + " alarm(s), " +
          alarms.filter(a => a.isOn).length + " on");
    }
    // Countdown under every alarm: appended to its detail line.
    for (const a of alarms) {
      if (!a.detailLabel) continue;
      if (!originals.has(a.detailLabel)) originals.set(a.detailLabel, a.baseDetail);
      const show = !!pref("showEach") && a.isOn && a.when;
      const text = show ? a.baseDetail + "  •  ⏳ " + fmt(a.when - new Date()) : a.baseDetail;
      try { if (a.detailLabel.text() !== text) a.detailLabel.setText_(text); } catch (e) {}
    }
    // Next alarm banner on top.
    const upcoming = alarms.filter(a => a.isOn && a.when).sort((x, y) => x.when - y.when)[0];
    const windows = views("UIWindow");
    if (pref("showNext") && upcoming && windows.length) {
      const win = windows[0];
      const b = ensureBanner(win);
      if (b) {
        const wf = win.bounds();
        const hh = upcoming.time.hour % 12 === 0 ? 12 : upcoming.time.hour % 12;
        const mm = String(upcoming.time.minute).padStart(2, "0");
        const ap = upcoming.time.hour < 12 ? "AM" : "PM";
        b.setText_("⏰ Next alarm " + hh + ":" + mm + " " + ap + "  •  " + fmt(upcoming.when - new Date()));
        b.setBackgroundColor_(accent().colorWithAlphaComponent_(0.92));
        b.setFrame_([16, 108, wf[2] - 32, 34]);
        b.setHidden_(false);
        win.bringSubviewToFront_(b);
      }
    } else if (banner) {
      try { banner.setHidden_(true); } catch (e) {}
    }
  } catch (e) {
    log("AlarmCountdown error:", String(e));
  }
}
update();
every(5, update);
onPrefs(update);
onSwitch(on => { enabled = on; update(); });
log("AlarmCountdown loaded (made by Khaled @khaledfatah9)");
