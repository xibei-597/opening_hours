//! Evaluate expressions with opening-hours-rs, to be compared with this project.
//!
//! Input: moments on the first line, separated by commas, then one expression
//! per line. Output: see `golden.py`.

use std::io::Read;
use std::str::FromStr;
use std::sync::Arc;

use chrono::{Duration, NaiveDate, NaiveDateTime};
use compact_calendar::CompactCalendar;
use opening_hours::{Context, ContextHolidays, OpeningHours};

const FORMAT: &str = "%Y-%m-%d %H:%M";

// Keep in sync with `golden_context` in src/golden_test.mbt.
const PUBLIC_HOLIDAYS: [(i32, u32, u32); 8] = [
    (2024, 1, 1),
    (2024, 3, 29),
    (2024, 5, 1),
    (2024, 12, 25),
    (2025, 1, 1),
    (2025, 4, 18),
    (2026, 1, 1),
    (2026, 5, 1),
];

fn context() -> Context {
    let public: CompactCalendar = PUBLIC_HOLIDAYS
        .iter()
        .map(|&(y, m, d)| NaiveDate::from_ymd_opt(y, m, d).unwrap())
        .collect();
    let summer = NaiveDate::from_ymd_opt(2024, 7, 20).unwrap();
    let school: CompactCalendar = (0..14).map(|i| summer + Duration::days(i)).collect();
    Context::default().with_holidays(ContextHolidays::new(Arc::new(public), Arc::new(school)))
}

fn run() {
    let mut input = String::new();
    std::io::stdin().read_to_string(&mut input).unwrap();
    let mut lines = input.lines();
    let moments: Vec<NaiveDateTime> = lines
        .next()
        .unwrap()
        .split(',')
        .map(|text| NaiveDateTime::parse_from_str(text, FORMAT).unwrap())
        .collect();
    let context = context();

    for expression in lines {
        println!("> {expression}");
        let Ok(hours) = OpeningHours::from_str(expression) else {
            println!("error");
            continue;
        };
        let hours = hours.with_context(context.clone());
        for moment in &moments {
            let limit = *moment + Duration::days(1500);
            let states: Vec<String> = hours
                .iter_range(*moment, limit)
                .take(3)
                .map(|x| {
                    let end = x.range.end.format(FORMAT);
                    if x.comment.is_empty() {
                        format!("{} until {end}", x.kind)
                    } else {
                        format!("{} \"{}\" until {end}", x.kind, x.comment)
                    }
                })
                .collect();
            println!("{}: {}", moment.format(FORMAT), states.join(", "));
        }
    }
}

fn main() {
    // Some expressions need a deep recursion.
    std::thread::Builder::new()
        .stack_size(1 << 28)
        .spawn(run)
        .unwrap()
        .join()
        .unwrap();
}
