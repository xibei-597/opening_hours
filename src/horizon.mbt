// The Gregorian calendar repeats itself every 400 years, weekdays included. This
// gives a bound to the search of a change which may not exist: for instance
// "02:00-00:30, 08:00-05:59" is always open but none of its rules says so.

///|
/// Days in 400 years, a multiple of 7.
const CALENDAR_CYCLE : Int32 = 146097

///|
/// If the state is the same from `date` until the horizon, then it is the same
/// forever.
///
/// This holds for sun events as long as they come back every year, whatever
/// small drift they have over centuries.
fn Expression::horizon(self : Expression, date : Date, ctx : Context) -> Date {
  // From this day on, the only thing that matters is the position in a cycle.
  let mut settled = if date < first_date { first_date } else { date }
  let mut cycle = 7
  let settle = (day : Date) => if day > settled { settled = day }
  let settle_year = (year : Int32) => {
    settle(if year < 9999 { unchecked_ymd(year + 1, 1, 1) } else { end_date })
  }
  for rule in self.rules {
    for years in rule.days.years {
      if years.end < 9999 || years.step > 1 {
        settle_year(years.end)
      } else {
        settle_year(years.start)
      }
    }
    for monthdays in rule.days.monthdays {
      cycle = CALENDAR_CYCLE
      match monthdays {
        Months(year~, ..) => if year is Some(year) { settle_year(year) }
        Dates(start~, start_offset~, end~, end_offset~) => {
          // Easter only comes back at the same dates after millions of years.
          if start is Easter(_) || end is Easter(_) {
            return end_date
          }
          for item in [(start, start_offset), (end, end_offset)] {
            let (spec, offset) = item
            // 9999 stands for ranges without an end.
            if spec.year() is Some(year) && year < 9999 {
              // The other bound may be in the next year.
              settle_year(year + 2 + offset.days.abs() / 365)
            }
          }
        }
      }
    }
    if !rule.days.weeks.is_empty() {
      cycle = CALENDAR_CYCLE
    }
    for weekdays in rule.days.weekdays {
      match weekdays {
        Days(nth_from_start~, ..) =>
          if nth_from_start != ALL_NTH {
            cycle = CALENDAR_CYCLE
          }
        Holiday(kind~, offset~) =>
          if ctx.holidays(kind).last() is Some(last) {
            settle(last.add_days(offset + 1))
          }
      }
    }
    if rule.times.any(span => span.start is Sun(_) || span.end is Sun(_)) {
      cycle = CALENDAR_CYCLE
    }
  }
  // Hours after midnight depend on the day before.
  settled.add_days(cycle + 2)
}
