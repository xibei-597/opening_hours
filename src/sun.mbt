///|
const RADIANS : Double = 0.017453292519943295

///|
/// Compute sun events for a position, to be used as `Context::new(sun=...)`.
///
/// Latitude is positive to the north and longitude to the east, in degrees.
/// `utc_offset` gives the difference between local_minutes time and UTC in minutes,
/// for instance `_ => 480` in China; it receives the date so that daylight
/// saving time can be taken into account.
///
/// Uses the NOAA solar equations, whose error is about a minute away from
/// polar regions; seconds are dropped. Dawn and dusk are the limits of civil twilight, when the sun
/// is 6 degrees below the horizon.
pub fn sun_at(
  latitude~ : Double,
  longitude~ : Double,
  utc_offset~ : (Date) -> Int32,
) -> (Date, SunEvent) -> Int32? {
  (date, event) => {
    let (altitude, side) = match event {
      Dawn => (-6.0, -1.0)
      Sunrise => (-0.833, -1.0)
      Sunset => (-0.833, 1.0)
      Dusk => (-6.0, 1.0)
    }
    // The position of the sun depends on the time that is looked for: start
    // with solar noon, then refine.
    let mut minutes = 720.0 - 4.0 * longitude
    for _ in 0..<3 {
      let (declination, equation_of_time) = sun_position(date, minutes)
      let cos_angle = (
          @math.sin(altitude * RADIANS) -
          @math.sin(latitude * RADIANS) * @math.sin(declination)
        ) /
        (@math.cos(latitude * RADIANS) * @math.cos(declination))
      if cos_angle.abs() > 1.0 || cos_angle.is_nan() {
        return None
      }
      let angle = @math.acos(cos_angle) / RADIANS
      minutes = 720.0 - 4.0 * longitude - equation_of_time + side * 4.0 * angle
    }
    let local_minutes = minutes.floor().to_int() + utc_offset(date)
    // Before midnight for the previous day.
    Some(@cmp.maximum(local_minutes, 0))
  }
}

///|
/// Declination in radians, and equation of time in minutes.
fn sun_position(date : Date, utc_minutes : Double) -> (Double, Double) {
  // Julian centuries since 2000-01-01 12:00.
  let days = (date.days - 10957).to_double() - 0.5 + utc_minutes / 1440.0
  let t = days / 36525.0
  let mean_longitude = (280.46646 + t * (36000.76983 + t * 0.0003032)) * RADIANS
  let mean_anomaly = (357.52911 + t * (35999.05029 - 0.0001537 * t)) * RADIANS
  let eccentricity = 0.016708634 - t * (0.000042037 + 0.0000001267 * t)
  let center = @math.sin(mean_anomaly) *
    (1.914602 - t * (0.004817 + 0.000014 * t)) +
    @math.sin(2.0 * mean_anomaly) * (0.019993 - 0.000101 * t) +
    @math.sin(3.0 * mean_anomaly) * 0.000289
  let node = (125.04 - 1934.136 * t) * RADIANS
  let longitude = mean_longitude +
    (center - 0.00569 - 0.00478 * @math.sin(node)) * RADIANS
  let obliquity = (23.439291 - 0.0130042 * t + 0.00256 * @math.cos(node)) *
    RADIANS
  let declination = @math.asin(@math.sin(obliquity) * @math.sin(longitude))
  let y = @math.tan(obliquity / 2.0)
  let y = y * y
  let e = eccentricity
  let equation_of_time = 4.0 /
    RADIANS *
    (
      y * @math.sin(2.0 * mean_longitude) -
      2.0 * e * @math.sin(mean_anomaly) +
      4.0 * e * y * @math.sin(mean_anomaly) * @math.cos(2.0 * mean_longitude) -
      0.5 * y * y * @math.sin(4.0 * mean_longitude) -
      1.25 * e * e * @math.sin(2.0 * mean_anomaly)
    )
  (declination, equation_of_time)
}
