function extraSymbols() {
  var rows = [
    ["→", "right arrow next forward symbol"],
    ["←", "left arrow back previous symbol"],
    ["↑", "up arrow above north symbol"],
    ["↓", "down arrow below south symbol"],
    ["↗", "top right arrow diagonal launch symbol"],
    ["↘", "bottom right arrow diagonal symbol"],
    ["↔", "left right bidirectional arrow symbol"],
    ["⇒", "double right arrow implies symbol"],
    ["⌘", "command mac key clover symbol"],
    ["⌥", "option alt mac key symbol"],
    ["⇧", "shift key up arrow symbol"],
    ["⌃", "control ctrl key caret symbol"],
    ["⏎", "return enter key newline symbol"],
    ["⌫", "backspace delete key symbol"],
    ["✓", "check checkmark done tick yes symbol"],
    ["✕", "cross close multiply x no symbol"],
    ["★", "filled star favorite rating symbol"],
    ["☆", "outline star bookmark symbol"],
    ["•", "bullet dot middle point list symbol"],
    ["·", "interpunct middle dot separator symbol"],
    ["—", "em dash long hyphen punctuation"],
    ["–", "en dash range punctuation"],
    ["…", "ellipsis three dots horizontal"],
    ["°", "degree temperature angle math symbol"],
    ["±", "plus minus tolerance math symbol"],
    ["×", "times multiply cross math symbol"],
    ["÷", "divide division obelus math symbol"],
    ["≠", "not equal unequal math symbol"],
    ["≤", "less than or equal math symbol"],
    ["≥", "greater than or equal math symbol"],
    ["≈", "approximately almost equal math symbol"],
    ["∞", "infinity forever math symbol"],
    ["√", "square root radical math symbol"],
    ["π", "pi greek math constant symbol"],
    ["∑", "sigma summation sum math symbol"],
    ["€", "euro currency money symbol"],
    ["£", "pound sterling currency money symbol"],
    ["¥", "yen yuan currency money symbol"],
    ["₹", "rupee indian currency money symbol"],
    ["₿", "bitcoin crypto currency symbol"],
    ["©", "copyright legal notice symbol"],
    ["®", "registered trademark legal symbol"],
    ["™", "trademark legal brand symbol"],
    ["§", "section legal paragraph symbol"],
    ["¶", "pilcrow paragraph punctuation symbol"],
    ["⚡", "lightning bolt flash power energy"],
    ["♥", "heart suit love card symbol"],
    ["♦", "diamond suit gem card symbol"]
  ]
  var out = []
  for (var i = 0; i < rows.length; i++) {
    out.push({ e: rows[i][0], k: rows[i][1], cat: "symbols", title: displayTitle(rows[i][1]) })
  }
  return out
}

function displayTitle(keywords) {
  var raw = String(keywords || "").trim()
  if (!raw) return ""
  var words = raw.split(/\s+/).slice(0, 3)
  var out = []
  for (var i = 0; i < words.length; i++) {
    var w = words[i].replace(/[_-]+/g, " ").trim()
    if (!w) continue
    out.push(w.charAt(0).toUpperCase() + w.slice(1))
  }
  return out.join(" ")
}

function classifyEmoji(item) {
  if (!item || !item.e) return "symbols"
  if (item.cat) return String(item.cat)
  var cp = item.e.codePointAt ? item.e.codePointAt(0) : item.e.charCodeAt(0)
  var k = String(item.k || "")

  if ((cp >= 0x1F600 && cp <= 0x1F64F) || (cp >= 0x1F910 && cp <= 0x1F92F)
      || (cp >= 0x1F970 && cp <= 0x1F97F) || (cp >= 0x1FAE0 && cp <= 0x1FAEF)) {
    return "smileys"
  }
  if ((cp >= 0x1F442 && cp <= 0x1F487) || (cp >= 0x1F90C && cp <= 0x1F90F)
      || (cp >= 0x1F918 && cp <= 0x1F91F) || (cp >= 0x1F930 && cp <= 0x1F93F)
      || (cp >= 0x1F9D0 && cp <= 0x1F9FF) || (cp >= 0x1FAF0 && cp <= 0x1FAFF)
      || (cp >= 0x261D && cp <= 0x270D && /\b(hand|thumb|wave|clap|finger|fist|point)\b/i.test(k))) {
    return "people"
  }
  if ((cp >= 0x1F300 && cp <= 0x1F3FA) || (cp >= 0x1F400 && cp <= 0x1F43F)
      || (cp >= 0x1F940 && cp <= 0x1F96F) || (cp >= 0x1F980 && cp <= 0x1F9C9)
      || (cp >= 0x1FAB0 && cp <= 0x1FABF) || (cp >= 0x1FAD0 && cp <= 0x1FADF)) {
    return "nature"
  }
  if ((cp >= 0x1F488 && cp <= 0x1F5FF) || (cp >= 0x1F680 && cp <= 0x1F6FF)
      || (cp >= 0x1FA70 && cp <= 0x1FAAC)) {
    return "objects"
  }
  return "symbols"
}

function parseEmojis(rawJson) {
  var out = []
  var seen = {}
  var syms = extraSymbols()
  var parsed = []
  try {
    var data = JSON.parse(String(rawJson || "[]"))
    if (Array.isArray(data)) parsed = data
  } catch (e) {
    parsed = []
  }

  for (var i = 0; i < parsed.length; i++) {
    var row = parsed[i]
    if (!row || !row.e || seen[row.e]) continue
    seen[row.e] = true
    out.push({
      e: String(row.e),
      k: String(row.k || ""),
      cat: classifyEmoji(row),
      title: displayTitle(row.k || row.e)
    })
  }
  for (var j = 0; j < syms.length; j++) {
    if (!seen[syms[j].e]) {
      seen[syms[j].e] = true
      out.push(syms[j])
    }
  }
  return out
}

function recordRecent(recentList, emojiChar, maxCount) {
  var ch = String(emojiChar || "").trim()
  var cap = Number(maxCount) || 24
  var src = Array.isArray(recentList) ? recentList : []
  if (!ch) return src.slice(0, cap)
  var next = [ch]
  for (var i = 0; i < src.length && next.length < cap; i++) {
    var cur = String(src[i] || "").trim()
    if (cur && cur !== ch) next.push(cur)
  }
  return next
}

function filterEmojis(allItems, recentList, category, query, limit) {
  var items = Array.isArray(allItems) ? allItems : []
  var recents = Array.isArray(recentList) ? recentList : []
  var cat = String(category || "all")
  var needle = String(query || "").trim().toLowerCase()
  var max = (limit === undefined || limit === null) ? 1200 : Math.max(0, Number(limit) || 1200)

  if (cat === "recent" && !needle) {
    var byChar = {}
    for (var m = 0; m < items.length; m++) byChar[items[m].e] = items[m]
    var recOut = []
    for (var r = 0; r < recents.length && recOut.length < max; r++) {
      var rc = recents[r]
      if (byChar[rc]) recOut.push(byChar[rc])
      else if (rc) recOut.push({ e: rc, k: rc, cat: "symbols", title: rc })
    }
    return recOut
  }

  var out = []
  for (var i = 0; i < items.length; i++) {
    var it = items[i]
    if (!it || !it.e) continue
    if (!needle && cat !== "all" && cat !== "recent" && it.cat !== cat) continue
    if (needle) {
      var hay = (String(it.k || "") + " " + String(it.e || "") + " " + String(it.cat || "")).toLowerCase()
      if (hay.indexOf(needle) === -1) continue
    }
    out.push(it)
    if (out.length >= max) break
  }
  return out
}

if (typeof module !== "undefined") {
  module.exports = {
    extraSymbols: extraSymbols,
    displayTitle: displayTitle,
    classifyEmoji: classifyEmoji,
    parseEmojis: parseEmojis,
    recordRecent: recordRecent,
    filterEmojis: filterEmojis
  }
}
