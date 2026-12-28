///|
/// State described by a rule.
#derive(Eq, Hash, Debug)
pub(all) enum RuleKind {
  Open
  Closed
  Unknown
}

///|
pub impl Show for RuleKind with fn output(self, logger) {
  logger.write_string(
    match self {
      Open => "open"
      Closed => "closed"
      Unknown => "unknown"
    },
  )
}

///|
/// How a rule combines with the ones written before it.
#derive(Eq, Hash, Debug)
pub(all) enum RuleOperator {
  /// `;`: on the days it matches, the rule replaces the previous ones.
  Normal
  /// `,`: the rule is added to the previous ones.
  Additional
  /// `||`: the rule is only used when the previous ones say nothing.
  Fallback
}

///|
/// A whole expression, for example `Mo-Fr 09:00-18:00; PH off`.
#derive(Eq, Debug)
pub(all) struct Expression {
  rules : Array[RuleSequence]
}

///|
/// One rule: some days, some times on these days, and the resulting state.
#derive(Eq, Debug)
pub(all) struct RuleSequence {
  days : DaySelector
  times : Array[TimeSpan]
  kind : RuleKind
  operator : RuleOperator
  comment : String
}

///|
/// Days on which a rule applies. A day must satisfy the four lists; an empty
/// list accepts every day, otherwise one matching element is enough.
#derive(Eq, Debug)
pub(all) struct DaySelector {
  years : Array[YearRange]
  monthdays : Array[MonthdayRange]
  weeks : Array[WeekRange]
  weekdays : Array[WeekdayRange]
}

///|
/// `2020`, `2020-2030`, `2020-2030/2`. Bounds are inclusive.
#derive(Eq, Debug)
pub(all) struct YearRange {
  start : Int32
  end : Int32
  step : Int32
}

///|
/// ISO weeks such as `week 01-53/2`. Bounds are inclusive.
#derive(Eq, Debug)
pub(all) struct WeekRange {
  start : Int32
  end : Int32
  step : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum MonthdayRange {
  /// `Jan-Mar` or `2024 Jan-Mar`; months are numbered from 1.
  Months(year~ : Int32?, start~ : Int32, end~ : Int32)
  /// `Dec 24-Jan 02`, `easter -2 days`, `Oct Su[-1]-Mar Su[-1]`...
  Dates(
    start~ : DateSpec,
    start_offset~ : DateOffset,
    end~ : DateSpec,
    end_offset~ : DateOffset,
  )
}

///|
/// A date that may depend on the year being evaluated.
#derive(Eq, Debug)
pub(all) enum DateSpec {
  /// `Dec 25`
  Fixed(year~ : Int32?, month~ : Int32, day~ : Int32)
  /// `Oct Su[-1]`: `nth` counts from the end of the month when negative.
  NthWeekday(year~ : Int32?, month~ : Int32, weekday~ : Weekday, nth~ : Int32)
  /// `easter`
  Easter(year~ : Int32?)
}

///|
fn DateSpec::year(self : DateSpec) -> Int32? {
  match self {
    Fixed(year~, ..) | NthWeekday(year~, ..) | Easter(year~) => year
  }
}

///|
/// Shift applied to a date: first `days`, then a move to a day of the week.
#derive(Eq, Debug)
pub(all) struct DateOffset {
  weekday : WeekdayShift
  days : Int32
}

///|
let no_offset : DateOffset = { weekday: Stay, days: 0, }

///|
#derive(Eq, Debug)
pub(all) enum WeekdayShift {
  Stay
  /// `+Su`: that day, or the first one after it.
  Next(Weekday)
  /// `-Su`: that day, or the last one before it.
  Previous(Weekday)
}

///|
#derive(Eq, Hash, Debug)
pub(all) enum HolidayKind {
  /// `PH`
  Public
  /// `SH`
  School
}

///|
#derive(Eq, Debug)
pub(all) enum WeekdayRange {
  /// `Mo-Fr`, `Su[1,-1] +1 day`. Bit `n` of `nth_from_start` (`nth_from_end`)
  /// is set when occurrence `n + 1` counted from the start (end) of the month
  /// is accepted. Both masks are full if no occurrence was specified.
  Days(
    start~ : Weekday,
    end~ : Weekday,
    offset~ : Int32,
    nth_from_start~ : Int32,
    nth_from_end~ : Int32,
  )
  /// `PH`, `SH`, `PH +1 day`
  Holiday(kind~ : HolidayKind, offset~ : Int32)
}

///|
/// Mask accepting the five possible occurrences of a weekday in a month.
const ALL_NTH : Int32 = 0b11111

///|
/// `10:00-18:00`, `sunset-02:00`, `10:00+`, `10:00-16:00/01:30`.
#derive(Eq, Debug)
pub(all) struct TimeSpan {
  start : Time
  end : Time
  /// The span ends with `+`: the closing time is not known precisely.
  open_end : Bool
  /// Minutes between two events, for `10:00-16:00/01:30`.
  repeats : Int32?
}

///|
#derive(Eq, Compare, Debug)
pub(all) enum Time {
  /// Minutes since midnight, up to 48:00 for spans ending on the next day.
  Clock(Int32)
  /// A sun event shifted by some minutes, such as `(sunset+01:00)`.
  Sun(event~ : SunEvent, offset~ : Int32)
}

///|
#derive(Eq, Compare, Hash, Debug)
pub(all) enum SunEvent {
  Dawn
  Sunrise
  Sunset
  Dusk
}

///|
/// Minutes in a day.
const DAY : Int32 = 1440

///|
let full_day : TimeSpan = {
  start: Clock(0),
  end: Clock(DAY),
  open_end: false,
  repeats: None,
}

///|
fn DaySelector::is_empty(self : DaySelector) -> Bool {
  self.years.is_empty() &&
  self.monthdays.is_empty() &&
  self.weeks.is_empty() &&
  self.weekdays.is_empty()
}

///|
/// Check if every day is accepted. `false` means "maybe".
fn DaySelector::is_every_day(self : DaySelector) -> Bool {
  self.years.is_empty() &&
  self.monthdays.is_empty() &&
  self.weeks.is_empty() &&
  (self.weekdays.is_empty() || self.weekdays.any(x => x.is_whole_week()))
}

///|
/// `Mo-Su` or an equivalent range such as `We-Tu`.
fn WeekdayRange::is_whole_week(self : WeekdayRange) -> Bool {
  self is Days(start~, end~, nth_from_start=ALL_NTH, ..) &&
  floor_mod(end.index() - start.index(), 7) == 6
}

///|
fn RuleSequence::is_full_day(self : RuleSequence) -> Bool {
  self.times.length() == 1 && self.times[0] == full_day
}

///|
fn RuleSequence::uses_sun(self : RuleSequence) -> Bool {
  self.times.any(span => span.start is Sun(_) || span.end is Sun(_))
}

///|
fn RuleSequence::same_state(self : RuleSequence, other : RuleSequence) -> Bool {
  self.kind == other.kind && self.comment == other.comment
}

///|
/// Check if the state trivially never changes. `false` means "maybe".
fn Expression::is_constant(self : Expression) -> Bool {
  if self.rules.all(rule => rule.kind == Closed && rule.comment == "") {
    return true
  }
  guard self.rules.last() is Some(last) else { return true }
  // Look for a rule that covers everything, only followed by rules that leave
  // the state as it is.
  for i = self.rules.length() - 1; i >= 0; i = i - 1 {
    let rule = self.rules[i]
    if !rule.is_full_day() || !rule.same_state(last) {
      return false
    }
    if rule.days.is_every_day() && rule.operator != Fallback {
      return true
    }
  }
  false
}
