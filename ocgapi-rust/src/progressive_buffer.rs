//! Port of `progressivebuffer.h` — the engine's grow-on-demand byte
//! buffer used for `game_field->returns` (the response buffer the client
//! writes its answers into).
//!
//! Semantics preserved exactly, including the odd-but-load-bearing
//! details: `at<T>` zero-fills when reading beyond the end, `set<T>`
//! grows implicitly, and the bit accessors index from LSB per byte.

/// Port of `class ProgressiveBuffer`.
#[derive(Debug, Clone, Default)]
pub struct ProgressiveBuffer {
    pub data: Vec<u8>,
}

impl ProgressiveBuffer {
    pub fn clear(&mut self) {
        self.data.clear();
    }

    /// `template<class T> T at(size_t pos) const` — little-endian read at
    /// element position `pos`; returns 0 when out of range.
    pub fn at<T: ProgressivePrim>(&self, pos: usize) -> T {
        let valsize = std::mem::size_of::<T>();
        let size = (pos + 1) * valsize;
        if self.data.len() < size {
            return T::ZERO;
        }
        T::read_le(&self.data[pos * valsize..pos * valsize + valsize])
    }

    /// Convenience for the very common `returns.at<int32_t>(0)`.
    #[inline]
    pub fn at_i32(&self, pos: usize) -> i32 {
        self.at::<i32>(pos)
    }

    /// `template<class T> void set(size_t pos, T val)`.
    pub fn set<T: ProgressivePrim>(&mut self, pos: usize, val: T) {
        let valsize = std::mem::size_of::<T>();
        let size = (pos + 1) * valsize;
        if self.data.len() < size {
            self.data.resize(size, 0);
        }
        val.write_le(&mut self.data[pos * valsize..pos * valsize + valsize]);
    }

    /// `bool bitGet(size_t pos) const`.
    pub fn bit_get(&self, pos: usize) -> bool {
        let real_pos = pos / 8;
        let index = pos % 8;
        if self.data.len() < real_pos + 1 {
            return false;
        }
        (self.data[real_pos] & (1 << index)) != 0
    }

    /// `void bitToggle(size_t pos, bool set)`.
    pub fn bit_toggle(&mut self, pos: usize, set: bool) {
        let real_pos = pos / 8;
        let index = pos % 8;
        if self.data.len() < real_pos + 1 {
            self.data.resize(real_pos + 1, 0);
        }
        if set {
            self.data[real_pos] |= 1 << index;
        } else {
            self.data[real_pos] &= !(1 << index);
        }
    }

    /// `std::vector<uint8_t> data` resize used by `duel::set_response`.
    pub fn assign(&mut self, bytes: &[u8]) {
        self.data.clear();
        self.data.extend_from_slice(bytes);
    }
}

/// Little-endian primitive support for [`ProgressiveBuffer`]
/// (`T ret{}; memcpy(...)` in the C++ is a raw LE copy on every
/// supported platform — made explicit here).
pub trait ProgressivePrim: Copy {
    const ZERO: Self;
    fn read_le(bytes: &[u8]) -> Self;
    fn write_le(self, bytes: &mut [u8]);
}

macro_rules! impl_prim {
    ($t:ty) => {
        impl ProgressivePrim for $t {
            const ZERO: Self = 0;
            #[inline]
            fn read_le(bytes: &[u8]) -> Self {
                let mut buf = [0u8; std::mem::size_of::<$t>()];
                buf.copy_from_slice(bytes);
                <$t>::from_le_bytes(buf)
            }
            #[inline]
            fn write_le(self, bytes: &mut [u8]) {
                bytes.copy_from_slice(&self.to_le_bytes());
            }
        }
    };
}

impl_prim!(u8);
impl_prim!(i8);
impl_prim!(u16);
impl_prim!(i16);
impl_prim!(u32);
impl_prim!(i32);
impl_prim!(u64);
impl_prim!(i64);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn set_and_at_roundtrip() {
        let mut pb = ProgressiveBuffer::default();
        pb.set::<i32>(0, 7);
        pb.set::<i32>(1, -3);
        assert_eq!(pb.at::<i32>(0), 7);
        assert_eq!(pb.at::<i32>(1), -3);
        // out-of-range reads are zero-filled (C++ semantics)
        assert_eq!(pb.at::<i32>(9), 0);
        // implicit growth writes zeros in between
        pb.set::<u64>(5, 0x1122_3344_5566_7788);
        assert_eq!(pb.at::<i32>(3), 0);
        assert_eq!(pb.at::<u64>(5), 0x1122_3344_5566_7788);
    }

    #[test]
    fn bits() {
        let mut pb = ProgressiveBuffer::default();
        assert!(!pb.bit_get(11));
        pb.bit_toggle(11, true);
        pb.bit_toggle(80, true);
        assert!(pb.bit_get(11));
        assert!(pb.bit_get(80));
        pb.bit_toggle(11, false);
        assert!(!pb.bit_get(11));
    }
}
