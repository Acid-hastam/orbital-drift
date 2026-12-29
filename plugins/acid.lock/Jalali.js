.pragma library

var SHAMSI_WEEKDAYS = [
  "Yekshanbe", "Doshanbe", "Seshanbe", "Chaharshanbe",
  "Panjshanbe", "Jome", "Shanbe"
]

var SHAMSI_MONTHS = [
  "Farvardin", "Ordibehesht", "Khordad", "Tir", "Mordad", "Shahrivar",
  "Mehr", "Aban", "Azar", "Dey", "Bahman", "Esfand"
]

var JALALI_BREAKS = [
  -61, 9, 38, 199, 426, 686, 756, 818, 1111, 1181, 1210, 1635,
  2060, 2097, 2192, 2262, 2324, 2394, 2456, 3178
]

function jalaliDiv(a, b) {
  var q = a / b
  return q < 0 ? Math.ceil(q) : Math.floor(q)
}

function jalaliMod(a, b) {
  return a - jalaliDiv(a, b) * b
}

function g2d(gy, gm1, gd) {
  var d = jalaliDiv((gy + jalaliDiv(gm1 - 8, 6) + 100100) * 1461, 4)
    + jalaliDiv(153 * jalaliMod(gm1 + 9, 12) + 2, 5)
    + gd - 34840408
  return d - jalaliDiv(jalaliDiv(gy + 100100 + jalaliDiv(gm1 - 8, 6), 100) * 3, 4) + 752
}

function d2g(jdn) {
  var j = 4 * jdn + 139361631
  j = j + jalaliDiv(jalaliDiv(4 * jdn + 183187720, 146097) * 3, 4) * 4 - 3908
  var i = jalaliDiv(jalaliMod(j, 1461), 4) * 5 + 308
  var gd = jalaliDiv(jalaliMod(i, 153), 5) + 1
  var gm = jalaliMod(jalaliDiv(i, 153), 12) + 1
  var gy = jalaliDiv(j, 1461) - 100100 + jalaliDiv(8 - gm, 6)
  return { gy: gy, gm: gm, gd: gd }
}

function jalaliBreakInfo(jy) {
  var bl = JALALI_BREAKS.length
  var gy = jy + 621
  var leapJ = -14
  var jp = JALALI_BREAKS[0]
  var jm = 0
  var jump = 0
  var n = 0

  for (var i = 1; i < bl; i++) {
    jm = JALALI_BREAKS[i]
    jump = jm - jp
    if (jy < jm) break
    leapJ = leapJ + jalaliDiv(jump, 33) * 8 + jalaliDiv(jalaliMod(jump, 33), 4)
    jp = jm
  }
  n = jy - jp
  leapJ = leapJ + jalaliDiv(n, 33) * 8 + jalaliDiv(jalaliMod(n, 33) + 3, 4)
  if (jalaliMod(jump, 33) === 4 && jump - n === 4) leapJ += 1

  var leapG = jalaliDiv(gy, 4) - jalaliDiv((jalaliDiv(gy, 100) + 1) * 3, 4) - 150
  var march = 20 + leapJ - leapG
  if (jump - n < 6) n = n - jump + jalaliDiv(jump + 4, 33) * 33
  var leap = jalaliMod(jalaliMod(n + 1, 33) - 1, 4)
  if (leap === -1) leap = 4
  return { leap: leap, gy: gy, march: march }
}

function toJalali(dateObj) {
  var gy = dateObj.getFullYear()
  var gm1 = dateObj.getMonth() + 1
  var gd = dateObj.getDate()
  var jdn = g2d(gy, gm1, gd)
  var dgy = d2g(jdn).gy
  var jy = dgy - 621
  var r = jalaliBreakInfo(jy)
  var k = jdn - g2d(dgy, 3, r.march)
  var jm = 0
  var jd = 0

  if (k >= 0) {
    if (k <= 185) {
      return { year: jy, month: 1 + jalaliDiv(k, 31), day: jalaliMod(k, 31) + 1 }
    }
    k -= 186
  } else {
    jy -= 1
    k += 179
    if (r.leap === 1) k += 1
  }
  jm = 7 + jalaliDiv(k, 30)
  jd = jalaliMod(k, 30) + 1
  return { year: jy, month: jm, day: jd }
}

function formatFinglish(dateObj) {
  var j = toJalali(dateObj)
  var wd = SHAMSI_WEEKDAYS[dateObj.getDay()] || ""
  var mo = SHAMSI_MONTHS[j.month - 1] || ""
  return wd + " · " + j.day + " " + mo + " " + j.year
}
