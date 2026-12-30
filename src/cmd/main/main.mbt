///|
let usage =
  #|Usage: opening_hours [options] <expression> <date and time> [holiday dates...]
  #|       opening_hours check <expression>...
  #|
  #|Tell whether a place is open, and print its schedule for a week.
  #|With "check", only tell which expressions are badly written; the exit code
  #|is 1 if any of them cannot be read.
  #|
  #|  <expression>     such as "Mo-Fr 09:00-18:00; PH off"
  #|  <date and time>  local time, such as "2026-12-28 10:30"
  #|  [holidays...]    public holidays, such as 2027-01-01
  #|
  #|Options, used by sunrise, sunset, dawn and dusk:
  #|  --position=<latitude>,<longitude>  in degrees, such as 31.23,121.47
  #|  --utc-offset=<hours>               local time minus UTC, such as +8 or -3.5

///|
/// One line for each expression, followed by its recommended text when it
/// differs, and whether all of them are valid.
fn check(expressions : ArrayView[String]) -> (String, Bool) {
  let lines = []
  let mut rejected = 0
  let mut to_rewrite = 0
  for text in expressions {
    let (expression, warnings) = @opening_hours.Expression::parse_with_warnings(
      text,
    ) catch {
      error => {
        rejected += 1
        lines.push("error    \{text}\n         \{error}")
        continue
      }
    }
    if warnings.is_empty() {
      lines.push("ok       \{text}")
    } else {
      to_rewrite += 1
      lines.push("warning  \{text}")
      for warning in warnings {
        lines.push("         \{warning}")
      }
      lines.push("         write: \{expression}")
    }
  }
  lines.push(
    "\{expressions.length()} checked, \{to_rewrite} to rewrite, \{rejected} rejected",
  )
  (lines.join("\n"), rejected == 0)
}

///|
fn parse_number(text : StringView, limit : Double) -> Double? {
  let number = @string.parse_double(text) catch { _ => return None }
  if number.abs() <= limit {
    Some(number)
  } else {
    None
  }
}

///|
/// Take the options out of the arguments, and tell when the sun rises and sets
/// if they give a position.
fn read_options(
  args : ArrayView[String],
) -> Result[
  (Array[String], ((@opening_hours.Date, @opening_hours.SunEvent) -> Int32?)?),
  String,
] {
  let others = []
  let mut position = None
  let mut utc_offset = None
  for arg in args {
    if arg.strip_prefix("--position=") is Some(value) {
      guard value.split(",").collect() is [latitude, longitude] &&
        parse_number(latitude, 90) is Some(latitude) &&
        parse_number(longitude, 180) is Some(longitude) else {
        return Err("invalid position: \{value}")
      }
      position = Some((latitude, longitude))
    } else if arg.strip_prefix("--utc-offset=") is Some(value) {
      guard parse_number(value, 14) is Some(hours) else {
        return Err("invalid UTC offset: \{value}")
      }
      utc_offset = Some((hours * 60).round().to_int())
    } else if arg.has_prefix("--") {
      return Err("unknown option: \{arg}\n\n\{usage}")
    } else {
      others.push(arg)
    }
  }
  match (position, utc_offset) {
    (None, None) => Ok((others, None))
    (Some((latitude, longitude)), Some(minutes)) => {
      let sun = @opening_hours.sun_at(latitude~, longitude~, utc_offset=_ =>
        minutes)
      Ok((others, Some(sun)))
    }
    _ => Err("--position and --utc-offset must be given together")
  }
}

///|
/// Describe the opening hours, or tell what is wrong with the arguments.
fn run(args : ArrayView[String]) -> Result[String, String] {
  let (args, sun) = match read_options(args) {
    Ok(options) => options
    Err(message) => return Err(message)
  }
  guard args is [expression, now, .. holidays] else { return Err(usage) }
  guard @opening_hours.DateTime::parse(now) is Some(now) else {
    return Err("invalid date and time: \{now}")
  }
  let dates = []
  for holiday in holidays {
    match @opening_hours.Date::parse(holiday) {
      Some(date) => dates.push(date)
      None => return Err("invalid date: \{holiday}")
    }
  }
  let context = @opening_hours.Context::new(
    public_holidays=@opening_hours.HolidayCalendar::from_dates(dates),
    sun?,
  )
  let (expression, warnings) = @opening_hours.Expression::parse_with_warnings(
    expression,
  ) catch {
    error => return Err("\{error}")
  }
  let hours = @opening_hours.OpeningHours::new(expression, context~)
  let lines = []
  for warning in warnings {
    lines.push("warning: \{warning}")
  }
  lines.push("rules:  \{hours}")
  lines.push("state:  \{hours.state(now)}")
  match hours.next_change(now) {
    Some(change) => lines.push("until:  \{change} (\{change.date.weekday()})")
    None => lines.push("until:  forever")
  }
  lines.push("")
  for i in 0..<7 {
    let date = now.date.add_days(i)
    let ranges = hours
      .schedule_at(date)
      .filter(range => range.kind != Closed || range.comment != "")
      .map(range => range.to_string())
    let text = if ranges.is_empty() { "closed" } else { ranges.join(", ") }
    lines.push("\{date} \{date.weekday()}  \{text}")
  }
  Ok(lines.join("\n"))
}

///|
/// Arguments given by the user. In JavaScript they come after the interpreter
/// and the script, elsewhere after the program.
fn arguments() -> ArrayView[String] {
  let args = @env.args()
  args[@cmp.minimum(PROGRAM_ARGUMENTS, args.length()):]
}

///|
#cfg(target="js")
const PROGRAM_ARGUMENTS : Int32 = 2

///|
#cfg(not(target="js"))
const PROGRAM_ARGUMENTS : Int32 = 1

///|
fn main {
  let args = arguments()
  if args is ["check", .. expressions] && !expressions.is_empty() {
    let (text, valid) = check(expressions)
    println(text)
    if !valid {
      @env.exit(1)
    }
    return
  }
  match run(args) {
    Ok(text) => println(text)
    Err(message) => {
      println(message)
      @env.exit(1)
    }
  }
}
