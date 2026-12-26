///|
let usage =
  #|Usage: opening_hours <expression> <date and time> [holiday dates...]
  #|
  #|Tell whether a place is open, and print its schedule for a week.
  #|
  #|  <expression>     such as "Mo-Fr 09:00-18:00; PH off"
  #|  <date and time>  local time, such as "2026-12-28 10:30"
  #|  [holidays...]    public holidays, such as 2027-01-01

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
fn main {
  // The first argument is the program itself.
  if run(@env.args()[1:]) is Err(message) {
    println(message)
  }
}
