// node tests/model.test.js
const fs = require("fs"), path = require("path"), vm = require("vm"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "..", "ExposeModel.js"), "utf8").replace(".pragma library", "")
const M = {}; vm.createContext(M); vm.runInContext(src, M)

const tl = (addr, ws, title, cls, at, size) => ({ address: addr, title, workspace: { id: ws, name: String(ws) },
  lastIpcObject: { class: cls, at, size, focusHistoryID: 0, mapped: true } })

// addresses are validated, special workspaces dropped, sorted by ws then position
const rows = M.buildWindows([
  tl("55e4AB", 2, "B", "kitty", [800, 0], [800, 600]),
  tl("0x1", 1, "A", "firefox", [0, 0], [1600, 900]),
  tl("not-hex; rm -rf", 1, "evil", "x", [0, 0], [1, 1]),
  tl("0x2", -98, "scratch", "x", [0, 0], [1, 1]),
  tl("0x3", 2, "<img src=x>", "code", [0, 0], [800, 600]),
], "0x55E4ab")
assert.strictEqual(JSON.stringify(rows.map(r => r.address)), JSON.stringify(["0x1", "0x3", "0x55e4ab"]))
assert.strictEqual(rows[2].active, true)
assert.strictEqual(rows[1].title, "<img src=x>")  // kept as text; rendered as PlainText

assert.strictEqual(JSON.stringify(M.workspacesOf(rows).map(w => [w.id, w.count])), JSON.stringify([[1, 1], [2, 2]]))
assert.strictEqual(M.filterWindows(rows, 2, "").length, 2)
assert.strictEqual(M.filterWindows(rows, 0, "FIRE").length, 1)

// layout fits everything inside the area
for (let n = 1; n <= 30; n++) {
  const L = M.layout(n, 1800, 900, 30, 30, 16 / 10, 760)
  assert.strictEqual(L.positions.length, n)
  for (const p of L.positions) {
    assert.ok(p.x >= 0 && p.x + L.cellWidth <= 1800 + 1, "x in bounds n=" + n)
    assert.ok(p.y >= 0 && p.y + L.cellHeight <= 900 + 1, "y in bounds n=" + n)
  }
}
assert.strictEqual(M.layout(0, 100, 100, 1, 1, 1, 0).positions.length, 0)

// keyboard stepping
assert.strictEqual(M.step(0, 5, 3, 1, 0), 1)
assert.strictEqual(M.step(4, 5, 3, 1, 0), 4)
assert.strictEqual(M.step(1, 5, 3, 0, 1), 4)   // centered short row: nearest cell below
assert.ok([0, 1].includes(M.step(3, 5, 3, 0, -1)))   // bottom-left sits between top 0 and 1
assert.strictEqual(M.step(0, 5, 3, 0, -1), 0)        // top row stays
console.log("ok")
// Qt hands over array-like lists, not Arrays
const arrayLike = { length: 1, 0: tl("0xabc", 3, "Q", "qt", { length: 2, 0: 5, 1: 6 }, { length: 2, 0: 400, 1: 200 }) }
const qt = M.buildWindows(arrayLike, "")
assert.strictEqual(qt.length, 1)
assert.strictEqual(qt[0].aspect, 2)
console.log("ok (array-like)")
