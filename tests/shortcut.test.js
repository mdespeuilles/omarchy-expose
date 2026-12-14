// node tests/shortcut.test.js
const fs = require("fs"), path = require("path"), vm = require("vm"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "..", "Shortcut.js"), "utf8").replace(".pragma library", "")
const S = {}; vm.createContext(S); vm.runInContext(src, S)
const j = v => JSON.parse(JSON.stringify(v))
const META = 0x10000000, SHIFT = 0x02000000, CTRL = 0x04000000

let r = S.fromEvent(0x45, META, 26, "e")                       // Super+E
assert.strictEqual(r.status, "ok"); assert.strictEqual(r.combo, "SUPER + E"); assert.strictEqual(r.mask, 64)
r = S.fromEvent(0x22, META | SHIFT, 13, "4")                    // AZERTY digit: by keycode
assert.strictEqual(r.combo, "SUPER + SHIFT + code:13"); assert.deepStrictEqual(j(r.labels), ["Super", "Shift", "4"])
assert.strictEqual(S.fromEvent(0x01000022, META, 133, "").status, "held")
assert.strictEqual(S.fromEvent(0x01000000, 0, 9, "").status, "cancel")
assert.strictEqual(S.fromEvent(0x45, 0, 26, "e").status, "needsModifier")
assert.strictEqual(S.fromEvent(0x01000032, 0, 69, "").combo, "F3")   // F-keys alone are fine
assert.strictEqual(S.fromEvent(0x01000013, CTRL, 111, "").combo, "CTRL + UP")
assert.strictEqual(S.fromEvent(0x99999, META, 0, "").status, "unsupported")

let p = S.parseCombo("ALT + SHIFT + code:13", "Alt + Shift + 4")
assert.deepStrictEqual(j(p), { mask: 9, key: "", keycode: 13, labels: ["Alt", "Shift", "4"] })
assert.strictEqual(S.parseCombo("BOGUS + E"), null)
assert.deepStrictEqual(j(S.parseCombo("SUPER + E").labels), ["Super", "E"])

const binds = [
  { modmask: 64, key: "E", keycode: 0, description: "Exposé", submap: "" },
  { modmask: 64, key: "W", keycode: 0, description: "Fermer la fenêtre", submap: "" },
  { modmask: 9, key: "", keycode: 13, description: "Screenshot de zone", submap: "" },
  { modmask: 64, key: "X", keycode: 0, description: "", dispatcher: "exec", arg: "foo\nbar", submap: "" },
]
assert.strictEqual(S.findConflict(binds, S.parseCombo("SUPER + E"), "Exposé"), "")       // our own
assert.strictEqual(S.findConflict(binds, S.parseCombo("SUPER + W"), "Exposé"), "Fermer la fenêtre")
assert.strictEqual(S.findConflict(binds, S.parseCombo("ALT + SHIFT + code:13"), "Exposé"), "Screenshot de zone")
assert.strictEqual(S.findConflict(binds, S.parseCombo("SUPER + X"), "Exposé"), "exec foo bar")
assert.strictEqual(S.findConflict(binds, S.parseCombo("SUPER + D"), "Exposé"), "")
assert.strictEqual(S.isActive(binds, S.parseCombo("SUPER + E"), "Exposé"), true)
assert.strictEqual(S.isActive(binds, S.parseCombo("SUPER + D"), "Exposé"), false)
console.log("ok")
// releasing Super drops it from the live keycaps even though Qt still flags it
assert.deepStrictEqual(j(S.heldLabels(META | SHIFT, 0x01000053)), ["Shift"])
assert.deepStrictEqual(j(S.heldLabels(META, 0)), ["Super"])
console.log("ok (release)")
