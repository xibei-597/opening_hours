///|
/// Schedule of a day without its plain closed hours.
fn describe(hours : @opening_hours.OpeningHours, date : String) -> String {
  hours
  .schedule_at(@opening_hours.Date::parse(date).unwrap())
  .filter(range => range.kind != Closed || range.comment != "")
  .map(range => range.to_string())
  .join(", ")
}

///|
/// Evaluate every case and list the ones that fail.
fn failures(
  cases : Array[(String, String, String)],
  answer : (@opening_hours.OpeningHours, String) -> String,
  context~ : @opening_hours.Context = @opening_hours.Context::new(),
) -> String raise {
  let wrong = []
  for item in cases {
    let (at, expression, expected) = item
    let actual = answer(
      @opening_hours.OpeningHours::parse(expression, context~),
      at,
    )
    if actual != expected {
      wrong.push("\{at} \{expression}\n  \{expected}\n  \{actual}")
    }
  }
  wrong.join("\n")
}

///|
test "upstream: schedules" {
  inspect(failures(schedule_cases, describe), content="")
}

///|
test "upstream: sun events" {
  // Summer time all along: the cases are in June.
  let sun = @opening_hours.sun_at(latitude=48.87, longitude=2.29, utc_offset=_ => {
    120
  })
  inspect(
    failures(sun_cases, describe, context=@opening_hours.Context::new(sun~)),
    content="",
  )
}

///|
test "upstream: states" {
  inspect(
    failures(state_cases, (hours, at) => {
      hours.state(@opening_hours.DateTime::parse(at).unwrap()).kind.to_string()
    }),
    content="",
  )
}

///|
test "upstream: next change" {
  inspect(
    failures(next_change_cases, (hours, at) => {
      match hours.next_change(@opening_hours.DateTime::parse(at).unwrap()) {
        Some(change) => change.to_string()
        None => "never"
      }
    }),
    content="",
  )
}

///|
test "upstream: valid expressions" {
  for expression in valid_expressions {
    let (_, warnings) = @opening_hours.Expression::parse_with_warnings(
      expression,
    )
    assert_eq(warnings.length(), 0)
  }
}

///|
test "upstream: invalid expressions" {
  for item in invalid_expressions {
    let (expression, expected) = item
    let actual = try @opening_hours.Expression::parse(expression) catch {
      Syntax(..) => "Syntax"
      Invalid(reason~, ..) =>
        match reason {
          InvertedYearRange(..) => "InvertedYearRange"
          InvertedWeekRange(..) => "InvertedWeekRange"
          WeekStepTooLarge(_) => "Overflow"
          TimeOutOfRange => "InvalidExtendedTime"
          EasterToDayNumber => "EasterToDayNumber"
        }
    } noraise {
      _ => "accepted"
    }
    assert_eq("\{expression}: \{actual}", "\{expression}: \{expected}")
  }
}

///|
test "upstream: warnings" {
  for item in warning_cases {
    let (expression, expected) = item
    let (_, warnings) = @opening_hours.Expression::parse_with_warnings(
      expression,
    )
    let names = warnings.map(warning => {
      match warning {
        ShouldBeCapitalized(..) => "ShouldBeCapitalized"
        ShouldBeLowercase(..) => "ShouldBeLowercase"
      }
    })
    names.dedup()
    assert_eq("\{expression}: \{names.join(" ")}", "\{expression}: \{expected}")
  }
}
