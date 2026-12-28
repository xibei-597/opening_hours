///|
let usage =
  #|Usage: opening_hours <expression> <date and time> [holiday dates...]
  #|       opening_hours check <expression>...
  #|
  #|Tell whether a place is open, and print its schedule for a week.
  #|With "check", only tell which expressions are badly written; the exit code
  #|is 1 if any of them cannot be read.
  #|
  #|  <expression>     such as "Mo-Fr 09:00-18:00; PH off"
  #|  <date and time>  local time, such as "2026-12-28 10:30"
  #|  [holidays...]    public holidays, such as 2027-01-01

///|
/// Print one line for each expression, followed by its recommended text when
/// it differs. Returns false if some of them are not valid.
fn check(expressions : ArrayView[String]) -> Bool {
  let mut rejected = 0
  let mut to_rewrite = 0
  for text in expressions {
    let (expression, warnings) = @opening_hours.Expression::parse_with_warnings(
      text,
    ) catch {
      error => {
        rejected += 1
        println("error    \{text}\n         \{error}")
        continue
      }
    }
    if warnings.is_empty() {
      println("ok       \{text}")
    } else {
      to_rewrite += 1
      println("warning  \{text}")
      for warning in warnings {
        println("         \{warning}")
      }
      println("         write: \{expression}")
    }
  }
  println(
    "\{expressions.length()} checked, \{to_rewrite} to rewrite, \{rejected} rejected",
  )
  rejected == 0
}

///|
fn run(args : ArrayView[String]) -> Result[Unit, String] {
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
  )
  let (expression, warnings) = @opening_hours.Expression::parse_with_warnings(
    expression,
  ) catch {
    error => return Err("\{error}")
  }
  let hours = @opening_hours.OpeningHours::new(expression, context~)
  for warning in warnings {
    println("warning: \{warning}")
  }
  println("rules:  \{hours}")
  println("state:  \{hours.state(now)}")
  match hours.next_change(now) {
    Some(change) => println("until:  \{change} (\{change.date.weekday()})")
    None => println("until:  forever")
  }
  println("")
  for i in 0..<7 {
    let date = now.date.add_days(i)
    let ranges = hours
      .schedule_at(date)
      .filter(range => range.kind != Closed || range.comment != "")
      .map(range => range.to_string())
    let text = if ranges.is_empty() { "closed" } else { ranges.join(", ") }
    println("\{date} \{date.weekday()}  \{text}")
  }
  Ok(())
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
    if !check(expressions) {
      @env.exit(1)
    }
    return
  }
  if run(args) is Err(message) {
    println(message)
    @env.exit(1)
  }
}
