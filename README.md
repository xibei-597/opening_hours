# opening_hours

用 MoonBit 编写的 [OpenStreetMap `opening_hours`](https://wiki.openstreetmap.org/wiki/Key:opening_hours) 营业时间规则解析与计算库。[English](README.en.md)

给它一条规则，例如 `Mo-Fr 09:00-18:00; Sa 10:00-14:00; PH off`，它可以回答：

- 某个时刻是营业、休息，还是不确定；
- 当前状态会持续到什么时候；
- 某一天、某一段时间内的完整时间表；
- 规则写得对不对，错在哪个位置。

库本身只依赖 MoonBit 标准库，可以编译到 wasm、wasm-gc、js 和 native。

## 安装

```sh
moon add xibei-597/opening_hours
```

然后在要使用它的包的 `moon.pkg` 里引入：

```
import {
  "xibei-597/opening_hours",
}
```

## 使用

```moonbit
fn main {
  let shop = @opening_hours.OpeningHours::parse("Mo-Fr 09:00-18:00; We off") catch {
    error => {
      println(error) // 写错的规则会说明错在哪个位置
      return
    }
  }
  let monday_evening = @opening_hours.DateTime::parse("2026-12-28 20:30").unwrap()
  println(shop.is_open(monday_evening)) // false
  if shop.next_change(monday_evening) is Some(time) {
    println(time) // 2026-12-29 09:00
  }
}
```

`shop.schedule_at(monday_evening.date)` 返回当天从 00:00 到 24:00 的各个时段。

规则本身不包含节假日和日出日落时间，需要通过 `Context` 提供：

```moonbit
let context = @opening_hours.Context::new(
  // 每行一个日期，# 之后是注释
  public_holidays=@opening_hours.HolidayCalendar::parse("2027-01-01 # 元旦").unwrap(),
  // 上海的日出日落，时区为 UTC+8
  sun=@opening_hours.sun_at(latitude=31.23, longitude=121.47, utc_offset=_ => 480),
)
let park = @opening_hours.OpeningHours::parse("sunrise-sunset; PH off", context~)
```

## 命令行示例

需要先安装 [MoonBit 工具链](https://www.moonbitlang.cn/download/)，再下载本仓库：

```sh
git clone https://github.com/xibei-597/opening_hours.git
cd opening_hours
```

```console
$ moon run src/cmd/main -- "Mo-Fr 09:00-12:00,13:00-18:00; Sa 10:00-14:00; PH off" "2026-12-28 10:30" 2027-01-01
rules:  Mo-Fr 09:00-12:00,13:00-18:00; Sa 10:00-14:00; PH closed
state:  open
until:  2026-12-28 12:00 (Mo)

2026-12-28 Mo  09:00-12:00 open, 13:00-18:00 open
2026-12-29 Tu  09:00-12:00 open, 13:00-18:00 open
2026-12-30 We  09:00-12:00 open, 13:00-18:00 open
2026-12-31 Th  09:00-12:00 open, 13:00-18:00 open
2027-01-01 Fr  closed
2027-01-02 Sa  10:00-14:00 open
2027-01-03 Su  closed
```

规则里有日出、日落时，可以用 `--position` 给出纬度和经度，用 `--utc-offset` 给出当地时间比 UTC 早几小时，两个要一起写。不给时按 7:00 日出、19:00 日落计算：

```sh
$ moon run src/cmd/main -- --position=31.23,121.47 --utc-offset=+8 "sunrise-sunset" "2026-12-28 10:30"
rules:  sunrise-sunset
state:  open
until:  2026-12-28 16:59 (Mo)
```

`check` 用来批量检查规则。写错的会指出位置，能读懂但写法不规范的会给出推荐写法；只要有写错的，退出码就是 1：

```console
$ moon run src/cmd/main -- check "Mo-Fr 09:00-18:00" "mo-fr 9:00-18:00" "Mo-Fr 09:00-18:00 tomorrow"
ok       Mo-Fr 09:00-18:00
warning  mo-fr 9:00-18:00
         "mo" at offset 0 should be capitalized
         "fr" at offset 3 should be capitalized
         write: Mo-Fr 09:00-18:00
error    Mo-Fr 09:00-18:00 tomorrow
         syntax error at offset 18: expected "/" or "open", "closed" or "unknown" or """ or ";" or "," or "||" or the end
3 checked, 1 to rewrite, 1 rejected
```

## 支持的语法

| 类别 | 例子 |
| --- | --- |
| 时间 | `09:00-18:00`、跨午夜 `20:00-02:00`、`18:00+`、`(sunset-01:00)-22:00` |
| 星期 | `Mo-Fr`、每月第一个和最后一个周日 `Su[1,-1]`、`Fr[1] +1 day` |
| 节假日 | `PH off`、`SH`、节前一天 `PH -1 day` |
| 日期 | `Dec 24-Jan 02`、`Jun-Aug`、`easter -2 days`、`Oct Su[-1]-Mar Su[-1]` |
| 周和年 | `week 01-53/2`、`2026-2030`、`2026+` |
| 状态 | `open`、`closed` / `off`、`unknown`、注释 `"电话预约"` |
| 组合 | `;` 覆盖，`,` 追加，`\|\|` 兜底 |

## 限制

- 时刻都是当地时间，库不处理时区和夏令时切换。
- 不内置任何国家的节假日数据；没有提供日历时，`PH` 和 `SH` 不匹配任何日期。
- `18:00+` 按营业到 24:00 计算，`10:00-18:00+` 按营业到 18:00 计算，加号会保留在语法树中。
- 只有注释、没有写状态的规则按营业计算，例如 `Sa "电话预约"`；要表示不确定，请写 `Sa unknown "电话预约"`。opening_hours.js 会把前一种也当成不确定。
- `10:00-16:00/01:30` 中的间隔会被解析，但计算时视为整段营业。
- 只计算 1900 年到 9999 年，范围之外一律视为休息。
- 极昼极夜期间，缺失的日出日落按北半球的季节推断。

## 工作原理

1. `parser.mbt` 用带回溯的递归下降把文本变成语法树（`ast.mbt`），并记录走得最远的位置，用于报错。`format.mbt` 把语法树写回规范文本。
2. `schedule.mbt` 和 `opening_hours.mbt` 依次应用每条规则，得到某一天的时间表。
3. `next_change` 不逐分钟尝试：每个日期选择器（`day_filter.mbt`）都能说明“在哪天之前结果肯定不变”，因此可以直接跳过几个月甚至几年。
4. 有些规则永远不会变化，但从单条规则看不出来，例如 `02:00-00:30, 08:00-05:59`。公历每 400 年重复一次，所以搜索满一个周期没有变化就可以停止（`horizon.mbt`）。含复活节的规则周期太长，会一直搜索到 9999 年。

## 测试

```sh
moon test
```

- 从 opening-hours-rs 移植的测试用例（`upstream_data_test.mbt`）。
- 对照测试：300 条随机规则，与 opening-hours-rs 的计算结果逐条比较（`golden_data_test.mbt`）。同一批规则还用来检查规范文本的含义不变，以及 `next_change` 与逐日扫描一致。
- 真实数据：OpenStreetMap 上的 160 条规则，在四个不同的热门程度各取连续 40 条（`osm_values_test.mbt`）。除 `Sa-Su 01:35` 只写了一个时间外，都能解析。

对照数据可以换种子、加数量重新生成，需要 Python 3 和 Cargo：

```sh
python3 scripts/golden/golden.py 2000 42
moon test
```

## 来源与差异

本项目移植自 Rémi Dupré 等人的 [opening-hours-rs](https://github.com/remi-dupre/opening-hours-rs) 2.1.6（MIT OR Apache-2.0），详见 [NOTICE](NOTICE)。

与原项目的行为差异：

- `||` 按时段兜底。`10:00-12:00 || unknown` 在 10 点前和 12 点后是 `unknown`；原项目只要前面的规则在当天留下任何非休息时段，就不再使用兜底规则。对这个例子，这里的结果与 [opening_hours.js](https://github.com/opening-hours/opening_hours.js) 一致；更复杂的组合可能不同。
- 不存在的单个日期（如 `Feb 30`）永远不匹配；原项目会把 `Feb 30` 当成一直匹配。
- 日期列表的逗号后面可以有空格。`Sa, Su 10:00-17:00` 表示周六、周日都是 10 点到 17 点；原项目会拆成两条规则，认为周六全天营业。这里与 opening_hours.js 一致。
- 后一条规则跨过午夜的时段不会丢失。`Mo-Th 06:00-01:00; Su 06:00-01:00` 在周一 0 点到 1 点仍算周日的营业时间；原项目只要周一匹配了前面的规则，就会漏掉这一小时。这里与 opening_hours.js 一致。

没有移植的部分：内置的各国节假日、根据坐标推断时区和国家、规则化简（`normalize`）。

## 许可证

[Apache-2.0](LICENSE)
