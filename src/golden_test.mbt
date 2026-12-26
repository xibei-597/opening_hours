///|
/// Keep in sync with scripts/golden/reference/src/main.rs.
fn golden_context() -> @opening_hours.Context {
  let public_holidays = @opening_hours.HolidayCalendar::parse(
    (
      #|2024-01-01
      #|2024-03-29
      #|2024-05-01
      #|2024-12-25
      #|2025-01-01
      #|2025-04-18
      #|2026-01-01
      #|2026-05-01
    ),
  ).unwrap()
  let summer = @opening_hours.Date::from_ymd(2024, 7, 20).unwrap()
  let school_holidays = @opening_hours.HolidayCalendar::from_dates(
    Array::makei(14, i => summer.add_days(i)),
  )
  @opening_hours.Context::new(public_holidays~, school_holidays~)
}

///|
/// Call `check` with every expression and its expected answers.
fn each_golden(check : (String, Array[String]) -> Unit raise) -> Unit raise {
  let mut expression = ""
  let mut answers = []
  for line in golden_data.split("\n") {
    if line.has_prefix("> ") {
      if expression != "" {
        check(expression, answers)
      }
      expression = line[2:].to_owned()
      answers = []
    } else {
      answers.push(line.to_owned())
    }
  }
  check(expression, answers)
}

///|
test "same answers as opening-hours-rs" {
  let context = golden_context()
  let wrong = []
  each_golden((expression, answers) => {
    let hours = @opening_hours.OpeningHours::parse(expression, context~) catch {
      _ => {
        if answers != ["error"] {
          wrong.push("\{expression}: rejected")
        }
        return
      }
    }
    for answer in answers {
      guard answer.split(": ").collect() is [moment, ..] &&
        @opening_hours.DateTime::parse(moment.to_owned()) is Some(from) else {
        wrong.push("\{expression}: should be rejected")
        return
      }
      let states = hours
        .intervals(from, from.add_minutes(1500 * 1440))
        .take(3)
        .map(x => "\{x.state} until \{x.end}")
        .collect()
      let actual = "\{from}: \{states.join(", ")}"
      if actual != answer {
        wrong.push("\{expression}\n  expected \{answer}\n  got      \{actual}")
      }
    }
  })
  inspect(wrong.join("\n"), content="")
}

///|
test "canonical text means the same thing" {
  let context = golden_context()
  let from = @opening_hours.DateTime::parse("2024-02-10 00:00").unwrap()
  let to = @opening_hours.DateTime::parse("2026-06-10 00:00").unwrap()
  let wrong = []
  each_golden((expression, _) => {
    let hours = @opening_hours.OpeningHours::parse(expression, context~) catch {
      _ => return
    }
    let text = hours.to_string()
    let again = @opening_hours.OpeningHours::parse(text, context~)
    if again.to_string() != text ||
      again.intervals(from, to).take(40).collect() !=
      hours.intervals(from, to).take(40).collect() {
      wrong.push("\{expression} => \{text}")
    }
  })
  inspect(wrong.join("\n"), content="")
}

///|
test "next_change agrees with a scan of every day" {
  let context = golden_context()
  let from = @opening_hours.DateTime::parse("2024-02-10 10:00").unwrap()
  let wrong = []
  each_golden((expression, _) => {
    let hours = @opening_hours.OpeningHours::parse(expression, context~) catch {
      _ => return
    }
    let state = hours.state(from)
    let limit = from.add_minutes(500 * 1440)
    let mut expected = None
    for i = 0; i < 500 && expected is None; i = i + 1 {
      let date = from.date.add_days(i)
      for range in hours.schedule_at(date) {
        let start = date_minutes(date, range.start)
        if start > from &&
          (range.kind != state.kind || range.comment != state.comment) {
          expected = Some(start)
          break
        }
      }
    }
    let actual = hours.next_change(from).filter(at => at < limit)
    if actual != expected.filter(at => at < limit) {
      wrong.push(expression)
    }
  })
  inspect(wrong.join("\n"), content="")
}

///|
fn date_minutes(
  date : @opening_hours.Date,
  minutes : Int32,
) -> @opening_hours.DateTime {
  @opening_hours.DateTime::new(date, 0, 0).unwrap().add_minutes(minutes)
}
