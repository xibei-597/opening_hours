///|
test "bench: next change" (b : @bench.T) {
  let from = @opening_hours.DateTime::parse("2026-12-28 10:30").unwrap()
  let cases = [
    ("few hours away", "Mo-Fr 09:00-18:00; Sa 10:00-14:00; PH off"),
    ("months away", "Jun-Aug Sa-Su 10:00-18:00"),
    ("years away", "Feb 29 Mo 10:00-12:00"),
    ("never, but no rule tells", "02:00-00:30, 08:00-05:59; Dec 25-26 Mo-Fr"),
  ]
  for item in cases {
    let (name, expression) = item
    let hours = @opening_hours.OpeningHours::parse(expression)
    b.bench(name~, () => b.keep(hours.next_change(from)))
  }
}
