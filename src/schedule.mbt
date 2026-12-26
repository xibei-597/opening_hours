///|
/// A part of a day during which the state does not change.
#derive(Eq, Debug)
pub struct TimeRange {
  /// Minutes since midnight.
  start : Int32
  /// Minutes since midnight, excluded; 1440 is the end of the day.
  end : Int32
  kind : RuleKind
  comment : String
}

///|
fn TimeRange::same_state(self : TimeRange, other : TimeRange) -> Bool {
  self.kind == other.kind && self.comment == other.comment
}

///|
fn TimeRange::is_plain_closed(self : TimeRange) -> Bool {
  self.kind == Closed && self.comment == ""
}

///|
pub impl Show for TimeRange with fn output(self, logger) {
  logger.write_string("\{clock(self.start)}-\{clock(self.end)} \{self.kind}")
  if self.comment != "" {
    logger.write_string(" \"\{self.comment}\"")
  }
}

///|
/// Sorted ranges that do not overlap. What they do not cover is closed.
priv struct Schedule {
  ranges : Array[TimeRange]
}

///|
/// Only made of closed ranges without a comment.
fn Schedule::says_nothing(self : Schedule) -> Bool {
  self.ranges.all(range => range.is_plain_closed())
}

///|
fn Schedule::without_plain_closed(self : Schedule) -> Schedule {
  { ranges: self.ranges.filter(range => !range.is_plain_closed()), }
}

///|
/// Write ranges over the existing ones.
fn Schedule::overwrite(self : Schedule, other : Schedule) -> Schedule {
  let mut ranges = self.ranges
  for added in other.ranges {
    let result = []
    for range in ranges {
      if range.start < added.start {
        result.push({ ..range, end: @cmp.minimum(range.end, added.start), })
      }
    }
    result.push(added)
    for range in ranges {
      if range.end > added.end {
        result.push({ ..range, start: @cmp.maximum(range.start, added.end), })
      }
    }
    ranges = result
  }
  { ranges, }
}

///|
/// Cover the whole day: holes are filled with closed ranges and consecutive
/// ranges in the same state are merged.
fn Schedule::fill(self : Schedule) -> Array[TimeRange] {
  let result : Array[TimeRange] = []
  let push = (range : TimeRange) => {
    if range.start < range.end {
      match result.last() {
        Some(last) if last.same_state(range) =>
          result[result.length() - 1] = { ..last, end: range.end, }
        _ => result.push(range)
      }
    }
  }
  let mut at = 0
  for range in self.ranges {
    push({ start: at, end: range.start, kind: Closed, comment: "", })
    push(range)
    at = range.end
  }
  push({ start: at, end: DAY, kind: Closed, comment: "", })
  result
}

///|
/// Times covered by the selector as seen from the day it is attached to: they
/// may go up to 48:00, that is the end of the next day.
fn TimeSpan::on_date(
  self : TimeSpan,
  date : Date,
  ctx : Context,
) -> (Int32, Int32)? {
  let start = self.start.on_date(date, ctx)
  let end = self.end.on_date(date, ctx)
  // Near the poles the sun may stay up or down all day. Without a location in
  // the context we only know the season, assuming the northern hemisphere.
  let (_, month, day) = date.ymd()
  let is_summer = (month, day) >= (3, 20) && (month, day) < (9, 22)
  let (start, end) = match (start, end) {
    (Some(start), Some(end)) => (start, end)
    (None, Some(end)) =>
      if self.start.is_morning_event() == is_summer {
        (0, end)
      } else {
        return None
      }
    (Some(start), None) =>
      if self.end.is_morning_event() == is_summer {
        return None
      } else {
        (start, DAY)
      }
    (None, None) =>
      if (self.start <= self.end) == is_summer {
        (0, DAY)
      } else {
        return None
      }
  }
  // Spans ending before they start go past midnight.
  if start < end {
    Some((start, end))
  } else {
    Some((start, @cmp.minimum(end + DAY, 2 * DAY)))
  }
}

///|
fn Time::on_date(self : Time, date : Date, ctx : Context) -> Int32? {
  match self {
    Clock(minutes) => Some(minutes)
    Sun(event~, offset~) =>
      match (ctx.sun)(date, event) {
        Some(minutes) if minutes + offset >= 0 && minutes + offset <= 2 * DAY =>
          Some(minutes + offset)
        _ => None
      }
  }
}

///|
fn Time::is_morning_event(self : Time) -> Bool {
  self is (Sun(event=Dawn, ..) | Sun(event=Sunrise, ..))
}

///|
/// Merge spans that overlap or touch each other.
fn union(spans : Array[(Int32, Int32)]) -> Array[(Int32, Int32)] {
  spans.sort()
  let result = []
  for span in spans {
    match result.last() {
      Some((start, end)) if span.0 <= end =>
        result[result.length() - 1] = (start, @cmp.maximum(end, span.1))
      _ => result.push(span)
    }
  }
  result
}

///|
/// Schedule given to `date` by this rule alone, or `None` if it does not apply.
fn RuleSequence::schedule_at(
  self : RuleSequence,
  date : Date,
  ctx : Context,
) -> Schedule? {
  // Spans are clipped to the 24 hours that begin `shift` minutes after the
  // midnight of the day they are attached to.
  let clipped = (date : Date, shift : Int32) => {
    if !self.days.matches(date, ctx) {
      return None
    }
    let spans = []
    for span in self.times {
      if span.on_date(date, ctx) is Some((start, end)) {
        let start = @cmp.maximum(start - shift, 0)
        let end = @cmp.minimum(end - shift, DAY)
        if start < end {
          spans.push((start, end))
        }
      }
    }
    Some({
      ranges: union(spans).map(span => {
        start: span.0,
        end: span.1,
        kind: self.kind,
        comment: self.comment,
      }),
    })
  }
  match (clipped(date, 0), clipped(date.add_days(-1), DAY)) {
    (Some(today), Some(yesterday)) => Some(today.overwrite(yesterday))
    (Some(schedule), None) | (None, Some(schedule)) => Some(schedule)
    (None, None) => None
  }
}
