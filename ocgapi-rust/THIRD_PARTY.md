# Third-party sources

- **ygopro-core** (the ported upstream): https://github.com/edo9300/ygopro-core
  — AGPL-3.0-or-later. The Rust port is a derivative work of it and
  carries the same license (`LICENSE`).
- The RNG port is a translation of `RNG/Xoshiro256.hpp` which adapts
  https://prng.di.unimi.it/xoshiro256starstar.c (original public
  domain / CC0 dedication by Sebastiano Vigna).
- The constant modules are generated from the upstream headers by
  `tools/convert_consts.py`.
