//! Port of `bit.h` — bit utilities.
//!
//! In Rust these are intrinsics / standard methods, but the exact
//! semantics of the C++ helpers are kept (incl. the widening
//! `has_invalid_bits` comparison across two integer widths).

/// Port of `bit::popcnt` — population count (number of set bits).
#[inline(always)]
pub const fn popcnt(mut val: u64) -> u8 {
    let mut ans: u8 = 0;
    while val != 0 {
        val &= val.wrapping_sub(1);
        ans += 1;
    }
    ans
}

/// `popcnt` specialized to the common `u32` argument type.
#[inline(always)]
pub const fn popcnt32(val: u32) -> u8 {
    popcnt(val as u64)
}

/// Port of `bit::has_invalid_bits` — true when `value` has bits set
/// outside of the `allowed` mask (both widened to `u64` first, mirroring
/// the C++ `BiggestInt` conditional widening).
#[inline(always)]
pub const fn has_invalid_bits(value: u64, allowed: u64) -> bool {
    value & !allowed != 0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn popcnt_matches_reference() {
        assert_eq!(popcnt(0), 0);
        assert_eq!(popcnt(1), 1);
        assert_eq!(popcnt(0xFFFF_FFFF_FFFF_FFFF), 64);
        assert_eq!(popcnt(0b1011), 3);
    }

    #[test]
    fn invalid_bits() {
        assert!(!has_invalid_bits(0b1010, 0b1111));
        assert!(has_invalid_bits(0b10001, 0b1111));
    }
}
