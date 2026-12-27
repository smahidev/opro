// Pure date and calendar grid helpers for opro.clock.

function pad2(n) {
  return n < 10 ? "0" + String(n) : String(n)
}

// Build a 42-cell (6x7) Monday-first month grid.
function monthGrid(year, month) {
  var now = new Date()
  var todayY = now.getFullYear()
  var todayM = now.getMonth()
  var todayD = now.getDate()

  var first = new Date(year, month, 1)
  // JS getDay(): 0=Sun..6=Sat -> Monday-first offset 0=Mon..6=Sun
  var offset = (first.getDay() + 6) % 7
  var daysInMonth = new Date(year, month + 1, 0).getDate()
  var daysInPrev = new Date(year, month, 0).getDate()

  var cells = []
  for (var i = 0; i < 42; i++) {
    var dNum, cYear, cMonth, inMonth
    if (i < offset) {
      dNum = daysInPrev - offset + i + 1
      cMonth = month === 0 ? 11 : month - 1
      cYear = month === 0 ? year - 1 : year
      inMonth = false
    } else if (i >= offset + daysInMonth) {
      dNum = i - (offset + daysInMonth) + 1
      cMonth = month === 11 ? 0 : month + 1
      cYear = month === 11 ? year + 1 : year
      inMonth = false
    } else {
      dNum = i - offset + 1
      cMonth = month
      cYear = year
      inMonth = true
    }

    cells.push({
      day: dNum,
      year: cYear,
      month: cMonth,
      inMonth: inMonth,
      isToday: (cYear === todayY && cMonth === todayM && dNum === todayD)
    })
  }
  return cells
}

function weekdayHeaders(locale) {
  var names = []
  // 2024-01-01 was a Monday.
  for (var i = 0; i < 7; i++) {
    var d = new Date(2024, 0, 1 + i)
    var s = d.toLocaleDateString(locale, "ddd")
    names.push(s.length > 2 ? s.slice(0, 2) : s)
  }
  return names
}

function monthTitle(year, month, locale) {
  var d = new Date(year, month, 1)
  return d.toLocaleDateString(locale, "MMMM yyyy")
}

function formatTimeParts(date, use24h) {
  var h = date.getHours()
  var m = date.getMinutes()
  var s = date.getSeconds()
  if (use24h) {
    return {
      main: pad2(h) + ":" + pad2(m),
      seconds: ":" + pad2(s),
      ampm: ""
    }
  }
  var ap = h >= 12 ? "PM" : "AM"
  var h12 = h % 12
  if (h12 === 0) h12 = 12
  return {
    main: String(h12) + ":" + pad2(m),
    seconds: ":" + pad2(s),
    ampm: ap
  }
}

function barLabel(date, use24h, locale) {
  var parts = formatTimeParts(date, use24h)
  var dayPart = date.toLocaleDateString(locale, "ddd d MMM")
  var timeStr = parts.ampm ? (parts.main + " " + parts.ampm) : parts.main
  return dayPart + "  " + timeStr
}

function shortDate(date, locale) {
  return date.toLocaleDateString(locale, "dd/MM/yyyy")
}

function fullDate(date, locale) {
  return date.toLocaleDateString(locale, "dddd, d MMMM yyyy")
}
