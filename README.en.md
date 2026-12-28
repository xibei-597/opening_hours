# opening_hours

A MoonBit library to parse and evaluate [OpenStreetMap `opening_hours`](https://wiki.openstreetmap.org/wiki/Key:opening_hours) expressions, such as `Mo-Fr 09:00-18:00; PH off`. [中文](README.md)

```sh
moon add xibei-597/opening_hours
```

Then import `"xibei-597/opening_hours"` in the `moon.pkg` of the package that uses it:

```moonbit
let shop = @opening_hours.OpeningHours::parse("Mo-Fr 09:00-18:00; We off")
let monday_evening = @opening_hours.DateTime::parse("2026-12-28 20:30").unwrap()

shop.is_open(monday_evening)     // false
shop.next_change(monday_evening) // Some(2026-12-29 09:00)
```

Holidays and sun events are given through a `Context`; see `HolidayCalendar` and `sun_at`. To try an expression from the command line:

```sh
git clone https://github.com/xibei-597/opening_hours.git
cd opening_hours
moon run src/cmd/main -- "Mo-Fr 09:00-18:00; PH off" "2026-12-28 10:30" 2027-01-01
```

Sunrise and sunset are 07:00 and 19:00 unless a position (latitude, longitude) and an offset from UTC are given:

```sh
moon run src/cmd/main -- --position=31.23,121.47 --utc-offset=+8 "sunrise-sunset" "2026-12-28 10:30"
```

To check many expressions at once, with a recommended text for the ones that are not written as usual (the exit code is 1 if some cannot be read):

```sh
moon run src/cmd/main -- check "Mo-Fr 09:00-18:00" "mo-fr 9:00-18:00"
```

## Limits

- All times are local times; time zones and clock changes are left to the caller.
- No holiday data is included. Without a calendar, `PH` and `SH` never match.
- `18:00+` lasts until 24:00 and `10:00-18:00+` until 18:00. The step of `10:00-16:00/01:30` is parsed but not used for evaluation.
- A rule with a comment and no state, such as `Sa "by appointment"`, is open; write `Sa unknown "by appointment"` otherwise. opening_hours.js takes both as unknown.
- Only the years 1900 to 9999 are evaluated.

## Origin

Ported from [opening-hours-rs](https://github.com/remi-dupre/opening-hours-rs) 2.1.6 by Rémi Dupré and contributors (MIT OR Apache-2.0), see [NOTICE](NOTICE). Four behaviours differ on purpose:

- `||` fills every period left closed by the previous rules, instead of only applying on days that these rules leave entirely closed. opening_hours.js also works by period, but the results may differ on complex expressions.
- A single date that does not exist, such as `Feb 30`, never matches; it always matches in the original.
- Commas in a list of days may be followed by spaces. `Sa, Su 10:00-17:00` gives the same hours to both days, as in opening_hours.js, while the original reads two rules and opens all day on Saturday.
- A later rule keeps its hours after midnight. With `Mo-Th 06:00-01:00; Su 06:00-01:00`, Sunday night still covers the first hour of Monday, as in opening_hours.js; the original loses that hour because an earlier rule matches Monday.

`moon test` runs cases ported from that project, and compares random expressions with answers it computed (`scripts/golden/golden.py`).

## License

[Apache-2.0](LICENSE)
