//! Local-time formatting without a date/time crate.

/// Days since 1970-01-01 -> (year, month 1-12, day 1-31). Howard Hinnant's algorithm.
pub fn civil_from_days(z: i64) -> (i64, u32, u32) {
    let z = z + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (if m <= 2 { y + 1 } else { y }, m, d)
}

const MONTHS: [&str; 12] = [
    "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
];

/// "14:05" for today, "Yesterday", "12 Mar" this year, "12 Mar 2024" otherwise.
pub fn short_time(date: i64, now: i64, offset: i64) -> String {
    if date <= 0 {
        return String::new();
    }
    let (d, n) = (date + offset, now + offset);
    let (dday, nday) = (d.div_euclid(86_400), n.div_euclid(86_400));
    if dday == nday {
        let s = d.rem_euclid(86_400);
        return format!("{:02}:{:02}", s / 3600, s % 3600 / 60);
    }
    if dday == nday - 1 {
        return "Yesterday".into();
    }
    let (y, m, day) = civil_from_days(dday);
    let (ny, _, _) = civil_from_days(nday);
    if y == ny {
        format!("{day} {}", MONTHS[m as usize - 1])
    } else {
        format!("{day} {} {y}", MONTHS[m as usize - 1])
    }
}

pub fn clock(date: i64, offset: i64) -> String {
    let s = (date + offset).rem_euclid(86_400);
    format!("{:02}:{:02}", s / 3600, s % 3600 / 60)
}

pub fn now_unix() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

/// Seconds east of UTC for the machine's current zone (0 if unknown).
#[cfg(unix)]
pub fn local_offset(at: i64) -> i64 {
    use std::ffi::{c_char, c_int, c_long};
    #[repr(C)]
    struct Tm {
        sec: c_int,
        min: c_int,
        hour: c_int,
        mday: c_int,
        mon: c_int,
        year: c_int,
        wday: c_int,
        yday: c_int,
        isdst: c_int,
        gmtoff: c_long,
        zone: *const c_char,
    }
    extern "C" {
        fn localtime_r(t: *const i64, out: *mut Tm) -> *mut Tm;
    }
    let mut tm = std::mem::MaybeUninit::<Tm>::zeroed();
    let r = unsafe { localtime_r(&at, tm.as_mut_ptr()) };
    if r.is_null() {
        0
    } else {
        #[allow(clippy::unnecessary_cast)] // c_long is i32 on 32-bit unix
        unsafe {
            tm.assume_init().gmtoff as i64
        }
    }
}

#[cfg(windows)]
pub fn local_offset(_at: i64) -> i64 {
    #[repr(C)]
    struct SystemTime([u16; 8]);
    #[repr(C)]
    struct Tzi {
        bias: i32,
        standard_name: [u16; 32],
        standard_date: SystemTime,
        standard_bias: i32,
        daylight_name: [u16; 32],
        daylight_date: SystemTime,
        daylight_bias: i32,
    }
    #[link(name = "kernel32")]
    extern "system" {
        fn GetTimeZoneInformation(info: *mut Tzi) -> u32;
    }
    let mut tzi: Tzi = unsafe { std::mem::zeroed() };
    let r = unsafe { GetTimeZoneInformation(&mut tzi) };
    let extra = match r {
        1 => tzi.standard_bias,
        2 => tzi.daylight_bias,
        _ => 0,
    };
    -((tzi.bias + extra) as i64) * 60
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn civil_dates() {
        assert_eq!(civil_from_days(0), (1970, 1, 1));
        assert_eq!(civil_from_days(19_783), (2024, 3, 1));
        assert_eq!(civil_from_days(11_016), (2000, 2, 29));
    }

    #[test]
    fn formats() {
        let now = 1_710_000_000; // 2024-03-09 16:00 UTC
        assert_eq!(short_time(now - 3600, now, 0), "15:00");
        assert_eq!(short_time(now - 86_400, now, 0), "Yesterday");
        assert_eq!(short_time(now - 5 * 86_400, now, 0), "4 Mar");
        assert_eq!(short_time(now - 400 * 86_400, now, 0), "3 Feb 2023");
        assert_eq!(short_time(now - 3600, now, 6 * 3600), "21:00");
        assert_eq!(short_time(0, now, 0), "");
        assert_eq!(clock(now, 6 * 3600), "22:00");
    }

    #[test]
    fn offset_is_sane() {
        let o = local_offset(now_unix());
        assert!((-14 * 3600..=14 * 3600).contains(&o));
    }
}
