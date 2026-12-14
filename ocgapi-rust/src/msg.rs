//! Port of `duel::duel_message` (duel.h/duel.cpp) — one queued message
//! packet. `new_message(id)` writes the one-byte message id first and
//! the typed writers append little-endian scalars / raw bytes /
//! `loc_info` exactly like the C++ `write<T>` / `write(loc_info)`.

use crate::card::LocInfo;

/// One message in the duel's outbox.
#[derive(Debug, Clone)]
pub struct DuelMessage {
    pub data: Vec<u8>,
}

impl DuelMessage {
    /// `duel_message(uint8_t _message)` — the id byte comes first.
    pub fn new(message: u8) -> Self {
        Self {
            data: vec![message],
        }
    }

    /// `void write(const void* buff, size_t size)`.
    pub fn write_bytes(&mut self, buff: &[u8]) {
        self.data.extend_from_slice(buff);
    }

    /// `template<typename T> void write(T2 data)` — `memcpy` of the
    /// scalar in host order; every supported host is LE, so LE explicit.
    #[inline]
    pub fn write<T: MsgPrim>(&mut self, val: T) {
        let mut buf = [0u8; 8];
        let bytes = val.to_le_bytes(&mut buf);
        self.write_bytes(bytes);
    }

    #[inline]
    pub fn write_u8(&mut self, v: u8) {
        self.write(v);
    }
    #[inline]
    pub fn write_u16(&mut self, v: u16) {
        self.write(v);
    }
    #[inline]
    pub fn write_u32(&mut self, v: u32) {
        self.write(v);
    }
    #[inline]
    pub fn write_i32(&mut self, v: i32) {
        self.write(v);
    }
    #[inline]
    pub fn write_u64(&mut self, v: u64) {
        self.write(v);
    }

    /// `void write(loc_info loc)` — controler(u8), location(u8),
    /// sequence(u32), position(u32).
    pub fn write_loc(&mut self, loc: LocInfo) {
        self.write_u8(loc.controler);
        self.write_u8(loc.location);
        self.write_u32(loc.sequence);
        self.write_u32(loc.position);
    }
}

/// Scalars a message can carry (`write<uint8_t>`, `write<uint32_t>`, ...).
pub trait MsgPrim: Copy {
    fn to_le_bytes(self, buf: &mut [u8; 8]) -> &[u8];
}

macro_rules! impl_msg_prim {
    ($t:ty) => {
        impl MsgPrim for $t {
            #[inline]
            fn to_le_bytes(self, buf: &mut [u8; 8]) -> &[u8] {
                let b = self.to_le_bytes();
                buf[..std::mem::size_of::<$t>()].copy_from_slice(&b);
                &buf[..std::mem::size_of::<$t>()]
            }
        }
    };
}

impl_msg_prim!(u8);
impl_msg_prim!(i8);
impl_msg_prim!(u16);
impl_msg_prim!(i16);
impl_msg_prim!(u32);
impl_msg_prim!(i32);
impl_msg_prim!(u64);
impl_msg_prim!(i64);

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn writes_are_little_endian() {
        let mut m = DuelMessage::new(0x0A);
        m.write_u8(1);
        m.write_u32(0x11223344);
        m.write_loc(LocInfo {
            controler: 2,
            location: 0x10,
            sequence: 5,
            position: 0x1,
        });
        assert_eq!(
            m.data,
            vec![
                0x0A, 0x01, 0x44, 0x33, 0x22, 0x11, 0x02, 0x10, 0x05, 0x00, 0x00, 0x00, 0x01,
                0x00, 0x00, 0x00
            ]
        );
    }
}
