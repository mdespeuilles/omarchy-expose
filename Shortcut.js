.pragma library

// Turns a Qt key press into a Hyprland binding ("SUPER + SHIFT + E"), parses
// one back, and finds a clash in `hyprctl binds -j`. Pure, tested with node
// (tests/shortcut.test.js), so Qt's enum values are spelled out here.

var SHIFT = 0x02000000, CONTROL = 0x04000000, ALT = 0x08000000, META = 0x10000000

// Order matches how Omarchy writes bindings: SUPER, CTRL, ALT, SHIFT.
var MODIFIERS = [
  { qt: META, name: "SUPER", label: "Super", mask: 64 },
  { qt: CONTROL, name: "CTRL", label: "Ctrl", mask: 4 },
  { qt: ALT, name: "ALT", label: "Alt", mask: 8 },
  { qt: SHIFT, name: "SHIFT", label: "Shift", mask: 1 }
]

// Keys that are only modifiers: pressing them alone captures nothing yet.
var MODIFIER_KEYS = [0x01000020, 0x01000021, 0x01000022, 0x01000023, 0x01001103,
                     0x01000053, 0x01000054, 0x01000056, 0x01000057, 0x01000024, 0x01000025, 0x01000026]

var KEY_ESCAPE = 0x01000000

// Keys named the same on every layout. Everything else is stored by keycode,
// which survives AZERTY/QWERTY differences (digits, punctuation).
var NAMED = {}
NAMED[0x20] = { name: "SPACE", label: "Space" }
NAMED[0x01000001] = { name: "TAB", label: "Tab" }
NAMED[0x01000002] = { name: "TAB", label: "Tab" }        // Backtab = Shift+Tab
NAMED[0x01000004] = { name: "RETURN", label: "Enter" }
NAMED[0x01000005] = { name: "RETURN", label: "Enter" }
NAMED[KEY_ESCAPE] = { name: "ESCAPE", label: "Esc" }
NAMED[0x01000003] = { name: "BACKSPACE", label: "Backspace" }
NAMED[0x01000006] = { name: "INSERT", label: "Insert" }
NAMED[0x01000007] = { name: "DELETE", label: "Delete" }
NAMED[0x01000009] = { name: "PRINT", label: "Print" }
NAMED[0x01000010] = { name: "HOME", label: "Home" }
NAMED[0x01000011] = { name: "END", label: "End" }
NAMED[0x01000012] = { name: "LEFT", label: "←" }
NAMED[0x01000013] = { name: "UP", label: "↑" }
NAMED[0x01000014] = { name: "RIGHT", label: "→" }
NAMED[0x01000015] = { name: "DOWN", label: "↓" }
NAMED[0x01000016] = { name: "PRIOR", label: "Page Up" }
NAMED[0x01000017] = { name: "NEXT", label: "Page Down" }

var F1 = 0x01000030, F35 = 0x01000052

function modifiersOf(qtModifiers) {
  var out = []
  for (var i = 0; i < MODIFIERS.length; i++)
    if (qtModifiers & MODIFIERS[i].qt) out.push(MODIFIERS[i])
  return out
}

function isModifierKey(key) {
  return MODIFIER_KEYS.indexOf(key) >= 0
}

// Which modifier flag a modifier key carries, so a release can drop it:
// Qt still reports the flag on the release event of that very key.
function modifierFlagOf(key) {
  if (key === 0x01000022 || key === 0x01000053 || key === 0x01000054) return META
  if (key === 0x01000021) return CONTROL
  if (key === 0x01000023 || key === 0x01001103) return ALT
  if (key === 0x01000020) return SHIFT
  return 0
}

// Live label while only modifiers are held, e.g. ["Super", "Shift"].
// releasedKey, when given, is the key just let go.
function heldLabels(qtModifiers, releasedKey) {
  var mods = qtModifiers & ~modifierFlagOf(releasedKey || 0)
  return modifiersOf(mods).map(function(m) { return m.label })
}

function printableLabel(text) {
  var s = String(text || "")
  if (s.length !== 1) return ""
  var c = s.charCodeAt(0)
  if (c < 33 || c === 127 || (c >= 0x80 && c < 0xa0)) return ""
  return s.toUpperCase()
}

// Returns { status, combo, labels, mask, key, keycode }
//   status: "held" (modifiers only), "cancel" (bare Esc), "needsModifier",
//           "unsupported" or "ok".
function fromEvent(key, qtModifiers, scanCode, text) {
  var mods = modifiersOf(qtModifiers)
  var labels = mods.map(function(m) { return m.label })
  if (isModifierKey(key)) return { status: "held", labels: labels }
  if (key === KEY_ESCAPE && mods.length === 0) return { status: "cancel", labels: [] }

  var keyName = "", keyLabel = "", keycode = 0
  var isFunctionKey = key >= F1 && key <= F35
  if (key >= 0x41 && key <= 0x5a) {
    keyName = String.fromCharCode(key)
    keyLabel = keyName
  } else if (isFunctionKey) {
    keyName = "F" + (key - F1 + 1)
    keyLabel = keyName
  } else if (NAMED[key]) {
    keyName = NAMED[key].name
    keyLabel = NAMED[key].label
  } else if (scanCode > 8 && scanCode < 1000) {
    keycode = scanCode
    keyName = "code:" + scanCode
    keyLabel = printableLabel(text) || keyName
  } else {
    return { status: "unsupported", labels: labels }
  }

  if (mods.length === 0 && !isFunctionKey) return { status: "needsModifier", labels: labels.concat([keyLabel]) }

  var mask = 0
  for (var i = 0; i < mods.length; i++) mask |= mods[i].mask
  return {
    status: "ok",
    combo: mods.map(function(m) { return m.name }).concat([keyName]).join(" + "),
    labels: labels.concat([keyLabel]),
    mask: mask,
    key: keycode ? "" : keyName,
    keycode: keycode
  }
}

// "SUPER + SHIFT + code:13" -> { mask, key, keycode, labels }; null if invalid.
// label, when given, names the last key (from the comment in bindings.lua).
function parseCombo(combo, label) {
  var parts = String(combo || "").split("+").map(function(p) { return p.trim() }).filter(function(p) { return p !== "" })
  if (parts.length === 0) return null
  var mask = 0, labels = []
  for (var i = 0; i < parts.length - 1; i++) {
    var up = parts[i].toUpperCase()
    var mod = null
    for (var j = 0; j < MODIFIERS.length; j++) if (MODIFIERS[j].name === up) mod = MODIFIERS[j]
    if (up === "CONTROL") mod = MODIFIERS[1]
    if (up === "WIN" || up === "LOGO" || up === "MOD4") mod = MODIFIERS[0]
    if (!mod) return null
    mask |= mod.mask
    labels.push(mod.label)
  }
  var last = parts[parts.length - 1]
  var m = /^code:(\d{1,3})$/i.exec(last)
  var keycode = m ? Number(m[1]) : 0
  var keyLabel = last
  if (!keycode) {
    for (var k in NAMED) if (NAMED[k].name === last.toUpperCase()) keyLabel = NAMED[k].label
  }
  var lastLabel = String(label || "").split("+").pop().trim()
  if (keycode && lastLabel) keyLabel = lastLabel
  labels.push(keyLabel)
  return { mask: mask, key: keycode ? "" : last.toUpperCase(), keycode: keycode, labels: labels }
}

function sameKey(bind, wanted) {
  if (wanted.keycode) return Number(bind.keycode) === wanted.keycode
  return String(bind.key || "").toUpperCase() === wanted.key
}

// binds: parsed `hyprctl binds -j`. Returns the clashing binding's
// description (bounded), or "" when the combination is free. The Exposé's own
// binding never counts.
function findConflict(binds, wanted, ownDescription) {
  if (!Array.isArray(binds) || !wanted) return ""
  for (var i = 0; i < binds.length && i < 5000; i++) {
    var b = binds[i]
    if (!b || b.submap || b.mouse) continue
    if (b.description === ownDescription) continue
    if (Number(b.modmask) !== wanted.mask) continue
    if (!sameKey(b, wanted)) continue
    var what = String(b.description || "") || (String(b.dispatcher || "") + " " + String(b.arg || "")).trim()
    what = what.replace(/[\u0000-\u001f\u007f]/g, " ")
    return what.length > 80 ? what.slice(0, 80) + "…" : (what || "?")
  }
  return ""
}

// Whether Hyprland has loaded the Exposé binding for this combination.
function isActive(binds, wanted, ownDescription) {
  if (!Array.isArray(binds) || !wanted) return false
  for (var i = 0; i < binds.length && i < 5000; i++) {
    var b = binds[i]
    if (b && b.description === ownDescription && Number(b.modmask) === wanted.mask && sameKey(b, wanted)) return true
  }
  return false
}
