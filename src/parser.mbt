///|
/// Why an expression was rejected. `position` is an offset in the input,
/// counted in UTF-16 code units like `String::length`.
#derive(Eq, Debug)
pub(all) suberror ParseError {
  /// The input does not follow the grammar; `expected` lists what would have
  /// been accepted at `position`.
  Syntax(position~ : Int32, expected~ : Array[String])
  /// The input is well formed but asks for something impossible.
  Invalid(position~ : Int32, reason~ : InvalidReason)
}

///|
#derive(Eq, Debug)
pub(all) enum InvalidReason {
  /// `2020-2010`
  InvertedYearRange(start~ : Int32, end~ : Int32)
  /// `week 20-10`
  InvertedWeekRange(start~ : Int32, end~ : Int32)
  /// `week 1-50/300`
  WeekStepTooLarge(Int32)
  /// `10:00-48:30`: spans may not go past 48:00.
  TimeOutOfRange
  /// `easter-15`: the month of the second date would change every year.
  EasterToDayNumber
}

///|
pub impl Show for InvalidReason with fn output(self, logger) {
  logger.write_string(
    match self {
      InvertedYearRange(start~, end~) =>
        "year range ends before it starts (\{start}-\{end})"
      InvertedWeekRange(start~, end~) =>
        "week range ends before it starts (\{start}-\{end})"
      WeekStepTooLarge(step) => "week step is too large (\{step})"
      TimeOutOfRange => "time is after 48:00"
      EasterToDayNumber => "easter cannot be followed by a day number"
    },
  )
}

///|
pub impl Show for ParseError with fn output(self, logger) {
  match self {
    Syntax(position~, expected~) => {
      logger.write_string("syntax error at offset \{position}")
      if !expected.is_empty() {
        logger.write_string(": expected \{expected.join(" or ")}")
      }
    }
    Invalid(position~, reason~) =>
      logger.write_string("invalid expression at offset \{position}: \{reason}")
  }
}

///|
/// A tolerated deviation from the recommended way to write an expression.
#derive(Eq, Debug)
pub(all) enum Warning {
  /// `mo` instead of `Mo`
  ShouldBeCapitalized(position~ : Int32, text~ : String)
  /// `OFF` instead of `off`
  ShouldBeLowercase(position~ : Int32, text~ : String)
}

///|
pub impl Show for Warning with fn output(self, logger) {
  logger.write_string(
    match self {
      ShouldBeCapitalized(position~, text~) =>
        "\"\{text}\" at offset \{position} should be capitalized"
      ShouldBeLowercase(position~, text~) =>
        "\"\{text}\" at offset \{position} should be lowercase"
    },
  )
}

///|
/// Recursive descent parser with ordered choice: every `*?`-returning method
/// either consumes what it recognises, or returns `None` with the parser back
/// where it was.
///
/// Errors and warnings found on an abandoned path must be forgotten with it,
/// which is why they are part of the state saved by `mark`.
priv struct Parser {
  src : String
  mut pos : Int32
  mut invalid : (Int32, InvalidReason)?
  warnings : Array[Warning]
  /// Furthest position where something was expected and not found.
  mut furthest : Int32
  mut expected : Array[String]
}

///|
priv struct Mark {
  pos : Int32
  invalid : (Int32, InvalidReason)?
  warnings : Int32
}

///|
fn Parser::new(src : String) -> Parser {
  { src, pos: 0, invalid: None, warnings: [], furthest: 0, expected: [], }
}

///|
fn Parser::mark(self : Parser) -> Mark {
  { pos: self.pos, invalid: self.invalid, warnings: self.warnings.length(), }
}

///|
fn Parser::reset(self : Parser, mark : Mark) -> Unit {
  self.pos = mark.pos
  self.invalid = mark.invalid
  self.warnings.truncate(mark.warnings)
}

///|
/// Run `rule`, undoing what it consumed if it fails.
fn[T] Parser::attempt(self : Parser, rule : () -> T?) -> T? {
  let mark = self.mark()
  let result = rule()
  if result is None {
    self.reset(mark)
  }
  result
}

///|
fn Parser::reject(
  self : Parser,
  position : Int32,
  reason : InvalidReason,
) -> Unit {
  if self.invalid is None {
    self.invalid = Some((position, reason))
  }
}

///|
fn Parser::miss(self : Parser, what : String) -> Unit {
  if self.pos > self.furthest {
    self.furthest = self.pos
    self.expected = [what]
  } else if self.pos == self.furthest && !self.expected.contains(what) {
    self.expected.push(what)
  }
}

///|
/// Code unit at `offset` after the cursor, or -1 past the end.
fn Parser::peek(self : Parser, offset : Int32) -> Int32 {
  let at = self.pos + offset
  if at < self.src.length() {
    self.src[at].to_int()
  } else {
    -1
  }
}

///|
fn lower(c : Int32) -> Int32 {
  if c >= 'A'.to_int() && c <= 'Z'.to_int() {
    c + 32
  } else {
    c
  }
}

///|
/// Consume `text` exactly.
fn Parser::token(self : Parser, text : String) -> Bool {
  for i in 0..<text.length() {
    if self.peek(i) != text[i].to_int() {
      self.miss(if text == " " { "a space" } else { "\"\{text}\"" })
      return false
    }
  }
  self.pos += text.length()
  true
}

///|
/// Consume `text`, which must be given in lowercase, ignoring ASCII case.
fn Parser::keyword(self : Parser, text : String) -> Bool {
  for i in 0..<text.length() {
    if lower(self.peek(i)) != text[i].to_int() {
      return false
    }
  }
  self.pos += text.length()
  true
}

///|
fn Parser::skip_space(self : Parser) -> Unit {
  if self.peek(0) == ' '.to_int() {
    self.pos += 1
  }
}

///|
/// Value of the digit at `offset`, or -1.
fn Parser::digit(self : Parser, offset : Int32) -> Int32 {
  let c = self.peek(offset)
  if c >= '0'.to_int() && c <= '9'.to_int() {
    c - '0'.to_int()
  } else {
    -1
  }
}

///|
fn Parser::text_since(self : Parser, start : Int32) -> String {
  self.src.unsafe_substring(start~, end=self.pos)
}

///|
fn Parser::warn_unless_lowercase(self : Parser, start : Int32) -> Unit {
  let text = self.text_since(start)
  if text.to_lower() != text {
    self.warnings.push(ShouldBeLowercase(position=start, text~))
  }
}

///|
fn Parser::warn_unless_capitalized(self : Parser, start : Int32) -> Unit {
  let text = self.text_since(start)
  let head = text.unsafe_substring(start=0, end=1)
  let tail = text.unsafe_substring(start=1, end=text.length())
  if head.to_upper() != head || tail.to_lower() != tail {
    self.warnings.push(ShouldBeCapitalized(position=start, text~))
  }
}

///|
/// `item ("," item)*`. With `allow_space`, spaces may follow the comma. This is
/// for days: many people write "Sa, Su 10:00-17:00", whose first part would
/// otherwise be a rule of its own that opens all day on Saturday.
fn[T] Parser::comma_list(
  self : Parser,
  item : () -> T?,
  allow_space~ : Bool = false,
) -> Array[T]? {
  guard item() is Some(first) else { return None }
  let items = [first]
  while self.attempt(() => {
          guard self.token(",") else { return None }
          if allow_space {
            self.skip_space()
          }
          item()
        })
        is Some(next) {
    items.push(next)
  }
  Some(items)
}

// Basic elements

///|
/// Hours of a clock, up to `max_tens * 10 + max_units`. A single digit is
/// accepted, which the specification forbids but is common in practice.
fn Parser::hours(self : Parser, max_tens : Int32, max_units : Int32) -> Int32? {
  let tens = self.digit(0)
  let units = self.digit(1)
  if tens >= 0 && units >= 0 {
    if tens < max_tens || (tens == max_tens && units <= max_units) {
      self.pos += 2
      return Some(tens * 10 + units)
    }
  } else if tens >= 0 {
    self.pos += 1
    return Some(tens)
  }
  self.miss("a time")
  None
}

///|
fn Parser::minutes(self : Parser) -> Int32? {
  let tens = self.digit(0)
  let units = self.digit(1)
  if tens >= 0 && tens <= 5 && units >= 0 {
    self.pos += 2
    Some(tens * 10 + units)
  } else {
    self.miss("two digits for minutes")
    None
  }
}

///|
/// `00:00` to `24:00`, in minutes.
fn Parser::hour_minutes(self : Parser) -> Int32? {
  if self.token("24:00") {
    return Some(DAY)
  }
  self.attempt(() => {
    guard self.hours(2, 3) is Some(h) && self.token(":") else { return None }
    guard self.minutes() is Some(m) else { return None }
    Some(h * 60 + m)
  })
}

///|
/// `00:00` to `48:00`, in minutes.
fn Parser::extended_hour_minutes(self : Parser) -> Int32? {
  self.attempt(() => {
    let start = self.pos
    guard self.hours(4, 8) is Some(h) && self.token(":") else { return None }
    guard self.minutes() is Some(m) else { return None }
    if h * 60 + m > 2 * DAY {
      self.reject(start, TimeOutOfRange)
    }
    Some(h * 60 + m)
  })
}

///|
/// `+` is 1 and `-` is -1.
fn Parser::sign(self : Parser) -> Int32? {
  if self.token("+") {
    Some(1)
  } else if self.token("-") {
    Some(-1)
  } else {
    None
  }
}

///|
/// A number from 1 to 9999, possibly with leading zeros.
fn Parser::positive_number(self : Parser) -> Int32? {
  let mut offset = 0
  while self.digit(offset) == 0 {
    offset += 1
  }
  let mut value = 0
  let mut count = 0
  while count < 4 && self.digit(offset) >= 0 {
    value = value * 10 + self.digit(offset)
    offset += 1
    count += 1
  }
  if count == 0 {
    self.miss("a positive number")
    None
  } else {
    self.pos += offset
    Some(value)
  }
}

///|
fn Parser::year(self : Parser) -> Int32? {
  guard digits_at(self.src, self.pos, 4) is Some(y) && y >= 1900 else {
    self.miss("a year")
    return None
  }
  self.pos += 4
  Some(y)
}

///|
/// A two-digit number from 1 to `max`. The leading zero may be omitted.
fn Parser::small_number(self : Parser, max : Int32, what : String) -> Int32? {
  let first = self.digit(0)
  let second = self.digit(1)
  if first >= 0 && second >= 0 {
    let value = first * 10 + second
    if value >= 1 && value <= max {
      self.pos += 2
      return Some(value)
    }
  }
  if first >= 1 {
    self.pos += 1
    return Some(first)
  }
  self.miss(what)
  None
}

///|
/// Day of the month. In `Jun 10:00-12:00`, `10` is an hour and not a day.
fn Parser::day_number(self : Parser) -> Int32? {
  self.attempt(() => {
    guard self.small_number(31, "a day number") is Some(day) else {
      return None
    }
    if self.colon_and_minutes(0) && !self.colon_and_minutes(3) {
      return None
    }
    Some(day)
  })
}

///|
fn Parser::colon_and_minutes(self : Parser, offset : Int32) -> Bool {
  let tens = self.digit(offset + 1)
  self.peek(offset) == ':'.to_int() &&
  tens >= 0 &&
  tens <= 5 &&
  self.digit(offset + 2) >= 0
}

///|
let month_names : FixedArray[String] = [
  "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec",
]

///|
fn Parser::month(self : Parser) -> Int32? {
  let start = self.pos
  for i, name in month_names {
    if self.keyword(name) {
      self.warn_unless_capitalized(start)
      return Some(i + 1)
    }
  }
  self.miss("a month")
  None
}

///|
let weekday_names : FixedArray[String] = [
  "mo", "tu", "we", "th", "fr", "sa", "su",
]

///|
fn Parser::weekday(self : Parser) -> Weekday? {
  let start = self.pos
  // Do not read the beginning of "sunrise" and "sunset" as a sunday.
  let is_event = self.event() is Some(_)
  self.pos = start
  if !is_event {
    for i, name in weekday_names {
      if self.keyword(name) {
        self.warn_unless_capitalized(start)
        return Some(Weekday::from_index(i))
      }
    }
  }
  self.miss("a weekday")
  None
}

///|
fn Parser::comment(self : Parser) -> String? {
  self.attempt(() => {
    guard self.token("\"") else { return None }
    let start = self.pos
    while self.peek(0) != -1 && self.peek(0) != '"'.to_int() {
      self.pos += 1
    }
    if self.pos == start {
      self.miss("a comment")
      return None
    }
    let text = self.text_since(start)
    guard self.token("\"") else { return None }
    Some(text)
  })
}

// Rules

///|
fn Parser::expression(self : Parser) -> Expression? {
  guard self.rule_sequence(Normal) is Some(first) else { return None }
  let rules = [first]
  while self.attempt(() => {
          guard self.separator() is Some(operator) else { return None }
          self.rule_sequence(operator)
        })
        is Some(rule) {
    rules.push(rule)
  }
  Some({ rules, })
}

///|
fn Parser::separator(self : Parser) -> RuleOperator? {
  self.attempt(() => {
    self.skip_space()
    if self.token(";") {
      self.skip_space()
      return Some(Normal)
    }
    let operator : RuleOperator = if self.token(",") {
      Additional
    } else if self.token("||") {
      Fallback
    } else {
      return None
    }
    if self.token(" ") {
      Some(operator)
    } else {
      None
    }
  })
}

///|
fn Parser::rule_sequence(
  self : Parser,
  operator : RuleOperator,
) -> RuleSequence? {
  let mark = self.mark()
  // Every part of a rule is optional, but not all of them at once.
  self.skip_space()
  let is_empty = self.pos == self.src.length() || self.separator() is Some(_)
  self.reset(mark)
  if is_empty {
    self.miss("a rule")
    return None
  }
  let days : DaySelector = {
    years: [],
    monthdays: [],
    weeks: [],
    weekdays: [],
  }
  let times = []
  let mut comment = ""
  if !self.token("24/7") {
    comment = self.wide_range_selectors(days)
    self.small_range_selectors(days, times)
  }
  if times.is_empty() {
    times.push(full_day)
  }
  self.skip_space()
  let mut kind = RuleKind::Open
  if self.modifier() is Some(modifier) {
    kind = modifier
    if self.attempt(() => {
        guard self.token(" ") else { return None }
        self.comment()
      })
      is Some(text) {
      comment = text
    }
  } else if self.comment() is Some(text) {
    comment = text
  }
  Some({ days, times, kind, operator, comment, })
}

///|
fn Parser::modifier(self : Parser) -> RuleKind? {
  let start = self.pos
  let kind : RuleKind = if self.keyword("closed") || self.keyword("off") {
    Closed
  } else if self.keyword("open") {
    Open
  } else if self.keyword("unknown") {
    Unknown
  } else {
    self.miss("\"open\", \"closed\" or \"unknown\"")
    return None
  }
  self.warn_unless_lowercase(start)
  Some(kind)
}

///|
/// `" "`, `": "` or `":"` between the wide and the small selectors.
fn Parser::skip_readability_separator(self : Parser) -> Bool {
  self.token(" ") || self.token(": ") || self.token(":")
}

///|
/// Years, dates and weeks. All of them are optional. Returns the comment that
/// may be written instead of them, as in `"summer": 10:00-12:00`.
fn Parser::wide_range_selectors(self : Parser, days : DaySelector) -> String {
  if self.attempt(() => {
      guard self.comment() is Some(text) && self.token(":") else { return None }
      Some(text)
    })
    is Some(text) {
    return text
  }
  // A year can stand alone or belong to a date: prefer the latter.
  if self.monthday_selector() is Some(monthdays) {
    days.monthdays.append(monthdays)
  } else {
    if self.comma_list(() => self.year_range()) is Some(years) {
      days.years.append(years)
    }
    self.skip_space()
    if self.monthday_selector() is Some(monthdays) {
      days.monthdays.append(monthdays)
    }
    self.skip_space()
  }
  if self.week_selector() is Some(weeks) {
    days.weeks.append(weeks)
  }
  ignore(self.skip_readability_separator())
  ""
}

///|
/// Weekdays and times. All of them are optional.
fn Parser::small_range_selectors(
  self : Parser,
  days : DaySelector,
  times : Array[TimeSpan],
) -> Unit {
  if self.weekday_selector() is Some(weekdays) {
    days.weekdays.append(weekdays)
    if self.attempt(() => {
        guard self.token(" ") else { return None }
        self.time_selector()
      })
      is Some(spans) {
      times.append(spans)
    }
  } else if self.time_selector() is Some(spans) {
    times.append(spans)
  }
}

// Years and weeks

///|
fn Parser::year_range(self : Parser) -> YearRange? {
  let position = self.pos
  guard self.year() is Some(start) else { return None }
  if self.token("+") {
    return Some({ start, end: 9999, step: 1, })
  }
  guard self.attempt(() => {
      guard self.token("-") else { return None }
      self.year()
    })
    is Some(end) else {
    return Some({ start, end: start, step: 1, })
  }
  let step = self.step()
  if start > end {
    self.reject(position, InvertedYearRange(start~, end~))
  }
  // A step longer than the range only selects its first element.
  Some(
    if step > end - start {
      { start, end: if step == 1 { end } else { start }, step: 1, }
    } else {
      { start, end, step, }
    },
  )
}

///|
/// Optional `/n`, 1 by default.
fn Parser::step(self : Parser) -> Int32 {
  self
  .attempt(() => {
    guard self.token("/") else { return None }
    self.positive_number()
  })
  .unwrap_or(1)
}

///|
fn Parser::week_selector(self : Parser) -> Array[WeekRange]? {
  self.attempt(() => {
    ignore(self.skip_readability_separator())
    guard self.token("week") else { return None }
    self.skip_space()
    self.comma_list(() => self.week_range())
  })
}

///|
fn Parser::week_range(self : Parser) -> WeekRange? {
  let position = self.pos
  guard self.small_number(53, "a week number") is Some(start) else {
    return None
  }
  guard self.attempt(() => {
      guard self.token("-") else { return None }
      self.small_number(53, "a week number")
    })
    is Some(end) else {
    return Some({ start, end: start, step: 1, })
  }
  let step = self.step()
  if step > 255 {
    self.reject(position, WeekStepTooLarge(step))
  }
  if start > end {
    self.reject(position, InvertedWeekRange(start~, end~))
  }
  Some(
    if step > end - start {
      { start, end: if step == 1 { end } else { start }, step: 1, }
    } else {
      { start, end, step, }
    },
  )
}

// Dates

///|
fn Parser::monthday_selector(self : Parser) -> Array[MonthdayRange]? {
  self.comma_list(() => self.monthday_range(), allow_space=true)
}

///|
fn Parser::monthday_range(self : Parser) -> MonthdayRange? {
  if self.date_range() is Some(range) {
    return Some(range)
  }
  if self.single_date() is Some(range) {
    return Some(range)
  }
  self.attempt(() => {
    let year = self.year()
    guard self.month() is Some(start) else { return None }
    let end = self
      .attempt(() => {
        guard self.token("-") else { return None }
        self.month()
      })
      .unwrap_or(start)
    Some(Months(year~, start~, end~))
  })
}

///|
/// `Dec 24-Jan 02`
fn Parser::date_range(self : Parser) -> MonthdayRange? {
  self.attempt(() => {
    guard self.date_from() is Some(start) else { return None }
    let start_offset = self.date_offset().unwrap_or(no_offset)
    self.skip_space()
    guard self.token("-") else { return None }
    self.skip_space()
    guard self.date_to(start) is Some(end) else { return None }
    let end_offset = self.date_offset().unwrap_or(no_offset)
    Some(Dates(start~, start_offset~, end~, end_offset~))
  })
}

///|
/// `Dec 24` or `Dec 24+`
fn Parser::single_date(self : Parser) -> MonthdayRange? {
  guard self.date_from() is Some(start) else { return None }
  let start_offset = self.date_offset().unwrap_or(no_offset)
  if self.token("+") {
    // Until the end of the year, or forever if the date has a year.
    let year = if start.year() is Some(_) { Some(9999) } else { None }
    let end = Fixed(year~, month=12, day=31)
    Some(Dates(start~, start_offset~, end~, end_offset=no_offset))
  } else {
    Some(Dates(start~, start_offset~, end=start, end_offset=start_offset))
  }
}

///|
fn Parser::date_from(self : Parser) -> DateSpec? {
  let easter = self.attempt(() => {
    let year = self.year()
    self.skip_space()
    let start = self.pos
    guard self.keyword("easter") else {
      self.miss("\"easter\"")
      return None
    }
    self.warn_unless_lowercase(start)
    Some(DateSpec::Easter(year~))
  })
  if easter is Some(_) {
    return easter
  }
  let fixed = self.attempt(() => {
    guard self.optional_year_and_month() is Some((year, month)) else {
      return None
    }
    self.skip_space()
    guard self.day_number() is Some(day) else { return None }
    Some(DateSpec::Fixed(year~, month~, day~))
  })
  if fixed is Some(_) {
    return fixed
  }
  self.attempt(() => {
    guard self.optional_year_and_month() is Some((year, month)) &&
      self.token(" ") else {
      return None
    }
    guard self.weekday() is Some(weekday) && self.token("[") else {
      return None
    }
    let sign = if self.token("-") { -1 } else { 1 }
    guard self.nth() is Some(nth) && self.token("]") else { return None }
    // In "Feb Mo[1],Tu-Fr", "Mo[1]" starts a list of weekdays.
    let mark = self.mark()
    let is_weekday_list = self.token(",") && self.monthday_range() is None
    self.reset(mark)
    if is_weekday_list {
      return None
    }
    Some(DateSpec::NthWeekday(year~, month~, weekday~, nth=sign * nth))
  })
}

///|
fn Parser::optional_year_and_month(self : Parser) -> (Int32?, Int32)? {
  let year = self.year()
  if year is Some(_) {
    self.skip_space()
  }
  match self.month() {
    Some(month) => Some((year, month))
    None => None
  }
}

///|
fn Parser::date_to(self : Parser, from : DateSpec) -> DateSpec? {
  if self.date_from() is Some(date) {
    return Some(date)
  }
  let position = self.pos
  guard self.day_number() is Some(day) else { return None }
  match from {
    Easter(..) => {
      self.reject(position, EasterToDayNumber)
      Some(from)
    }
    NthWeekday(year~, month~, ..) => Some(Fixed(year~, month~, day~))
    // "May 15-01" ends in June.
    Fixed(year~, month~, day=first) =>
      if first <= day {
        Some(Fixed(year~, month~, day~))
      } else if month < 12 {
        Some(Fixed(year~, month=month + 1, day~))
      } else {
        Some(Fixed(year=year.map(y => y + 1), month=1, day~))
      }
  }
}

///|
fn Parser::date_offset(self : Parser) -> DateOffset? {
  let shift = self.attempt(() => {
    guard self.sign() is Some(sign) && self.weekday() is Some(weekday) else {
      return None
    }
    Some(if sign > 0 { WeekdayShift::Next(weekday) } else { Previous(weekday) })
  })
  match (shift, self.day_offset()) {
    (None, None) => None
    (shift, days) =>
      Some({ weekday: shift.unwrap_or(Stay), days: days.unwrap_or(0), })
  }
}

///|
/// `" +1 day"`, `" -2 days"`
fn Parser::day_offset(self : Parser) -> Int32? {
  self.attempt(() => {
    guard self.token(" ") && self.sign() is Some(sign) else { return None }
    guard self.positive_number() is Some(days) else { return None }
    guard self.token(" ") && self.token("day") else { return None }
    ignore(self.token("s"))
    Some(sign * days)
  })
}

// Weekdays

///|
fn Parser::weekday_selector(self : Parser) -> Array[WeekdayRange]? {
  let holidays = () => self.comma_list(() => self.holiday(), allow_space=true)
  let weekdays = () => {
    self.comma_list(() => self.weekday_range(), allow_space=true)
  }
  let (first, others) = match holidays() {
    Some(ranges) => (ranges, weekdays)
    None =>
      match weekdays() {
        Some(ranges) => (ranges, holidays)
        None => return None
      }
  }
  if self.attempt(() => {
      guard self.token(",") || self.token(" ") else { return None }
      self.skip_space()
      others()
    })
    is Some(ranges) {
    first.append(ranges)
  }
  Some(first)
}

///|
fn Parser::holiday(self : Parser) -> WeekdayRange? {
  if self.token("PH") {
    Some(Holiday(kind=Public, offset=self.day_offset().unwrap_or(0)))
  } else if self.token("SH") {
    Some(Holiday(kind=School, offset=0))
  } else {
    None
  }
}

///|
fn Parser::weekday_range(self : Parser) -> WeekdayRange? {
  guard self.weekday() is Some(start) else { return None }
  let nth = self.attempt(() => {
    guard self.token("[") else { return None }
    guard self.comma_list(() => self.nth_entry()) is Some(entries) else {
      return None
    }
    guard self.token("]") else { return None }
    let mut from_start = 0
    let mut from_end = 0
    for entry in entries {
      let (sign, first, last) = entry
      for n in first..<=last {
        if sign > 0 {
          from_start = from_start | (1 << (n - 1))
        } else {
          from_end = from_end | (1 << (n - 1))
        }
      }
    }
    // "[4-2]" selects nothing: read it as if it was absent.
    if from_start == 0 && from_end == 0 {
      from_start = ALL_NTH
      from_end = ALL_NTH
    }
    Some((from_start, from_end))
  })
  if nth is Some((nth_from_start, nth_from_end)) {
    let offset = self.day_offset().unwrap_or(0)
    return Some(
      Days(start~, end=start, offset~, nth_from_start~, nth_from_end~),
    )
  }
  let end = self
    .attempt(() => {
      guard self.token("-") else { return None }
      self.weekday()
    })
    .unwrap_or(start)
  Some(
    Days(start~, end~, offset=0, nth_from_start=ALL_NTH, nth_from_end=ALL_NTH),
  )
}

///|
fn Parser::nth(self : Parser) -> Int32? {
  let n = self.digit(0)
  if n >= 1 && n <= 5 {
    self.pos += 1
    Some(n)
  } else {
    self.miss("a number from 1 to 5")
    None
  }
}

///|
/// `2`, `2-4` or `-1`, as `(sign, first, last)`.
fn Parser::nth_entry(self : Parser) -> (Int32, Int32, Int32)? {
  if self.token("-") {
    return self.nth().map(n => (-1, n, n))
  }
  guard self.nth() is Some(first) else { return None }
  let last = self
    .attempt(() => {
      guard self.token("-") else { return None }
      self.nth()
    })
    .unwrap_or(first)
  Some((1, first, last))
}

// Times

///|
fn Parser::time_selector(self : Parser) -> Array[TimeSpan]? {
  self.comma_list(() => self.time_span(), allow_space=true)
}

///|
fn Parser::time_span(self : Parser) -> TimeSpan? {
  self.attempt(() => {
    guard self.time() is Some(start) else { return None }
    let end = self.attempt(() => {
      self.skip_space()
      guard self.token("-") else { return None }
      self.skip_space()
      self.extended_time()
    })
    guard end is Some(end) else {
      guard self.token("+") else { return None }
      return Some({ start, end: Clock(DAY), open_end: true, repeats: None, })
    }
    let repeats = self.attempt(() => {
      self.skip_space()
      guard self.token("/") else { return None }
      self.skip_space()
      match self.hour_minutes() {
        Some(interval) => Some(interval)
        None => self.minutes()
      }
    })
    let open_end = repeats is None && self.token("+")
    Some({ start, end, open_end, repeats, })
  })
}

///|
fn Parser::time(self : Parser) -> Time? {
  let mark = self.mark()
  match self.hour_minutes() {
    Some(minutes) if minutes < DAY => Some(Clock(minutes))
    Some(_) => {
      // A day ends at 24:00, nothing starts there.
      self.reset(mark)
      self.miss("a time before 24:00")
      None
    }
    None => self.sun_time()
  }
}

///|
fn Parser::extended_time(self : Parser) -> Time? {
  match self.extended_hour_minutes() {
    Some(minutes) => Some(Clock(minutes))
    None => self.sun_time()
  }
}

///|
/// `sunset` or `(sunset+01:00)`
fn Parser::sun_time(self : Parser) -> Time? {
  if self.event_with_warning() is Some(event) {
    return Some(Sun(event~, offset=0))
  }
  self.attempt(() => {
    guard self.token("(") else { return None }
    guard self.event_with_warning() is Some(event) else { return None }
    guard self.sign() is Some(sign) else { return None }
    guard self.hour_minutes() is Some(minutes) && self.token(")") else {
      return None
    }
    Some(Sun(event~, offset=sign * minutes))
  })
}

///|
fn Parser::event_with_warning(self : Parser) -> SunEvent? {
  let start = self.pos
  let event = self.event()
  if event is Some(_) {
    self.warn_unless_lowercase(start)
  }
  event
}

///|
fn Parser::event(self : Parser) -> SunEvent? {
  if self.keyword("dawn") {
    Some(Dawn)
  } else if self.keyword("sunrise") {
    Some(Sunrise)
  } else if self.keyword("sunset") {
    Some(Sunset)
  } else if self.keyword("dusk") {
    Some(Dusk)
  } else {
    None
  }
}

///|
/// Parse an expression, also returning what could be written better.
pub fn Expression::parse_with_warnings(
  input : String,
) -> (Expression, Array[Warning]) raise ParseError {
  let parser = Parser::new(input)
  let expression = parser.expression()
  guard expression is Some(expression) && parser.pos == input.length() else {
    parser.miss("the end")
    raise Syntax(position=parser.furthest, expected=parser.expected)
  }
  if parser.invalid is Some((position, reason)) {
    raise Invalid(position~, reason~)
  }
  (expression, parser.warnings)
}

///|
/// Parse an expression such as `Mo-Fr 09:00-18:00; PH off`.
pub fn Expression::parse(input : String) -> Expression raise ParseError {
  Expression::parse_with_warnings(input).0
}
