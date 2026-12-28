// Each selector answers two questions about a date:
//
// - `matches`: does the rule apply on that day?
// - `next_change`: before which later day is the answer certainly the same?
//   It must never be too late, but may be too early. "Tomorrow" is always
//   correct, larger jumps avoid evaluating thousands of identical days.

///|
/// First day that can be evaluated.
let first_date : Date = unchecked_ymd(1900, 1, 1)

///|
/// First day that cannot be evaluated anymore.
let end_date : Date = unchecked_ymd(10000, 1, 1)

///|
fn Date::tomorrow(self : Date) -> Date {
  self.add_days(1)
}

///|
fn earliest(dates : Iter[Date]) -> Date {
  dates.fold(init=end_date, (a, b) => if b < a { b } else { a })
}

///|
fn DaySelector::matches(self : DaySelector, date : Date, ctx : Context) -> Bool {
  (self.years.is_empty() || self.years.any(x => x.matches(date))) &&
  (self.monthdays.is_empty() || self.monthdays.any(x => x.matches(date))) &&
  (self.weeks.is_empty() || self.weeks.any(x => x.matches(date))) &&
  (self.weekdays.is_empty() || self.weekdays.any(x => x.matches(date, ctx)))
}

///|
fn DaySelector::next_change(
  self : DaySelector,
  date : Date,
  ctx : Context,
) -> Date {
  // As long as one of the four lists rejects the date for a while, the others
  // do not matter.
  let mut next = end_date
  let mut rejected_until : Date? = None
  let consider = (is_empty : Bool, matches : Bool, change : () -> Date) => {
    if !is_empty {
      let change = change()
      if !matches && rejected_until.map_or(true, until => until < change) {
        rejected_until = Some(change)
      }
      if change < next {
        next = change
      }
    }
  }
  consider(self.years.is_empty(), self.years.any(x => x.matches(date)), () => {
    earliest(self.years.iter().map(x => x.next_change(date)))
  })
  consider(
    self.monthdays.is_empty(),
    self.monthdays.any(x => x.matches(date)),
    () => earliest(self.monthdays.iter().map(x => x.next_change(date))),
  )
  consider(self.weeks.is_empty(), self.weeks.any(x => x.matches(date)), () => {
    earliest(self.weeks.iter().map(x => x.next_change(date)))
  })
  consider(
    self.weekdays.is_empty(),
    self.weekdays.any(x => x.matches(date, ctx)),
    () => earliest(self.weekdays.iter().map(x => x.next_change(date, ctx))),
  )
  rejected_until.unwrap_or(next)
}

///|
fn YearRange::matches(self : YearRange, date : Date) -> Bool {
  let year = date.year()
  year >= self.start && year <= self.end && (year - self.start) % self.step == 0
}

///|
fn YearRange::next_change(self : YearRange, date : Date) -> Date {
  let year = date.year()
  let next = if year > self.end {
    return end_date
  } else if year < self.start {
    self.start
  } else if self.step == 1 {
    self.end + 1
  } else if (year - self.start) % self.step == 0 {
    year + 1
  } else {
    year + self.step - (year - self.start) % self.step
  }
  unchecked_ymd(next, 1, 1)
}

///|
fn WeekRange::matches(self : WeekRange, date : Date) -> Bool {
  let (_, week) = date.iso_week()
  week >= self.start && week <= self.end && (week - self.start) % self.step == 0
}

///|
fn WeekRange::next_change(self : WeekRange, date : Date) -> Date {
  let monday = date.add_days(-date.weekday().index())
  if self.matches(date) {
    if self.step != 1 {
      return monday.add_days(7)
    }
    // Week 53 does not always exist: stay on the safe side by stopping at the
    // end of the year.
    let (year, week) = date.iso_week()
    let last = monday.add_days((self.end - week) * 7)
    return if last.iso_week() == (year, self.end) {
      last.add_days(7)
    } else {
      unchecked_monday(year + 1)
    }
  }
  let (year, week) = date.iso_week()
  if week < self.start {
    match monday_of_iso_week(year, self.start) {
      Some(start) => start
      None => unchecked_monday(year + 1)
    }
  } else if week > self.end {
    unchecked_monday(year + 1).add_days((self.start - 1) * 7)
  } else {
    monday.add_days(7)
  }
}

///|
/// Monday of the first ISO week of a year.
fn unchecked_monday(year : Int32) -> Date {
  let jan4 = unchecked_ymd(year, 1, 4)
  jan4.add_days(-jan4.weekday().index())
}

///|
fn WeekdayRange::matches(
  self : WeekdayRange,
  date : Date,
  ctx : Context,
) -> Bool {
  match self {
    Holiday(kind~, offset~) =>
      ctx.holidays(kind).contains(date.add_days(-offset))
    Days(start~, end~, offset~, nth_from_start~, nth_from_end~) => {
      let date = date.add_days(-offset)
      let since_start = floor_mod(date.weekday().index() - start.index(), 7)
      let length = floor_mod(end.index() - start.index(), 7)
      if since_start > length {
        return false
      }
      let (year, month, day) = date.ymd()
      has_nth(nth_from_start, (day - 1) / 7 + 1) ||
      has_nth(nth_from_end, (days_in_month(year, month) - day) / 7 + 1)
    }
  }
}

///|
fn WeekdayRange::next_change(
  self : WeekdayRange,
  date : Date,
  ctx : Context,
) -> Date {
  match self {
    Holiday(kind~, offset~) => {
      let calendar = ctx.holidays(kind)
      let shifted = date.add_days(-offset)
      if calendar.contains(shifted) {
        date.tomorrow()
      } else {
        match calendar.first_after(shifted) {
          Some(next) => next.add_days(offset)
          None => end_date
        }
      }
    }
    Days(start~, end~, offset~, nth_from_start~, ..) => {
      if self.is_whole_week() {
        return end_date
      }
      let weekday = date.add_days(-offset).weekday().index()
      let after_start = floor_mod(weekday - start.index(), 7)
      let length = floor_mod(end.index() - start.index(), 7) + 1
      if after_start >= length {
        // Until the range starts again.
        date.add_days(7 - after_start)
      } else if nth_from_start == ALL_NTH {
        date.add_days(length - after_start)
      } else {
        // The occurrence in the month may be different for each day.
        date.tomorrow()
      }
    }
  }
}

// Dates

///|
/// A closed range of days.
priv struct DateInterval {
  start : Date
  end : Date
}

///|
fn DateInterval::contains(self : DateInterval, date : Date) -> Bool {
  self.start <= date && date <= self.end
}

///|
fn MonthdayRange::matches(self : MonthdayRange, date : Date) -> Bool {
  self.intervals_around(date.year()).any(i => i.contains(date))
}

///|
fn MonthdayRange::next_change(self : MonthdayRange, date : Date) -> Date {
  let intervals = self.intervals_around(date.year())
  if intervals.iter().find_first(i => i.contains(date)) is Some(current) {
    return current.end.tomorrow()
  }
  let later = intervals.iter().filter(i => i.start > date).map(i => i.start)
  let next = earliest(later)
  // Without a year, ranges of the following years have not been looked at.
  if self.is_yearly() {
    earliest([next, unchecked_ymd(date.year() + 1, 1, 1)].iter())
  } else {
    next
  }
}

///|
fn MonthdayRange::is_yearly(self : MonthdayRange) -> Bool {
  match self {
    Months(year~, ..) => year is None
    Dates(start~, end~, ..) => start.year() is None && end.year() is None
  }
}

///|
/// Intervals described by the range. When it comes back every year, only those
/// that may overlap the given year are returned.
fn MonthdayRange::intervals_around(
  self : MonthdayRange,
  around : Int32,
) -> Array[DateInterval] {
  match self {
    Months(year~, start~, end~) => {
      let shift = if end < start { 1 } else { 0 }
      let years = match year {
        Some(year) => [year]
        None => [around - 1, around]
      }
      years.map(year => {
        start: unchecked_ymd(year, start, 1),
        end: unchecked_ymd(year + shift, end, days_in_month(year + shift, end)),
      })
    }
    Dates(start~, start_offset~, end~, end_offset~) => {
      if start == end && start_offset == end_offset {
        // A single day, which may not exist every year.
        let reach = start_offset.reach()
        let years = match start.year() {
          Some(year) => [year]
          None => years_between(around - reach, around + reach)
        }
        return years.filter_map(year => {
          match start.on_year(year, Exact) {
            Some(date) => {
              let date = start_offset.apply(date)
              Some({ start: date, end: date, })
            }
            None => None
          }
        })
      }
      let start_on = (year : Int32) => {
        start.on_year(year, After).map(date => start_offset.apply(date))
      }
      let end_on = (year : Int32) => {
        end.on_year(year, Before).map(date => end_offset.apply(date))
      }
      // The range goes from a start to the first end that is not before it.
      let ending_after = (from : Date, years : Array[Int32]) => {
        for year in years {
          if end_on(year) is Some(date) && date >= from {
            return Some({ start: from, end: date, })
          }
        }
        None
      }
      match (start.year(), end.year()) {
        (Some(start_year), end_year) => {
          let years = match end_year {
            Some(year) => [year]
            None => [start_year, start_year + 1]
          }
          match start_on(start_year) {
            Some(from) => ending_after(from, years).map_or([], i => [i])
            None => []
          }
        }
        (None, Some(end_year)) => {
          for year in [end_year, end_year - 1] {
            if start_on(year) is Some(from) &&
              ending_after(from, [end_year]) is Some(interval) {
              return [interval]
            }
          }
          []
        }
        (None, None) => {
          let reach = @cmp.maximum(start_offset.reach(), end_offset.reach())
          years_between(around - reach, around + reach).filter_map(year => {
            match start_on(year) {
              Some(from) =>
                ending_after(
                  from,
                  years_between(year - reach, year + reach + 1),
                )
              None => None
            }
          })
        }
      }
    }
  }
}

///|
fn years_between(first : Int32, last : Int32) -> Array[Int32] {
  Array::makei(last - first + 1, i => first + i)
}

///|
/// How to replace a day that does not exist, like February 30.
priv enum Rounding {
  /// Last day before it.
  Before
  /// First day after it.
  After
  /// Do not replace it.
  Exact
}

///|
fn DateSpec::on_year(
  self : DateSpec,
  year : Int32,
  rounding : Rounding,
) -> Date? {
  match self {
    Easter(..) => Some(easter(year))
    Fixed(month~, day~, ..) => {
      let last = days_in_month(year, month)
      if day <= last {
        Some(unchecked_ymd(year, month, day))
      } else {
        match rounding {
          Before => Some(unchecked_ymd(year, month, last))
          After => Some(unchecked_ymd(year, month, last).tomorrow())
          Exact => None
        }
      }
    }
    NthWeekday(month~, weekday~, nth~, ..) => {
      let last = days_in_month(year, month)
      let day = if nth > 0 {
        let first = unchecked_ymd(year, month, 1).weekday()
        1 + floor_mod(weekday.index() - first.index(), 7) + (nth - 1) * 7
      } else {
        let final_ = unchecked_ymd(year, month, last).weekday()
        last - floor_mod(final_.index() - weekday.index(), 7) + (nth + 1) * 7
      }
      Date::from_ymd(year, month, day)
    }
  }
}

///|
fn DateOffset::apply(self : DateOffset, date : Date) -> Date {
  let date = date.add_days(self.days)
  let today = date.weekday().index()
  match self.weekday {
    Stay => date
    Next(weekday) => date.add_days(floor_mod(weekday.index() - today, 7))
    Previous(weekday) => date.add_days(-floor_mod(today - weekday.index(), 7))
  }
}

///|
/// In how many years around a given one should dates be looked for, knowing
/// that the offset may move them across new year.
fn DateOffset::reach(self : DateOffset) -> Int32 {
  1 + (self.days.abs() + 6) / 365
}
