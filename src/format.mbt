///|
/// Expressions are written back in a canonical form: parsing the result gives
/// the same rules again.
pub impl Show for Expression with fn output(self, logger) {
  guard !self.rules.is_empty() else {
    logger.write_string("closed")
    return
  }
  for i, rule in self.rules {
    if i > 0 {
      logger.write_string(
        match rule.operator {
          Normal => "; "
          Additional => ", "
          Fallback => " || "
        },
      )
    }
    let is_joined = self.rules.get(i + 1) is Some(next) &&
      next.operator == Additional &&
      (rule.is_full_day() || next.days.is_empty())
    rule.write(logger, needs_kind=is_joined)
  }
}

///|
pub impl Show for RuleSequence with fn output(self, logger) {
  self.write(logger, needs_kind=false)
}

///|
/// "10:00-12:00, 13:00-14:00" is one rule with two spans while "10:00-12:00
/// open, 13:00-14:00" is made of two rules. `needs_kind` is set when "open"
/// cannot be left out for this reason.
fn RuleSequence::write(
  self : RuleSequence,
  logger : &Logger,
  needs_kind~ : Bool,
) -> Unit {
  let parts = []
  if self.days.is_empty() && self.is_full_day() {
    parts.push("24/7")
  } else {
    if !self.days.is_empty() {
      parts.push("\{self.days}")
    }
    if !self.is_full_day() {
      parts.push(join(self.times))
    }
  }
  if self.kind != Open || (needs_kind && self.comment == "") {
    parts.push("\{self.kind}")
  }
  if self.comment != "" {
    parts.push("\"\{self.comment}\"")
  }
  logger.write_string(parts.join(" "))
}

///|
fn[T : Show] join(items : Array[T]) -> String {
  items.map(item => item.to_string()).join(",")
}

///|
pub impl Show for DaySelector with fn output(self, logger) {
  let parts = []
  if !self.years.is_empty() || !self.monthdays.is_empty() {
    // Both are only present together in expressions like "2020,2022 Jun", in
    // which the space keeps the last year away from the month.
    let dates = []
    if !self.years.is_empty() {
      dates.push(join(self.years))
    }
    if !self.monthdays.is_empty() {
      dates.push(join(self.monthdays))
    }
    parts.push(dates.join(" "))
  }
  if !self.weeks.is_empty() {
    parts.push("week \{join(self.weeks)}")
  }
  if !self.weekdays.is_empty() {
    parts.push(join(self.weekdays))
  }
  logger.write_string(parts.join(" "))
}

///|
pub impl Show for YearRange with fn output(self, logger) {
  logger.write_string("\{self.start}")
  if self.end != self.start {
    logger.write_string("-\{self.end}")
    if self.step != 1 {
      logger.write_string("/\{self.step}")
    }
  }
}

///|
pub impl Show for WeekRange with fn output(self, logger) {
  logger.write_string(pad(self.start, 2))
  if self.end != self.start {
    logger.write_string("-\{pad(self.end, 2)}")
    if self.step != 1 {
      logger.write_string("/\{self.step}")
    }
  }
}

///|
fn month_name(month : Int32) -> String {
  match month {
    1 => "Jan"
    2 => "Feb"
    3 => "Mar"
    4 => "Apr"
    5 => "May"
    6 => "Jun"
    7 => "Jul"
    8 => "Aug"
    9 => "Sep"
    10 => "Oct"
    11 => "Nov"
    _ => "Dec"
  }
}

///|
fn year_prefix(year : Int32?) -> String {
  match year {
    Some(y) => "\{y} "
    None => ""
  }
}

///|
pub impl Show for MonthdayRange with fn output(self, logger) {
  match self {
    Months(year~, start~, end~) => {
      logger.write_string(year_prefix(year) + month_name(start))
      if start != end {
        logger.write_string("-" + month_name(end))
      }
    }
    Dates(start~, start_offset~, end~, end_offset~) => {
      logger.write_string("\{start}\{start_offset}")
      if start != end || start_offset != end_offset {
        logger.write_string("-\{end}\{end_offset}")
      }
    }
  }
}

///|
pub impl Show for DateSpec with fn output(self, logger) {
  logger.write_string(year_prefix(self.year()))
  logger.write_string(
    match self {
      Fixed(month~, day~, ..) => "\{month_name(month)} \{pad(day, 2)}"
      NthWeekday(month~, weekday~, nth~, ..) =>
        "\{month_name(month)} \{weekday}[\{nth}]"
      Easter(..) => "easter"
    },
  )
}

///|
pub impl Show for DateOffset with fn output(self, logger) {
  match self.weekday {
    Stay => ()
    Next(weekday) => logger.write_string("+\{weekday}")
    Previous(weekday) => logger.write_string("-\{weekday}")
  }
  logger.write_string(days_offset(self.days))
}

///|
fn days_offset(days : Int32) -> String {
  let sign = if days > 0 { "+" } else { "" }
  let plural = if days.abs() > 1 { "s" } else { "" }
  if days == 0 {
    ""
  } else {
    " \{sign}\{days} day\{plural}"
  }
}

///|
pub impl Show for WeekdayRange with fn output(self, logger) {
  match self {
    Holiday(kind~, offset~) => {
      logger.write_string(if kind == Public { "PH" } else { "SH" })
      logger.write_string(days_offset(offset))
    }
    Days(start~, end~, offset~, nth_from_start~, nth_from_end~) => {
      logger.write_string("\{start}")
      if start != end {
        logger.write_string("-\{end}")
      }
      if nth_from_start != ALL_NTH || nth_from_end != ALL_NTH {
        let entries = []
        for n in 1..<=5 {
          if has_nth(nth_from_start, n) {
            entries.push("\{n}")
          }
        }
        for n in 1..<=5 {
          if has_nth(nth_from_end, n) {
            entries.push("-\{n}")
          }
        }
        logger.write_string("[\{entries.join(",")}]")
      }
      logger.write_string(days_offset(offset))
    }
  }
}

///|
fn has_nth(mask : Int32, n : Int32) -> Bool {
  (mask & (1 << (n - 1))) != 0
}

///|
fn clock(minutes : Int32) -> String {
  "\{pad(minutes / 60, 2)}:\{pad(minutes % 60, 2)}"
}

///|
pub impl Show for TimeSpan with fn output(self, logger) {
  logger.write_string("\{self.start}")
  if !self.open_end || self.end != Clock(DAY) {
    logger.write_string("-\{self.end}")
  }
  if self.open_end {
    logger.write_string("+")
  }
  match self.repeats {
    Some(minutes) if minutes < 60 => logger.write_string("/\{pad(minutes, 2)}")
    Some(minutes) => logger.write_string("/\{clock(minutes)}")
    None => ()
  }
}

///|
pub impl Show for Time with fn output(self, logger) {
  match self {
    Clock(minutes) => logger.write_string(clock(minutes))
    Sun(event~, offset=0) => logger.write_string("\{event}")
    Sun(event~, offset~) => {
      let sign = if offset > 0 { "+" } else { "-" }
      logger.write_string("(\{event}\{sign}\{clock(offset.abs())})")
    }
  }
}

///|
pub impl Show for SunEvent with fn output(self, logger) {
  logger.write_string(
    match self {
      Dawn => "dawn"
      Sunrise => "sunrise"
      Sunset => "sunset"
      Dusk => "dusk"
    },
  )
}
