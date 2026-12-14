.pragma library

// Pure helpers for the Exposé overlay: turning Hyprland's toplevels into a
// bounded list of window rows, filtering them, and fitting them in a grid.
// Nothing here touches QML objects beyond reading plain properties, so it can
// be exercised with node (see tests/model.test.js).

var MAX_WINDOWS = 120
var MAX_TEXT = 300

function normalizeAddress(value) {
  var s = String(value === undefined || value === null ? "" : value).trim().toLowerCase()
  if (!s) return ""
  if (s.slice(0, 2) === "0x") s = s.slice(2)
  if (!/^[0-9a-f]{1,16}$/.test(s)) return ""
  return "0x" + s
}

function cleanText(value) {
  var s = String(value === undefined || value === null ? "" : value)
  // Drop control characters; the text is shown as PlainText anyway.
  s = s.replace(/[\u0000-\u001f\u007f]/g, " ").trim()
  return s.length > MAX_TEXT ? s.slice(0, MAX_TEXT) + "…" : s
}

// Qt lists (ObjectModel.values, QVariantList) are array-like but not Arrays.
function toArray(value) {
  if (!value || typeof value.length !== "number") return []
  var out = []
  for (var i = 0; i < value.length; i++) out.push(value[i])
  return out
}

function num(value, fallback) {
  var n = Number(value)
  return isFinite(n) ? n : fallback
}

// toplevels: array of HyprlandToplevel-like objects
//   { address, title, workspace: { id, name }, lastIpcObject: { class, at, size, focusHistoryID, ... } }
// Returns rows sorted by workspace, then by position on screen.
function buildWindows(toplevels, activeAddress) {
  var list = toArray(toplevels)
  var active = normalizeAddress(activeAddress)
  var out = []
  for (var i = 0; i < list.length && out.length < MAX_WINDOWS; i++) {
    var t = list[i]
    if (!t) continue
    var address = normalizeAddress(t.address)
    if (!address) continue
    var ws = t.workspace
    var wsId = ws ? num(ws.id, 0) : 0
    // Special workspaces (scratchpads, minimized) have negative ids.
    if (!ws || wsId <= 0) continue
    var ipc = t.lastIpcObject || {}
    if (ipc.mapped === false) continue
    var size = toArray(ipc.size)
    var at = toArray(ipc.at)
    var w = Math.max(1, num(size[0], 16))
    var h = Math.max(1, num(size[1], 10))
    out.push({
      address: address,
      title: cleanText(t.title || ipc.title || ""),
      appClass: cleanText(ipc["class"] || ipc.initialClass || ""),
      workspaceId: wsId,
      workspaceName: cleanText(ws.name || String(wsId)),
      x: num(at[0], 0),
      y: num(at[1], 0),
      width: w,
      height: h,
      aspect: Math.max(0.25, Math.min(4, w / h)),
      focusHistory: num(ipc.focusHistoryID, 9999),
      active: address === active,
      toplevel: t
    })
  }
  out.sort(function(a, b) {
    if (a.workspaceId !== b.workspaceId) return a.workspaceId - b.workspaceId
    if (Math.abs(a.y - b.y) > 40) return a.y - b.y
    if (a.x !== b.x) return a.x - b.x
    return a.focusHistory - b.focusHistory
  })
  return out
}

// Distinct workspaces present in rows, in order: [{ id, name, count }]
function workspacesOf(rows) {
  var seen = {}
  var out = []
  for (var i = 0; i < rows.length; i++) {
    var r = rows[i]
    if (seen[r.workspaceId] === undefined) {
      seen[r.workspaceId] = out.length
      out.push({ id: r.workspaceId, name: r.workspaceName, count: 0 })
    }
    out[seen[r.workspaceId]].count++
  }
  return out
}

// workspaceId 0 means every workspace.
function filterWindows(rows, workspaceId, text) {
  var needle = String(text || "").toLowerCase()
  return rows.filter(function(r) {
    if (workspaceId && r.workspaceId !== workspaceId) return false
    if (!needle) return true
    return r.title.toLowerCase().indexOf(needle) >= 0
      || r.appClass.toLowerCase().indexOf(needle) >= 0
  })
}

// Fits n cells into width x height. Each cell holds a thumbnail of the given
// aspect plus a label strip of labelHeight. Returns the column count that
// makes thumbnails biggest, and the x/y of every cell with rows centered.
function layout(n, width, height, gap, labelHeight, aspect, maxCellWidth) {
  var result = { columns: 0, rows: 0, cellWidth: 0, cellHeight: 0, positions: [] }
  if (n <= 0 || width <= 0 || height <= 0) return result
  var a = aspect > 0 ? aspect : 16 / 10
  var best = null
  for (var cols = 1; cols <= n; cols++) {
    var rows = Math.ceil(n / cols)
    var cw = (width - gap * (cols - 1)) / cols
    var ch = (height - gap * (rows - 1)) / rows
    if (cw <= 0 || ch <= labelHeight) continue
    var thumbW = Math.min(cw, (ch - labelHeight) * a, maxCellWidth > 0 ? maxCellWidth : cw)
    if (!best || thumbW > best.thumbW + 0.5) best = { cols: cols, rows: rows, thumbW: thumbW }
  }
  if (!best) return result
  var cellW = Math.floor(best.thumbW)
  var cellH = Math.floor(best.thumbW / a + labelHeight)
  var totalH = best.rows * cellH + (best.rows - 1) * gap
  var top = Math.max(0, (height - totalH) / 2)
  for (var i = 0; i < n; i++) {
    var row = Math.floor(i / best.cols)
    var col = i % best.cols
    var inRow = Math.min(best.cols, n - row * best.cols)
    var rowW = inRow * cellW + (inRow - 1) * gap
    var left = (width - rowW) / 2
    result.positions.push({
      x: Math.round(left + col * (cellW + gap)),
      y: Math.round(top + row * (cellH + gap))
    })
  }
  result.columns = best.cols
  result.rows = best.rows
  result.cellWidth = cellW
  result.cellHeight = cellH
  return result
}

// Moves a selection through a grid laid out by layout(): dx/dy in cells.
function step(index, count, columns, dx, dy) {
  if (count <= 0) return -1
  if (index < 0 || index >= count) return 0
  if (dx) return Math.max(0, Math.min(count - 1, index + dx))
  var row = Math.floor(index / columns)
  var col = index % columns
  var rows = Math.ceil(count / columns)
  var nextRow = Math.max(0, Math.min(rows - 1, row + dy))
  if (nextRow === row) return index
  // Rows are centered, so a short last row is shifted: keep the column under
  // the same horizontal spot as far as possible.
  var inRow = Math.min(columns, count - row * columns)
  var inNext = Math.min(columns, count - nextRow * columns)
  var center = col - (inRow - 1) / 2
  var nextCol = Math.round(center + (inNext - 1) / 2)
  nextCol = Math.max(0, Math.min(inNext - 1, nextCol))
  return nextRow * columns + nextCol
}
