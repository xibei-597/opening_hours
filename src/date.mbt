///|
/// Day of the week. The order starts on Monday, as in ISO 8601.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum Weekday {
  Mon
  Tue
  Wed
  Thu
  Fri
  Sat
  Sun
}

///|
/// Index of the day in the week, Monday being 0 and Sunday 6.
pub fn Weekday::index(self : Weekday) -> Int32 {
  match self {
    Mon => 0
    Tue => 1
    Wed => 2
    Thu => 3
    Fri => 4
    Sat => 5
    Sun => 6
  }
}

///|
/// Inverse of `index`; any integer is accepted and wrapped into a week.
pub fn Weekday::from_index(index : Int32) -> Weekday {
  match floor_mod(index, 7) {
    0 => Mon
    1 => Tue
    2 => Wed
    3 => Thu
    4 => Fri
    5 => Sat
    _ => Sun
  }
}

///|
pub impl Show for Weekday with fn output(self, logger) {
  logger.write_string(
    match self {
      Mon => "Mo"
      Tue => "Tu"
      Wed => "We"
      Thu => "Th"
      Fri => "Fr"
      Sat => "Sa"
      Sun => "Su"
    },
  )
}

///|
/// A calendar day in the proleptic Gregorian calendar, stored as the number of
/// days since 1970-01-01. Comparing and shifting days is integer arithmetic.
#derive(Eq, Compare, Hash, Debug)
struct Date {
  days : Int32
}

///|
fn floor_div(a : Int32, b : Int32) -> Int32 {
  let q = a / b
  if a % b != 0 && (a < 0) != (b < 0) {
    q - 1
  } else {
    q
  }
}

///|
fn floor_mod(a : Int32, b : Int32) -> Int32 {
  a - floor_div(a, b) * b
}

///|
fn is_leap_year(year : Int32) -> Bool {
  (floor_mod(year, 4) == 0 && floor_mod(year, 100) != 0) ||
  floor_mod(year, 400) == 0
}

///|
fn days_in_month(year : Int32, month : Int32) -> Int32 {
  match month {
    2 => if is_leap_year(year) { 29 } else { 28 }
    4 | 6 | 9 | 11 => 30
    _ => 31
  }
}

///|
/// Day number of a date that is already known to be valid.
///
/// Years are counted from March so that the leap day is the last day of the
/// year; 400-year eras then all have the same length (146097 days).
fn unchecked_ymd(year : Int32, month : Int32, day : Int32) -> Date {
  let y = if month <= 2 { year - 1 } else { year }
  let era = floor_div(y, 400)
  let year_of_era = y - era * 400
  let month_from_march = (month + 9) % 12
  let day_of_year = (153 * month_from_march + 2) / 5 + day - 1
  let day_of_era = year_of_era * 365 +
    year_of_era / 4 -
    year_of_era / 100 +
    day_of_year
  { days: era * 146097 + day_of_era - 719468, }
}

///|
/// Build a date, or return `None` when it does not exist (like February 30).
pub fn Date::from_ymd(year : Int32, month : Int32, day : Int32) -> Date? {
  if month < 1 || month > 12 || day < 1 || day > days_in_month(year, month) {
    None
  } else {
    Some(unchecked_ymd(year, month, day))
  }
}

///|
/// Split a date into `(year, month, day)`.
pub fn Date::ymd(self : Date) -> (Int32, Int32, Int32) {
  let z = self.days + 719468
  let era = floor_div(z, 146097)
  let day_of_era = z - era * 146097
  let year_of_era = (
      day_of_era - day_of_era / 1460 + day_of_era / 36524 - day_of_era / 146096
    ) /
    365
  let day_of_year = day_of_era -
    (365 * year_of_era + year_of_era / 4 - year_of_era / 100)
  let month_from_march = (5 * day_of_year + 2) / 153
  let day = day_of_year - (153 * month_from_march + 2) / 5 + 1
  let month = if month_from_march < 10 {
    month_from_march + 3
  } else {
    month_from_march - 9
  }
  let year = year_of_era + era * 400 + (if month <= 2 { 1 } else { 0 })
  (year, month, day)
}

///|
pub fn Date::year(self : Date) -> Int32 {
  self.ymd().0
}

///|
/// The date `days` later, or earlier when `days` is negative.
pub fn Date::add_days(self : Date, days : Int32) -> Date {
  { days: self.days + days, }
}

///|
pub fn Date::weekday(self : Date) -> Weekday {
  // 1970-01-01 was a Thursday.
  Weekday::from_index(self.days + 3)
}

///|
/// ISO 8601 week as `(week year, week number)`. The week year may differ from
/// the calendar year around January 1st.
pub fn Date::iso_week(self : Date) -> (Int32, Int32) {
  // The week belongs to the year that contains its Thursday.
  let thursday = self.add_days(3 - self.weekday().index())
  let year = thursday.year()
  let first = unchecked_ymd(year, 1, 1)
  (year, (thursday.days - first.days) / 7 + 1)
}

///|
/// Monday of an ISO week, or `None` if that year has no such week.
fn monday_of_iso_week(year : Int32, week : Int32) -> Date? {
  // January 4th is always in week 1.
  let jan4 = unchecked_ymd(year, 1, 4)
  let monday = jan4.add_days((week - 1) * 7 - jan4.weekday().index())
  if week >= 1 && monday.iso_week() == (year, week) {
    Some(monday)
  } else {
    None
  }
}

///|
/// Easter Sunday (anonymous Gregorian algorithm).
fn easter(year : Int32) -> Date {
  let a = year % 19
  let b = year / 100
  let c = year % 100
  let d = b / 4
  let e = b % 4
  let f = (b + 8) / 25
  let g = (b - f + 1) / 3
  let h = (19 * a + b - d - g + 15) % 30
  let i = c / 4
  let k = c % 4
  let l = (32 + 2 * e + 2 * i - h - k) % 7
  let m = (a + 11 * h + 22 * l) / 451
  let n = h + l - 7 * m + 114
  unchecked_ymd(year, n / 31, n % 31 + 1)
}

///|
fn pad(n : Int32, width : Int32) -> String {
  let digits = n.abs().to_string()
  let sign = if n < 0 { "-" } else { "" }
  sign + "0".repeat(@cmp.maximum(0, width - digits.length())) + digits
}

///|
pub impl Show for Date with fn output(self, logger) {
  let (y, m, d) = self.ymd()
  logger.write_string("\{pad(y, 4)}-\{pad(m, 2)}-\{pad(d, 2)}")
}

///|
/// Read exactly `len` ASCII digits starting at `at`.
fn digits_at(s : String, at : Int32, len : Int32) -> Int32? {
  if at < 0 || at + len > s.length() {
    return None
  }
  let mut value = 0
  for i in at..<(at + len) {
    let c = s[i].to_int()
    if c < '0'.to_int() || c > '9'.to_int() {
      return None
    }
    value = value * 10 + (c - '0'.to_int())
  }
  Some(value)
}

///|
/// Read a date written as `YYYY-MM-DD`.
pub fn Date::parse(s : String) -> Date? {
  guard s.length() == 10 && s[4] == '-' && s[7] == '-' else { return None }
  guard digits_at(s, 0, 4) is Some(y) &&
    digits_at(s, 5, 2) is Some(m) &&
    digits_at(s, 8, 2) is Some(d) else {
    return None
  }
  Date::from_ymd(y, m, d)
}

///|
/// A local date and time with minute precision. It carries no time zone: use
/// the wall clock of the place whose opening hours are evaluated.
#derive(Eq, Compare, Hash, Debug)
pub struct DateTime {
  date : Date
  /// Minutes since midnight, from 0 to 1439.
  minute : Int32
}

///|
/// Combine a date and a clock time. Return `None` outside of 00:00-23:59.
pub fn DateTime::new(date : Date, hour : Int32, minute : Int32) -> DateTime? {
  if hour < 0 || hour > 23 || minute < 0 || minute > 59 {
    None
  } else {
    Some({ date, minute: hour * 60 + minute, })
  }
}

///|
/// Combine a date with a number of minutes since its midnight. The number may
/// be negative or exceed a day, in which case the date is shifted.
fn datetime_at(date : Date, minute : Int32) -> DateTime {
  {
    date: date.add_days(floor_div(minute, 1440)),
    minute: floor_mod(minute, 1440),
  }
}

///|
/// The moment `minutes` later, or earlier when `minutes` is negative.
pub fn DateTime::add_minutes(self : DateTime, minutes : Int32) -> DateTime {
  datetime_at(self.date, self.minute + minutes)
}

///|
pub impl Show for DateTime with fn output(self, logger) {
  logger.write_string(
    "\{self.date} \{pad(self.minute / 60, 2)}:\{pad(self.minute % 60, 2)}",
  )
}

///|
/// Read a date and time written as `YYYY-MM-DD HH:MM`; `T` is accepted in
/// place of the space.
pub fn DateTime::parse(s : String) -> DateTime? {
  guard s.length() == 16 && (s[10] == ' ' || s[10] == 'T') && s[13] == ':' else {
    return None
  }
  guard Date::parse(s[:10].to_owned()) is Some(date) &&
    digits_at(s, 11, 2) is Some(h) &&
    digits_at(s, 14, 2) is Some(m) else {
    return None
  }
  DateTime::new(date, h, m)
}
