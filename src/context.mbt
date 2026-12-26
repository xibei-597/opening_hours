///|
/// A set of days, used for public and school holidays.
#derive(Eq, Debug)
struct HolidayCalendar {
  /// Sorted, without duplicates.
  days : Array[Date]
}

///|
/// Dates may be given in any order.
pub fn HolidayCalendar::from_dates(dates : ArrayView[Date]) -> HolidayCalendar {
  let days = dates.to_owned()
  days.sort()
  days.dedup()
  { days, }
}

///|
/// Read one `YYYY-MM-DD` date per line. Empty lines are skipped, and so is
/// everything after a `#`. The error is the number of the first bad line.
pub fn HolidayCalendar::parse(text : String) -> Result[HolidayCalendar, Int32] {
  let dates = []
  let mut number = 0
  for line in text.split("\n") {
    number += 1
    let line = match line.find("#") {
      Some(at) => line[:at].trim()
      None => line.trim()
    }
    if !line.is_empty() {
      match Date::parse(line.to_owned()) {
        Some(date) => dates.push(date)
        None => return Err(number)
      }
    }
  }
  Ok(HolidayCalendar::from_dates(dates))
}

///|
/// Index of the first day that is `date` or later.
fn HolidayCalendar::lower_bound(self : HolidayCalendar, date : Date) -> Int32 {
  let mut low = 0
  let mut high = self.days.length()
  while low < high {
    let middle = (low + high) / 2
    if self.days[middle] < date {
      low = middle + 1
    } else {
      high = middle
    }
  }
  low
}

///|
pub fn HolidayCalendar::contains(self : HolidayCalendar, date : Date) -> Bool {
  let at = self.lower_bound(date)
  at < self.days.length() && self.days[at] == date
}

///|
fn HolidayCalendar::first_after(self : HolidayCalendar, date : Date) -> Date? {
  self.days.get(self.lower_bound(date.add_days(1)))
}

///|
fn HolidayCalendar::last(self : HolidayCalendar) -> Date? {
  self.days.last()
}

///|
/// What an expression does not say by itself: when holidays are, and when the
/// sun rises and sets.
struct Context {
  public_holidays : HolidayCalendar
  school_holidays : HolidayCalendar
  sun : (Date, SunEvent) -> Int32?
}

///|
/// Create a context. Without holidays, `PH` and `SH` never match.
///
/// `sun` gives the local time of an event in minutes since midnight, or `None`
/// if it does not happen on that day. See `sun_at` to compute it from a
/// position. By default the sun has the same agenda every day: dawn at 06:00,
/// sunrise at 07:00, sunset at 19:00 and dusk at 20:00.
pub fn Context::new(
  public_holidays~ : HolidayCalendar = HolidayCalendar::from_dates([]),
  school_holidays~ : HolidayCalendar = HolidayCalendar::from_dates([]),
  sun~ : (Date, SunEvent) -> Int32? = default_sun,
) -> Context {
  { public_holidays, school_holidays, sun, }
}

///|
fn default_sun(_date : Date, event : SunEvent) -> Int32? {
  match event {
    Dawn => Some(6 * 60)
    Sunrise => Some(7 * 60)
    Sunset => Some(19 * 60)
    Dusk => Some(20 * 60)
  }
}

///|
fn Context::holidays(self : Context, kind : HolidayKind) -> HolidayCalendar {
  match kind {
    Public => self.public_holidays
    School => self.school_holidays
  }
}
