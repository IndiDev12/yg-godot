//! Port of `RNG/Xoshiro256.hpp` — `RNG::Xoshiro256StarStar`, the engine's
//! random number generator.
//!
//! Adapted from <https://prng.di.unimi.it/xoshiro256starstar.c>, exactly
//! like the C++ header. The stream is bit-identical to the C++ core:
//! the same seed produces the same `u64` sequence (see the tests).

/// Port of `RNG::Xoshiro256StarStar`.
#[derive(Debug, Clone)]
pub struct Xoshiro256StarStar {
    s: [u64; 4],
}

#[inline(always)]
const fn rotl(x: u64, k: i32) -> u64 {
    (x << k) | (x >> (64 - k))
}

impl Xoshiro256StarStar {
    /// `constexpr Xoshiro256StarStar(const StateType&)` — panics on the
    /// all-zero state exactly like the reference generator would
    /// (a zero state never recovers; the C++ core rejects it earlier
    /// through `OCG_DUEL_CREATION_NULL_RNG_SEED`).
    pub const fn new(initial_state: [u64; 4]) -> Self {
        assert!(
            initial_state[0] | initial_state[1] | initial_state[2] | initial_state[3] != 0,
            "Xoshiro256StarStar: all-zero seed"
        );
        Self { s: initial_state }
    }

    /// `operator()` — next raw `u64`.
    #[inline]
    pub fn next(&mut self) -> u64 {
        let result = rotl(self.s[1].wrapping_mul(5), 7).wrapping_mul(9);
        let t = self.s[1] << 17;

        self.s[2] ^= self.s[0];
        self.s[3] ^= self.s[1];
        self.s[1] ^= self.s[2];
        self.s[0] ^= self.s[3];

        self.s[2] ^= t;

        self.s[3] = rotl(self.s[3], 45);

        result
    }

    /// `std::uniform_int_distribution` replacement used by
    /// `duel::get_next_integer` — see [`crate::duel::Duel::get_next_integer`]
    /// for the faithful loop (kept there because it consumes the engine's
    /// own generator instance).
    #[inline]
    pub fn next_below(&mut self, range: u64) -> u64 {
        // rejection step for a power-of-two generator stream
        // (port of the `lim` loop in duel::get_next_integer)
        if range == 0 {
            return 0;
        }
        let lim = u64::MAX % range;
        loop {
            let n = self.next();
            if n > lim {
                return n % range;
            }
        }
    }

    /// Fisher–Yates shuffle exactly as the C++ `std::shuffle` would drive
    /// the generator: for i in [1, len) swap with a uniform predecessor.
    pub fn shuffle<T>(&mut self, slice: &mut [T]) {
        let n = slice.len();
        if n < 2 {
            return;
        }
        let mut i = n - 1;
        while i > 0 {
            let j = self.next_below(i as u64 + 1) as usize;
            slice.swap(i, j);
            i -= 1;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Ground-truth stream produced by compiling and running the ACTUAL
    /// C++ `RNG/Xoshiro256.hpp` (reference parity, verified 1:1):
    /// `g++ -std=c++17 xref.cpp && ./xref` with seed {1,2,3,4}.
    const REF_SEED: [u64; 4] = [1, 2, 3, 4];
    const REF_STREAM: [u64; 4] = [
        11520,
        0,
        1509978240,
        1215971899390074240,
    ];

    /// Ground truth from the C++ core for the
    /// `duel::get_next_integer(1, 10)` distribution loop.
    const INT_SEED: [u64; 4] = [11, 22, 33, 44];
    const INT_1_10: [i32; 20] = [1, 1, 1, 1, 1, 1, 10, 4, 2, 3, 1, 8, 1, 5, 5, 3, 6, 4, 9, 4];

    #[test]
    fn matches_cxx_reference_stream() {
        let mut rng = Xoshiro256StarStar::new(REF_SEED);
        for expected in REF_STREAM {
            assert_eq!(rng.next(), expected);
        }
    }

    #[test]
    fn matches_cxx_get_next_integer_1_10() {
        let mut rng = Xoshiro256StarStar::new(INT_SEED);
        for expected in INT_1_10 {
            let range = (10i64 - 1i64 + 1) as u64;
            let lim = u64::MAX % range;
            let mut n;
            loop {
                n = rng.next();
                if n > lim {
                    break;
                }
            }
            let v = ((n % range) + 1) as i32;
            assert_eq!(v, expected);
        }
    }

    #[test]
    fn shuffle_is_deterministic_and_permuting() {
        let mut rng = Xoshiro256StarStar::new([11, 22, 33, 44]);
        let mut a: Vec<u32> = (0..40).collect();
        let snapshot = a.clone();
        rng.shuffle(&mut a);
        assert_eq!(a.len(), snapshot.len());
        for v in &snapshot {
            assert!(a.contains(v), "shuffle lost an element");
        }
        assert_ne!(a, snapshot, "shuffle did nothing");
        // same seed -> same permutation
        let mut rng2 = Xoshiro256StarStar::new([11, 22, 33, 44]);
        let mut b: Vec<u32> = (0..40).collect();
        rng2.shuffle(&mut b);
        assert_eq!(a, b);
    }
}
