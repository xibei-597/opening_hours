///|
test "a week with a holiday" {
  guard! run([
      "Mo-Fr 09:00-12:00,13:00-18:00; Sa 10:00-14:00; PH off", "2026-12-28 10:30",
      "2027-01-01",
    ])
    is Ok(text)
  inspect(
    text,
    content=(
      #|rules:  Mo-Fr 09:00-12:00,13:00-18:00; Sa 10:00-14:00; PH closed
      #|state:  open
      #|until:  2026-12-28 12:00 (Mo)
      #|
      #|2026-12-28 Mo  09:00-12:00 open, 13:00-18:00 open
      #|2026-12-29 Tu  09:00-12:00 open, 13:00-18:00 open
      #|2026-12-30 We  09:00-12:00 open, 13:00-18:00 open
      #|2026-12-31 Th  09:00-12:00 open, 13:00-18:00 open
      #|2027-01-01 Fr  closed
      #|2027-01-02 Sa  10:00-14:00 open
      #|2027-01-03 Su  closed
    ),
  )
}

///|
test "sunset depends on the position" {
  let expression = "sunrise-sunset"
  let now = "2026-12-28 10:30"
  guard! run([expression, now]) is Ok(default)
  assert_true(default.contains("until:  2026-12-28 19:00 (Mo)"))
  guard! run(["--position=31.23,121.47", "--utc-offset=+8", expression, now])
    is Ok(shanghai)
  assert_true(shanghai.contains("until:  2026-12-28 16:59 (Mo)"))
}

///|
test "a place that never closes" {
  guard! run(["24/7", "2026-12-28 10:30"]) is Ok(text)
  assert_true(text.contains("until:  forever"))
}

///|
test "arguments that are not valid" {
  let now = "2026-12-28 10:30"
  let cases : Array[(Array[String], String)] = [
    ([], usage),
    (["24/7"], usage),
    (["check"], usage),
    (["24/7", "tomorrow"], "invalid date and time: tomorrow"),
    (["24/7", now, "2027-02-30"], "invalid date: 2027-02-30"),
    (
      ["--position=91,0", "--utc-offset=1", "24/7", now],
      "invalid position: 91,0",
    ),
    (["--position=1", "--utc-offset=1", "24/7", now], "invalid position: 1"),
    (["--position=1,2", "--utc-offset=x", "24/7", now], "invalid UTC offset: x"),
    (
      ["--position=1,2", "24/7", now],
      "--position and --utc-offset must be given together",
    ),
    (["--verbose", "24/7", now], "unknown option: --verbose\n\n\{usage}"),
  ]
  for item in cases {
    let (args, message) = item
    guard run(args) is Err(actual) else { fail("accepted: \{args.join(" ")}") }
    assert_eq(actual, message)
  }
  guard! run(["Mo-Fr 09:00-18:00 tomorrow", now]) is Err(message)
  assert_true(message.has_prefix("syntax error at offset 18"))
}

///|
test "check many expressions" {
  let (text, valid) = check([
    "Mo-Fr 09:00-18:00", "mo-fr 9:00-18:00", "Mo-Fr 09:00-18:00 tomorrow",
  ])
  assert_false(valid)
  inspect(
    text,
    content=(
      #|ok       Mo-Fr 09:00-18:00
      #|warning  mo-fr 9:00-18:00
      #|         "mo" at offset 0 should be capitalized
      #|         "fr" at offset 3 should be capitalized
      #|         write: Mo-Fr 09:00-18:00
      #|error    Mo-Fr 09:00-18:00 tomorrow
      #|         syntax error at offset 18: expected "/" or "open", "closed" or "unknown" or """ or ";" or "," or "||" or the end
      #|3 checked, 1 to rewrite, 1 rejected
    ),
  )
  let (_, valid) = check(["24/7", "mo 9:00-18:00"])
  assert_true(valid)
}
