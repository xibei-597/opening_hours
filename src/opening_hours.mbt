///|
/// Opening hours that can be asked about: an expression and its context.
pub struct OpeningHours {
  expression : Expression
  priv context : Context
}

///|
/// State at a moment. `comment` is empty when the rule has none.
#derive(Eq, Debug)
pub struct State {
  kind : RuleKind
  comment : String
}

///|
pub impl Show for State with fn output(self, logger) {
  logger.write_string("\{self.kind}")
  if self.comment != "" {
    logger.write_string(" \"\{self.comment}\"")
  }
}

///|
/// A period during which the state does not change; `end` is excluded.
#derive(Eq, Debug)
pub struct Interval {
  start : DateTime
  end : DateTime
  state : State
}

///|
pub impl Show for Interval with fn output(self, logger) {
  logger.write_string("\{self.start} -> \{self.end} \{self.state}")
}

///|
/// Parse an expression and attach a context to it.
///
/// ```mbt check
/// test {
///   let shop = @opening_hours.OpeningHours::parse("Mo-Fr 09:00-18:00; We off")
///   let monday_evening = @opening_hours.DateTime::parse("2026-12-28 20:30").unwrap()
///   inspect(shop.is_open(monday_evening), content="false")
///   // Tuesday morning
///   debug_inspect(
///     shop.next_change(monday_evening).map(x => x.to_string()),
///     content="Some(\"2026-12-29 09:00\")",
///   )
/// }
/// ```
pub fn OpeningHours::parse(
  input : String,
  context~ : Context = Context::new(),
) -> OpeningHours raise ParseError {
  { expression: Expression::parse(input), context, }
}

///|
/// Use an expression that is already parsed.
pub fn OpeningHours::new(
  expression : Expression,
  context~ : Context = Context::new(),
) -> OpeningHours {
  { expression, context, }
}

///|
pub impl Show for OpeningHours with fn output(self, logger) {
  logger.write_string("\{self.expression}")
}

///|
/// States of a whole day, from 00:00 to 24:00, without holes.
///
/// Dates outside of the years 1900 to 9999 are always closed.
pub fn OpeningHours::schedule_at(
  self : OpeningHours,
  date : Date,
) -> Array[TimeRange] {
  if date < first_date || date >= end_date {
    return Schedule::{ ranges: [], }.fill()
  }
  // `None` as long as no rule applied.
  let mut current : Schedule? = None
  for rule in self.expression.rules {
    let applies_today = rule.days.matches(date, self.context)
    let schedule = rule.schedule_at(date, self.context)
    current = match (rule.operator, rule.kind) {
      // Fill the hours left closed by the previous rules, and only those.
      (Fallback, _) =>
        match (current, schedule) {
          (Some(previous), Some(schedule)) =>
            Some(schedule.overwrite(previous.without_plain_closed()))
          (None, other) | (other, None) => other
        }
      // Closing some hours does not affect the rest of the day.
      (Additional, _) | (Normal, Closed) =>
        match (current, schedule) {
          (Some(previous), Some(schedule)) => Some(previous.overwrite(schedule))
          (None, other) | (other, None) => other
        }
      (Normal, _) =>
        if applies_today {
          schedule
        } else {
          // Only the end of a span of the previous day can be here: it belongs
          // to that day, so it does not cancel the rules that match this one.
          match (current, schedule) {
            (Some(previous), Some(schedule)) =>
              Some(previous.overwrite(schedule))
            (None, other) | (other, None) => other
          }
        }
    }
  }
  match current {
    Some(schedule) => schedule.fill()
    None => Schedule::{ ranges: [], }.fill()
  }
}

///|
/// A later day before which every day has the same schedule as `date`.
fn OpeningHours::next_different_day(self : OpeningHours, date : Date) -> Date {
  if date < first_date {
    return first_date
  }
  if self.expression.is_constant() {
    return end_date
  }
  let ctx = self.context
  earliest(
    self.expression.rules
    .iter()
    .map(rule => {
      let today = rule.days.matches(date, ctx)
      // The hours after midnight come from the day before. As long as both days
      // are alike, only the sun can make a difference.
      let same_every_day = rule.is_full_day() ||
        (
          today == rule.days.matches(date.add_days(-1), ctx) &&
          !(today && rule.uses_sun())
        )
      if same_every_day {
        rule.days.next_change(date, ctx)
      } else {
        date.tomorrow()
      }
    }),
  )
}

///|
/// End of the state found at `range` on `date`, but not after `limit`.
fn OpeningHours::end_of_state(
  self : OpeningHours,
  date : Date,
  range : TimeRange,
  limit : Date,
) -> DateTime {
  if range.end < DAY {
    return datetime_at(date, range.end)
  }
  if date >= end_date {
    return datetime_at(limit, 0)
  }
  // Once a whole period went by without a change, there will never be one.
  let horizon = self.expression.horizon(date, self.context)
  // When the state began during this day, the next one may not start with it
  // even if both have the same schedule.
  let mut date = if range.start > 0 {
    date.tomorrow()
  } else {
    self.next_different_day(date)
  }
  while date < limit && date < horizon {
    let first = self.schedule_at(date)[0]
    if !first.same_state(range) {
      return datetime_at(date, 0)
    }
    if first.end < DAY {
      return datetime_at(date, first.end)
    }
    if date >= end_date {
      break
    }
    date = self.next_different_day(date)
  }
  datetime_at(limit, 0)
}

///|
fn OpeningHours::range_at(self : OpeningHours, at : DateTime) -> TimeRange {
  let ranges = self.schedule_at(at.date)
  for range in ranges {
    if at.minute < range.end {
      return range
    }
  }
  ranges[ranges.length() - 1]
}

///|
/// State at a given moment.
pub fn OpeningHours::state(self : OpeningHours, at : DateTime) -> State {
  let range = self.range_at(at)
  { kind: range.kind, comment: range.comment, }
}

///|
pub fn OpeningHours::is_open(self : OpeningHours, at : DateTime) -> Bool {
  self.state(at).kind == Open
}

///|
pub fn OpeningHours::is_closed(self : OpeningHours, at : DateTime) -> Bool {
  self.state(at).kind == Closed
}

///|
/// The rules do not tell for sure, as in `Mo-Fr unknown "call us"`.
pub fn OpeningHours::is_unknown(self : OpeningHours, at : DateTime) -> Bool {
  self.state(at).kind == Unknown
}

///|
/// Next moment when the state or its comment changes. `None` if that never
/// happens before the year 10000.
pub fn OpeningHours::next_change(
  self : OpeningHours,
  after : DateTime,
) -> DateTime? {
  if after.date >= end_date {
    return None
  }
  let end = self.end_of_state(after.date, self.range_at(after), end_date)
  if end.date < end_date {
    Some(end)
  } else {
    None
  }
}

///|
/// Consecutive states between two moments, computed on demand. The first and
/// last intervals are cut to fit in `from..to`.
pub fn OpeningHours::intervals(
  self : OpeningHours,
  from : DateTime,
  to : DateTime,
) -> Iter[Interval] {
  let mut at = from
  Iter(() => {
    if at >= to {
      return None
    }
    let range = self.range_at(at)
    let end = self.end_of_state(at.date, range, to.date.tomorrow())
    let end = if end > to { to } else { end }
    let start = at
    at = end
    Some({ start, end, state: { kind: range.kind, comment: range.comment, }, })
  })
}
