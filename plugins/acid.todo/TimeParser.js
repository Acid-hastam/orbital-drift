.pragma library

var FA_DIGITS = {
  "۰": "0", "۱": "1", "۲": "2", "۳": "3", "۴": "4",
  "۵": "5", "۶": "6", "۷": "7", "۸": "8", "۹": "9",
  "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4",
  "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9"
}

function toLatinDigits(s) {
  return String(s || "").replace(/[۰-۹٠-٩]/g, function(ch) { return FA_DIGITS[ch] || ch })
}

// Accurate Jalali <-> Gregorian conversion (standard Jalaali algorithm)
function div(a, b) { return ~~(a / b) }
function mod(a, b) { return a - ~~(a / b) * b }

var BREAKS = [-61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635, 2060, 2097, 2192, 2262, 2324, 2394, 2456, 3178]

function jalCal(jy) {
  var bl = BREAKS.length, gy = jy + 621, leapJ = -14, jp = BREAKS[0], jm, jump, leap, leapG, march, n, i
  for (i = 1; i < bl; i++) {
    jm = BREAKS[i]; jump = jm - jp
    if (jy < jm) break
    leapJ = leapJ + div(jump, 33) * 8 + div(mod(jump, 33), 4)
    jp = jm
  }
  n = jy - jp
  leapJ = leapJ + div(n, 33) * 8 + div(mod(n, 33) + 3, 4)
  if (mod(jump, 33) === 4 && jump - n === 4) leapJ++
  leapG = div(gy, 4) - div((div(gy, 100) + 1) * 3, 4) - 150
  march = 20 + leapJ - leapG
  if (jump - n < 6) n = n - jump + div(jump + 4, 33) * 33
  leap = mod(mod(n + 1, 33) - 1, 4)
  if (leap === -1) leap = 4
  return { leap: leap, gy: gy, march: march }
}

function g2d(gy, gm, gd) {
  var d = div((gy + div(gm - 8, 6) + 100100) * 1461, 4)
        + div(153 * mod(gm + 9, 12) + 2, 5) + gd - 34840408
  return d - div(div(gy + 100100 + div(gm - 8, 6), 100) * 3, 4) + 752
}

function d2g(jdn) {
  var j = 4 * jdn + 139361631
  j = j + div(div(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908
  var i = div(mod(j, 1461), 4) * 5 + 308
  var gd = div(mod(i, 153), 5) + 1
  var gm = mod(div(i, 153), 12) + 1
  var gy = div(j, 1461) - 100100 + div(8 - gm, 6)
  return { gy: gy, gm: gm, gd: gd }
}

function j2d(jy, jm, jd) {
  var r = jalCal(jy)
  return g2d(r.gy, 3, r.march) + (jm - 1) * 31 - div(jm, 7) * (jm - 7) + jd - 1
}

function d2j(jdn) {
  var gy = d2g(jdn).gy
  var jy = gy - 621
  var r = jalCal(jy)
  var jdn1f = g2d(gy, 3, r.march)
  var k = jdn - jdn1f
  var jd, jm
  if (k >= 0) {
    if (k <= 185) { jm = 1 + div(k, 31); jd = mod(k, 31) + 1; return { jy: jy, jm: jm, jd: jd } }
    k -= 186
  } else {
    jy -= 1; k += 179
    if (r.leap === 1) k += 1
  }
  jm = 7 + div(k, 30); jd = mod(k, 30) + 1
  return { jy: jy, jm: jm, jd: jd }
}

function toJalali(date) {
  return d2j(g2d(date.getFullYear(), date.getMonth() + 1, date.getDate()))
}

function jalaliToDate(jy, jm, jd, hour, minute) {
  var g = d2g(j2d(jy, jm, jd))
  return new Date(g.gy, g.gm - 1, g.gd, hour || 0, minute || 0, 0, 0)
}

function jalaliMonthLength(jy, jm) {
  if (jm <= 6) return 31
  if (jm <= 11) return 30
  return jalCal(jy).leap === 0 ? 30 : 29
}

var J_MONTHS_EN = ["", "Far", "Ord", "Kho", "Tir", "Mor", "Sha", "Meh", "Aba", "Aza", "Dey", "Bah", "Esf"]
var J_MONTHS_FULL = ["", "Farvardin", "Ordibehesht", "Khordad", "Tir", "Mordad", "Shahrivar", "Mehr", "Aban", "Azar", "Dey", "Bahman", "Esfand"]
var J_MONTH_MAP = {
  "فروردین": 1, "farvardin": 1, "far": 1,
  "اردیبهشت": 2, "ordibehesht": 2, "ord": 2,
  "خرداد": 3, "khordad": 3, "kho": 3,
  "تیر": 4, "tir": 4,
  "مرداد": 5, "mordad": 5, "mor": 5,
  "شهریور": 6, "shahrivar": 6, "sha": 6,
  "مهر": 7, "mehr": 7, "meh": 7,
  "آبان": 8, "ابان": 8, "aban": 8, "aba": 8,
  "آذر": 9, "اذر": 9, "azar": 9, "aza": 9,
  "دی": 10, "dey": 10, "dai": 10,
  "بهمن": 11, "bahman": 11, "bah": 11,
  "اسفند": 12, "esfand": 12, "esf": 12
}

// JS getDay(): Sun=0, Mon=1, Tue=2, Wed=3, Thu=4, Fri=5, Sat=6
var WEEKDAY_MAP = {
  "شنبه": 6, "shanbe": 6, "sat": 6, "saturday": 6,
  "یکشنبه": 0, "يكشنبه": 0, "یک‌شنبه": 0, "yekshanbe": 0, "sun": 0, "sunday": 0,
  "دوشنبه": 1, "doshanbe": 1, "mon": 1, "monday": 1,
  "سهشنبه": 2, "سه‌شنبه": 2, "سه شنبه": 2, "seshanbe": 2, "tue": 2, "tuesday": 2,
  "چهارشنبه": 3, "chaharshanbe": 3, "wed": 3, "wednesday": 3,
  "پنجشنبه": 4, "پنج‌شنبه": 4, "پنج شنبه": 4, "panjshanbe": 4, "thu": 4, "thursday": 4,
  "جمعه": 5, "jome": 5, "jomeh": 5, "fri": 5, "friday": 5
}

function pad2(n) { return (n < 10 ? "0" : "") + n }

function formatBadge(dueMs, nowDate) {
  if (!dueMs || dueMs <= 0) return ""
  var d = new Date(dueMs)
  var now = nowDate || new Date()
  var tStr = pad2(d.getHours()) + ":" + pad2(d.getMinutes())
  var sameDay = d.getFullYear() === now.getFullYear() && d.getMonth() === now.getMonth() && d.getDate() === now.getDate()
  var tmr = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1)
  var isTmr = d.getFullYear() === tmr.getFullYear() && d.getMonth() === tmr.getMonth() && d.getDate() === tmr.getDate()
  if (sameDay) return tStr
  if (isTmr) return "Farda " + tStr
  var j = toJalali(d)
  return j.jd + " " + J_MONTHS_EN[j.jm] + " · " + tStr
}

function formatDateLong(date) {
  var j = toJalali(date)
  var gM = ["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"][date.getMonth()]
  return j.jd + " " + J_MONTHS_EN[j.jm] + " " + j.jy + "  (" + date.getDate() + " " + gM + ")"
}

// Parse natural Persian/Finglish/English time & date from a task string.
// Returns { dueAt: ms (0 if none), label: string, hasDate: bool, hasTime: bool }
function parseReminder(rawText, nowDate) {
  var now = nowDate || new Date()
  var s = toLatinDigits(String(rawText || "")).toLowerCase()
  s = s.replace(/\u200c/g, "") // strip ZWNJ for flexible Persian matching

  var hasDate = false
  var hasTime = false
  var targetDate = new Date(now.getFullYear(), now.getMonth(), now.getDate(), 9, 0, 0, 0)
  var hour = -1
  var minute = 0
  var ampm = ""

  // 1) Explicit AM/PM hints (Persian + English)
  if (/(صبح|\bam\b)/.test(s)) ampm = "am"
  else if (/(عصر|شب|بعدازظهر|\bpm\b)/.test(s)) ampm = "pm"

  // 2) Time matching:
  //    a) Explicit "ساعت / saat / at" + H(:|.)M or H
  var mKw = s.match(/(?:ساعت|saat|sat|\bat\b)\s*(\d{1,2})(?:\s*[:.]\s*(\d{1,2}))?/)
  if (mKw) {
    var h1 = parseInt(mKw[1], 10)
    var min1 = mKw[2] !== undefined ? parseInt(mKw[2], 10) : 0
    if (h1 >= 0 && h1 <= 23 && min1 >= 0 && min1 <= 59) {
      hour = h1; minute = min1; hasTime = true
    }
  }
  //    b) Bare clock format anywhere: 17:30, 5:40, 5.30 (avoid matching 3-part versions or big numbers)
  if (!hasTime) {
    var mBare = s.match(/(?:^|\s)(\d{1,2})([:.])(\d{2})(?:\s|$|[^\d.])/)
    if (mBare) {
      var h2 = parseInt(mBare[1], 10)
      var min2 = parseInt(mBare[3], 10)
      if (h2 >= 0 && h2 <= 23 && min2 >= 0 && min2 <= 59) {
        hour = h2; minute = min2; hasTime = true
      }
    }
  }
  //    c) "5pm" / "9am"
  if (!hasTime) {
    var mAp = s.match(/(?:^|\s)(\d{1,2})\s*(am|pm)(?:\s|$)/)
    if (mAp) {
      var h3 = parseInt(mAp[1], 10)
      if (h3 >= 1 && h3 <= 12) {
        hour = h3; minute = 0; ampm = mAp[2]; hasTime = true
      }
    }
  }

  // 3) Date matching:
  //    a) Relative Persian/Finglish/English words
  if (/(پس\s*فردا|pasfarda|day after tomorrow)/.test(s)) {
    targetDate.setDate(targetDate.getDate() + 2); hasDate = true
  } else if (/(فردا|farda|tomorrow)/.test(s)) {
    targetDate.setDate(targetDate.getDate() + 1); hasDate = true
  } else if (/(امروز|emrooz|today)/.test(s)) {
    hasDate = true
  }

  //    b) ISO date YYYY-MM-DD
  if (!hasDate) {
    var mIso = s.match(/(\d{4})-(\d{1,2})-(\d{1,2})/)
    if (mIso) {
      var iy = parseInt(mIso[1], 10), im = parseInt(mIso[2], 10), id = parseInt(mIso[3], 10)
      if (im >= 1 && im <= 12 && id >= 1 && id <= 31) {
        targetDate = new Date(iy, im - 1, id, 9, 0, 0, 0); hasDate = true
      }
    }
  }

  //    c) Jalali "10 دی" / "10 dey" / "12 bahman"
  if (!hasDate) {
    var mNames = Object.keys(J_MONTH_MAP).join("|")
    var reJ = new RegExp("(?:^|\\s)(\\d{1,2})\\s*(" + mNames + ")(?:\\s|$)")
    var mJ = s.match(reJ)
    if (mJ) {
      var jd = parseInt(mJ[1], 10)
      var jm = J_MONTH_MAP[mJ[2]]
      if (jd >= 1 && jd <= 31 && jm) {
        var curJ = toJalali(now)
        var jy = curJ.jy
        var cand = jalaliToDate(jy, jm, Math.min(jd, jalaliMonthLength(jy, jm)), 9, 0)
        // If that Jalali date already passed this year, assume next year.
        var today0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
        if (cand.getTime() < today0) cand = jalaliToDate(jy + 1, jm, Math.min(jd, jalaliMonthLength(jy + 1, jm)), 9, 0)
        targetDate = cand; hasDate = true
      }
    }
  }

  //    d) Weekday names (next occurrence)
  if (!hasDate) {
    var wdKeys = Object.keys(WEEKDAY_MAP)
    for (var i = 0; i < wdKeys.length; i++) {
      var wk = wdKeys[i]
      if (s.indexOf(wk) >= 0) {
        var targetWd = WEEKDAY_MAP[wk]
        var diff = (targetWd - now.getDay() + 7) % 7
        if (diff === 0 && !hasTime) diff = 7
        targetDate.setDate(targetDate.getDate() + diff)
        hasDate = true
        break
      }
    }
  }

  if (!hasDate && !hasTime) return { dueAt: 0, label: "", hasDate: false, hasTime: false }

  if (hasTime) {
    if (ampm === "pm" && hour < 12) hour += 12
    else if (ampm === "am" && hour === 12) hour = 0
    else if (!ampm && !hasDate && hour >= 1 && hour <= 11) {
      // Smart upcoming occurrence: e.g. at 16:12 "ساعت 5" means 17:00 today!
      var testToday = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour, minute, 0, 0)
      if (testToday.getTime() <= now.getTime()) {
        var testPm = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour + 12, minute, 0, 0)
        if (testPm.getTime() > now.getTime()) hour += 12
      }
    }
    targetDate.setHours(hour, minute, 0, 0)
    // If no explicit date and time already passed today, schedule for tomorrow.
    if (!hasDate && targetDate.getTime() <= now.getTime()) {
      targetDate.setDate(targetDate.getDate() + 1)
    }
  } else {
    // Date without explicit time -> default 09:00 AM
    targetDate.setHours(9, 0, 0, 0)
  }

  var ms = targetDate.getTime()
  return { dueAt: ms, label: formatBadge(ms, now), hasDate: hasDate, hasTime: hasTime }
}
