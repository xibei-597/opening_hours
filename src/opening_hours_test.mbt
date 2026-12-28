///|
fn at(text : String) -> @opening_hours.DateTime {
  @opening_hours.DateTime::parse(text).unwrap()
}

///|
test "dates" {
  inspect(
    @opening_hours.Date::parse("2024-02-29").unwrap().weekday(),
    content="Th",
  )
  assert_true(@opening_hours.Date::parse("2023-02-29") is None)
  assert_true(@opening_hours.Date::parse("2100-02-29") is None)
  assert_true(@opening_hours.Date::parse("2024-13-01") is None)
  assert_true(@opening_hours.Date::parse("24-01-01") is None)
  assert_true(@opening_hours.DateTime::parse("2024-01-01 24:00") is None)
  assert_true(@opening_hours.DateTime::parse("2024-01-01") is None)
  inspect(at("2024-12-31 23:30").add_minutes(45), content="2025-01-01 00:15")
  inspect(at("2025-01-01 00:15").add_minutes(-45), content="2024-12-31 23:30")
  // Every day of four centuries goes back and forth.
  let mut date = @opening_hours.Date::from_ymd(1900, 1, 1).unwrap()
  let mut weekday = 0
  while date.year() < 2301 {
    let (year, month, day) = date.ymd()
    assert_true(@opening_hours.Date::from_ymd(year, month, day) == Some(date))
    assert_eq(date.weekday().index(), weekday)
    date = date.add_days(1)
    weekday = (weekday + 1) % 7
  }
}

///|
test "overnight spans belong to the day when they start" {
  let bar = @opening_hours.OpeningHours::parse("Fr-Sa 20:00-02:00")
  // 2026-12-27 is a Sunday.
  inspect(bar.is_open(at("2026-12-27 01:59")), content="true")
  inspect(bar.is_open(at("2026-12-27 02:00")), content="false")
  inspect(bar.is_open(at("2026-12-27 21:00")), content="false")
  inspect(
    bar.next_change(at("2026-12-27 02:00")).unwrap(),
    content="2027-01-01 20:00",
  )
}

///|
test "holidays" {
  let public_holidays = @opening_hours.HolidayCalendar::parse(
    (
      #|# New Year
      #|2027-01-01
      #|
      #|2026-12-25 # Christmas
    ),
  ).unwrap()
  let context = @opening_hours.Context::new(public_holidays~)
  let hours = @opening_hours.OpeningHours::parse(
    "Mo-Fr 09:00-18:00; PH off; PH -1 day 09:00-12:00",
    context~,
  )
  inspect(hours.is_open(at("2026-12-24 11:00")), content="true")
  inspect(hours.is_open(at("2026-12-24 13:00")), content="false")
  inspect(hours.is_open(at("2026-12-25 11:00")), content="false")
  inspect(hours.is_open(at("2026-12-28 11:00")), content="true")
  assert_true(
    @opening_hours.HolidayCalendar::parse("2027-01-01\nsoon") is Err(2),
  )
}

///|
test "comments and unknown state" {
  let hours = @opening_hours.OpeningHours::parse(
    "Mo-Fr 09:00-18:00; Sa unknown \"电话预约\"",
  )
  // 2026-12-26 is a Saturday.
  inspect(
    hours.state(at("2026-12-26 10:00")),
    content="unknown \"电话预约\"",
  )
  assert_true(hours.is_unknown(at("2026-12-26 10:00")))
  assert_true(hours.is_closed(at("2026-12-27 10:00")))
}

///|
test "a fallback fills the hours left closed" {
  let hours = @opening_hours.OpeningHours::parse(
    "Mo-Fr 09:00-12:00 || Mo-Fr 08:00-14:00 unknown \"call us\"",
  )
  inspect(
    describe(hours, "2026-12-28"),
    content="08:00-09:00 unknown \"call us\", 09:00-12:00 open, 12:00-14:00 unknown \"call us\"",
  )
}

///|
test "a date that does not exist is never matched" {
  let hours = @opening_hours.OpeningHours::parse("Feb 30")
  assert_true(hours.next_change(at("2024-01-01 00:00")) is None)
}

///|
test "intervals are cut to the requested period" {
  let hours = @opening_hours.OpeningHours::parse(
    "Mo-Fr 09:00-12:00,13:00-18:00",
  )
  inspect(
    hours
    .intervals(at("2026-12-28 10:00"), at("2026-12-28 15:00"))
    .map(x => x.to_string())
    .join("\n"),
    content=(
      #|2026-12-28 10:00 -> 2026-12-28 12:00 open
      #|2026-12-28 12:00 -> 2026-12-28 13:00 closed
      #|2026-12-28 13:00 -> 2026-12-28 15:00 open
    ),
  )
  let nothing = hours.intervals(at("2026-12-28 10:00"), at("2026-12-28 10:00"))
  assert_true(nothing.next() is None)
}

///|
test "canonical text" {
  let cases = [
    ("mo-fr 9:00-18:00 OPEN;PH OFF", "Mo-Fr 09:00-18:00; PH closed"),
    ("12:00-14:00/00:30", "12:00-14:00/30"),
    ("1975-1975/7", "1975"),
    ("Jun 7+Tu", "Jun 07+Tu"),
    ("(sunrise-00:10)-(sunset+01:15)", "(sunrise-00:10)-(sunset+01:15)"),
  ]
  for item in cases {
    assert_eq(@opening_hours.Expression::parse(item.0).to_string(), item.1)
  }
}

///|
test "errors tell where the problem is" {
  let message = expression => {
    try @opening_hours.Expression::parse(expression) catch {
      error => error.to_string()
    } noraise {
      _ => "accepted"
    }
  }
  inspect(
    message("2030-2020"),
    content="invalid expression at offset 0: year range ends before it starts (2030-2020)",
  )
  inspect(
    message("Mo-Fr 09:00-18:00 tomorrow"),
    content="syntax error at offset 18: expected \"/\" or \"open\", \"closed\" or \"unknown\" or \"\"\" or \";\" or \",\" or \"||\" or the end",
  )
  assert_true(message("").has_prefix("syntax error at offset 0"))
}

///|
test "sun near the poles" {
  // Longyearbyen: midnight sun in June, polar night in December.
  let sun = @opening_hours.sun_at(latitude=78.22, longitude=15.65, utc_offset=_ => {
    60
  })
  let hours = @opening_hours.OpeningHours::parse(
    "sunrise-sunset",
    context=@opening_hours.Context::new(sun~),
  )
  inspect(describe(hours, "2026-06-21"), content="00:00-24:00 open")
  inspect(describe(hours, "2026-12-21"), content="")
}

///|
test "a list of days may have spaces after its commas" {
  let cases = [
    ("Sa, Su 10:00-17:00", "Sa,Su 10:00-17:00"),
    ("Mo, We-Fr, PH 10:00-17:00", "Mo,We-Fr,PH 10:00-17:00"),
    ("Su, PH off", "Su,PH closed"),
    ("Jan, Mar 10:00-17:00", "Jan,Mar 10:00-17:00"),
    // A state or times end the list.
    ("Sa open, Su 10:00-17:00", "Sa open, Su 10:00-17:00"),
    ("Mo-Fr 09:00-18:00, Sa 10:00-17:00", "Mo-Fr 09:00-18:00, Sa 10:00-17:00"),
  ]
  for item in cases {
    assert_eq(@opening_hours.Expression::parse(item.0).to_string(), item.1)
  }
  let hours = @opening_hours.OpeningHours::parse("Sa, Su 10:00-17:00")
  inspect(describe(hours, "2027-01-02"), content="10:00-17:00 open")
}

///|
test "hours after midnight are kept whatever the order of the rules" {
  // On Monday the first rule matches, and Sunday night is not over yet.
  let bar = @opening_hours.OpeningHours::parse(
    "Mo-Th 06:00-01:00; Fr-Sa 06:00-02:00; Su 06:00-01:00",
  )
  inspect(
    describe(bar, "2027-01-11"),
    content="00:00-01:00 open, 06:00-24:00 open",
  )
  // But a later rule that matches the day decides alone.
  let bar = @opening_hours.OpeningHours::parse("Fr 20:00-02:00; Sa off")
  inspect(describe(bar, "2027-01-09"), content="")
}
