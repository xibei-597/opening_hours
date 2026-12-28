#!/usr/bin/env python3
"""Generate src/golden_data_test.mbt: random expressions with the answers of
opening-hours-rs, which `moon test` compares with the ones of this project.

    python3 scripts/golden/golden.py              # what is committed
    python3 scripts/golden/golden.py 6000 1234    # more expressions, other seed

Needs Python 3 and Cargo. Do not commit the output of a large run.
"""

import random
import re
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
OUTPUT = HERE.parent.parent / "src" / "golden_data_test.mbt"

WEEKDAYS = "Mo Tu We Th Fr Sa Su".split()
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()


class Generator:
    def __init__(self, seed):
        self.random = random.Random(seed)
        self.overnight = True

    def maybe(self, probability):
        return self.random.random() < probability

    def pick(self, choices):
        return self.random.choice(choices)

    def int(self, low, high):
        return self.random.randint(low, high)

    # Times

    def clock(self, max_hour=23):
        return f"{self.int(0, max_hour):02}:{self.pick([0, 0, 30, 15, 59]):02}"

    def time(self, max_hour=23):
        if self.maybe(0.88):
            return self.clock(max_hour)
        event = self.pick(["dawn", "sunrise", "sunset", "dusk"])
        if self.maybe(0.6):
            return event
        return f"({event}{self.pick('+-')}{self.clock(3)})"

    def span(self):
        if not self.overnight:
            start, end = sorted((self.clock(), self.clock()))
            return f"{start}-{end if start < end else '24:00'}"
        start = self.time()
        if self.maybe(0.05):
            return start + "+"
        return f"{start}-{self.time(26)}" + ("+" if self.maybe(0.05) else "")

    def times(self):
        spans = [self.span() for _ in range(self.pick([1, 1, 1, 2, 3]))]
        return self.pick([",", ",", ", "]).join(spans)

    # Days of the week

    def day_offset(self):
        return self.pick([""] * 6 + [" +1 day", " -2 days", " +5 days"])

    def weekday(self):
        x = self.random.random()
        if x < 0.12:
            return "PH" + self.day_offset()
        if x < 0.16:
            return "SH"
        day = self.pick(WEEKDAYS)
        if x < 0.35:
            nth = self.pick(["1", "2", "-1", "2-4", "1,3", "5", "-2", "1,-1"])
            return f"{day}[{nth}]" + self.day_offset()
        if x < 0.7:
            return f"{day}-{self.pick(WEEKDAYS)}"
        return day

    def weekdays(self):
        days = [self.weekday() for _ in range(self.pick([1, 1, 2, 3]))]
        # The grammar only allows holidays on one side.
        days.sort(key=lambda day: day[:2] in ("PH", "SH"))
        return ",".join(days)

    # Dates

    def date(self, with_year):
        year = f"{self.int(2023, 2027)} " if with_year else ""
        x = self.random.random()
        if x < 0.12:
            return year + "easter"
        month = self.pick(MONTHS)
        if x < 0.25:
            nth = self.pick([1, 2, -1, 4])
            return f"{year}{month} {self.pick(WEEKDAYS)}[{nth}]"
        return f"{year}{month} {self.int(1, 28)}"

    def date_offset(self):
        return self.pick([""] * 7 + [" +2 days", " -3 days", "+Su", "-Mo"])

    def monthday(self):
        x = self.random.random()
        with_year = self.maybe(0.25)
        if x < 0.35:
            year = f"{self.int(2023, 2027)} " if with_year else ""
            end = "-" + self.pick(MONTHS) if self.maybe(0.6) else ""
            return year + self.pick(MONTHS) + end
        if x < 0.5:
            return self.date(with_year) + self.date_offset()
        if x < 0.55:
            return self.date(with_year) + "+"
        if x < 0.62:
            return f"{self.pick(MONTHS)} {self.int(1, 28)}-{self.int(1, 28):02}"
        start = self.date(with_year) + self.date_offset()
        end = self.date(with_year and self.maybe(0.8)) + self.date_offset()
        return f"{start}-{end}"

    def years(self):
        start = self.int(2020, 2027)
        x = self.random.random()
        if x < 0.5:
            return f"{start}"
        if x < 0.65:
            return f"{start}+"
        if x < 0.85:
            return f"{start}-{start + self.int(1, 8)}"
        return f"{start}-{start + self.int(3, 9)}/{self.int(2, 3)}"

    def weeks(self):
        start = self.int(1, 53)
        end = self.int(start, 53)
        x = self.random.random()
        if x < 0.4 or start == end:
            return f"week {start:02}"
        if x < 0.8 or end - start < 4:
            return f"week {start:02}-{end:02}"
        return f"week {start:02}-{end:02}/{self.int(2, 4)}"

    # Rules

    def rule(self):
        if self.maybe(0.03):
            parts = ["24/7"]
        else:
            parts = []
            if self.maybe(0.1):
                parts.append(self.years())
            if self.maybe(0.33):
                count = self.pick([1, 1, 2])
                parts.append(",".join(self.monthday() for _ in range(count)))
            if self.maybe(0.12):
                parts.append(self.weeks())
            if self.maybe(0.55):
                parts.append(self.weekdays())
            if self.maybe(0.75) or not parts:
                parts.append(self.times())
        parts += self.pick(
            [[]] * 9 + [["off"], ["closed"], ["open"], ["unknown"]]
        )
        if self.maybe(0.07):
            parts.append(self.pick(['"call us"', '"按预约"']))
        return " ".join(parts)

    def expression(self):
        # "||" is left out, see "Origin" in README.en.md. The other differences
        # listed there are avoided below.
        rule = result = self.rule()
        for _ in range(self.pick([0, 0, 1, 1, 2, 3])):
            separator = self.pick(["; ", "; ", "; ", ", "])
            if not re.search('[:"]|/7|off|closed|open|unknown', rule):
                # The comma after "Sa" in "Sa, Su 10:00-17:00" is also read in
                # another way.
                separator = "; "
            # What a rule after ";" does with the hours after midnight is one of
            # the differences.
            self.overnight = separator != "; "
            rule = self.rule()
            self.overnight = True
            result += separator + rule
        return result

    def moment(self):
        day = f"{self.int(1, 12):02}-{self.int(1, 28):02}"
        return f"{self.int(2023, 2027)}-{day} {self.clock()}"


def main():
    count = int(sys.argv[1]) if len(sys.argv) > 1 else 300
    seed = int(sys.argv[2]) if len(sys.argv) > 2 else 2026
    generator = Generator(seed)
    moments = ["2024-02-29 12:00", "2024-12-31 23:30"]
    moments += [generator.moment() for _ in range(3)]
    expressions = dict.fromkeys(generator.expression() for _ in range(count))
    answers = subprocess.run(
        ["cargo", "run", "--release", "--quiet"],
        cwd=HERE / "reference",
        input="\n".join([",".join(moments), *expressions]),
        stdout=subprocess.PIPE,
        encoding="utf-8",
        check=True,
    ).stdout
    lines = [
        "// Generated by scripts/golden/golden.py, do not edit.",
        "",
        "///|",
        "let golden_data : String =",
        *(f"  #|{line}" for line in answers.splitlines()),
    ]
    OUTPUT.write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
