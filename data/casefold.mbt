///|
/// The native lowercase operation covers ASCII only. These ranges and
/// expansions encode the non-identity results of Python str.casefold
/// for Unicode 15.0.0, grouped by code point offset and stride.
fn fold_text(text : String) -> String {
  if text.iter().all(ch => ch.is_ascii()) {
    return text.to_lower()
  }
  let buf = StringBuilder()
  for ch in text {
    match ch.to_int() {
      0xdf | 0x1e9e => buf.write_string("ss")
      0x130 => buf.write_string("i\u{307}")
      0x149 => buf.write_string("\u{2bc}n")
      0x1f0 => buf.write_string("j\u{30c}")
      0x390 | 0x1fd3 => buf.write_string("\u{3b9}\u{308}\u{301}")
      0x3b0 | 0x1fe3 => buf.write_string("\u{3c5}\u{308}\u{301}")
      0x587 => buf.write_string("\u{565}\u{582}")
      0x1e96 => buf.write_string("h\u{331}")
      0x1e97 => buf.write_string("t\u{308}")
      0x1e98 => buf.write_string("w\u{30a}")
      0x1e99 => buf.write_string("y\u{30a}")
      0x1e9a => buf.write_string("a\u{2be}")
      0x1f50 => buf.write_string("\u{3c5}\u{313}")
      0x1f52 => buf.write_string("\u{3c5}\u{313}\u{300}")
      0x1f54 => buf.write_string("\u{3c5}\u{313}\u{301}")
      0x1f56 => buf.write_string("\u{3c5}\u{313}\u{342}")
      0x1f80 | 0x1f88 => buf.write_string("\u{1f00}\u{3b9}")
      0x1f81 | 0x1f89 => buf.write_string("\u{1f01}\u{3b9}")
      0x1f82 | 0x1f8a => buf.write_string("\u{1f02}\u{3b9}")
      0x1f83 | 0x1f8b => buf.write_string("\u{1f03}\u{3b9}")
      0x1f84 | 0x1f8c => buf.write_string("\u{1f04}\u{3b9}")
      0x1f85 | 0x1f8d => buf.write_string("\u{1f05}\u{3b9}")
      0x1f86 | 0x1f8e => buf.write_string("\u{1f06}\u{3b9}")
      0x1f87 | 0x1f8f => buf.write_string("\u{1f07}\u{3b9}")
      0x1f90 | 0x1f98 => buf.write_string("\u{1f20}\u{3b9}")
      0x1f91 | 0x1f99 => buf.write_string("\u{1f21}\u{3b9}")
      0x1f92 | 0x1f9a => buf.write_string("\u{1f22}\u{3b9}")
      0x1f93 | 0x1f9b => buf.write_string("\u{1f23}\u{3b9}")
      0x1f94 | 0x1f9c => buf.write_string("\u{1f24}\u{3b9}")
      0x1f95 | 0x1f9d => buf.write_string("\u{1f25}\u{3b9}")
      0x1f96 | 0x1f9e => buf.write_string("\u{1f26}\u{3b9}")
      0x1f97 | 0x1f9f => buf.write_string("\u{1f27}\u{3b9}")
      0x1fa0 | 0x1fa8 => buf.write_string("\u{1f60}\u{3b9}")
      0x1fa1 | 0x1fa9 => buf.write_string("\u{1f61}\u{3b9}")
      0x1fa2 | 0x1faa => buf.write_string("\u{1f62}\u{3b9}")
      0x1fa3 | 0x1fab => buf.write_string("\u{1f63}\u{3b9}")
      0x1fa4 | 0x1fac => buf.write_string("\u{1f64}\u{3b9}")
      0x1fa5 | 0x1fad => buf.write_string("\u{1f65}\u{3b9}")
      0x1fa6 | 0x1fae => buf.write_string("\u{1f66}\u{3b9}")
      0x1fa7 | 0x1faf => buf.write_string("\u{1f67}\u{3b9}")
      0x1fb2 => buf.write_string("\u{1f70}\u{3b9}")
      0x1fb3 | 0x1fbc => buf.write_string("\u{3b1}\u{3b9}")
      0x1fb4 => buf.write_string("\u{3ac}\u{3b9}")
      0x1fb6 => buf.write_string("\u{3b1}\u{342}")
      0x1fb7 => buf.write_string("\u{3b1}\u{342}\u{3b9}")
      0x1fc2 => buf.write_string("\u{1f74}\u{3b9}")
      0x1fc3 | 0x1fcc => buf.write_string("\u{3b7}\u{3b9}")
      0x1fc4 => buf.write_string("\u{3ae}\u{3b9}")
      0x1fc6 => buf.write_string("\u{3b7}\u{342}")
      0x1fc7 => buf.write_string("\u{3b7}\u{342}\u{3b9}")
      0x1fd2 => buf.write_string("\u{3b9}\u{308}\u{300}")
      0x1fd6 => buf.write_string("\u{3b9}\u{342}")
      0x1fd7 => buf.write_string("\u{3b9}\u{308}\u{342}")
      0x1fe2 => buf.write_string("\u{3c5}\u{308}\u{300}")
      0x1fe4 => buf.write_string("\u{3c1}\u{313}")
      0x1fe6 => buf.write_string("\u{3c5}\u{342}")
      0x1fe7 => buf.write_string("\u{3c5}\u{308}\u{342}")
      0x1ff2 => buf.write_string("\u{1f7c}\u{3b9}")
      0x1ff3 | 0x1ffc => buf.write_string("\u{3c9}\u{3b9}")
      0x1ff4 => buf.write_string("\u{3ce}\u{3b9}")
      0x1ff6 => buf.write_string("\u{3c9}\u{342}")
      0x1ff7 => buf.write_string("\u{3c9}\u{342}\u{3b9}")
      0xfb00 => buf.write_string("ff")
      0xfb01 => buf.write_string("fi")
      0xfb02 => buf.write_string("fl")
      0xfb03 => buf.write_string("ffi")
      0xfb04 => buf.write_string("ffl")
      0xfb05 | 0xfb06 => buf.write_string("st")
      0xfb13 => buf.write_string("\u{574}\u{576}")
      0xfb14 => buf.write_string("\u{574}\u{565}")
      0xfb15 => buf.write_string("\u{574}\u{56b}")
      0xfb16 => buf.write_string("\u{57e}\u{576}")
      0xfb17 => buf.write_string("\u{574}\u{56d}")
      _ => buf.write_char(fold_char(ch))
    }
  }
  buf.to_string()
}

///|
fn fold_char(ch : Char) -> Char {
  let cp = ch.to_int()
  let delta = match cp {
    0x41..=0x5a => 32
    0xb5 => 775
    0xc0..=0xd6 | 0xd8..=0xde | 0x391..=0x3a1 => 32
    0x3a3..=0x3ab | 0x410..=0x42f | 0xff21..=0xff3a => 32
    0x118a0..=0x118bf | 0x16e40..=0x16e5f => 32
    0x100..=0x12e | 0x132..=0x136 | 0x14a..=0x176 if cp % 2 == 0 => 1
    0x182..=0x184 | 0x1a0..=0x1a4 | 0x1de..=0x1ee if cp % 2 == 0 => 1
    0x1f2..=0x1f4 | 0x1f8..=0x21e | 0x222..=0x232 if cp % 2 == 0 => 1
    0x246..=0x24e | 0x370..=0x372 | 0x3d8..=0x3ee if cp % 2 == 0 => 1
    0x460..=0x480 | 0x48a..=0x4be | 0x4d0..=0x52e if cp % 2 == 0 => 1
    0x1e00..=0x1e94 | 0x1ea0..=0x1efe | 0x2c80..=0x2ce2 if cp % 2 == 0 => 1
    0xa640..=0xa66c | 0xa680..=0xa69a | 0xa722..=0xa72e if cp % 2 == 0 => 1
    0xa732..=0xa76e | 0xa77e..=0xa786 | 0xa790..=0xa792 if cp % 2 == 0 => 1
    0xa796..=0xa7a8 | 0xa7b4..=0xa7c2 | 0xa7d6..=0xa7d8 if cp % 2 == 0 => 1
    0x139..=0x147 | 0x179..=0x17d | 0x1b3..=0x1b5 if cp % 2 == 1 => 1
    0x1cb..=0x1db | 0x4c1..=0x4cd | 0x2c67..=0x2c6b if cp % 2 == 1 => 1
    0x2ceb..=0x2ced | 0xa779..=0xa77b | 0xa7c7..=0xa7c9 if cp % 2 == 1 => 1
    0x178 => -121
    0x17f => -268
    0x181 => 210
    0x186 => 206
    0x187 | 0x18b | 0x191 => 1
    0x198 | 0x1a7 | 0x1ac => 1
    0x1af | 0x1b8 | 0x1bc => 1
    0x1c5 | 0x1c8 | 0x23b => 1
    0x241 | 0x376 | 0x3c2 => 1
    0x3f7 | 0x3fa | 0x2183 => 1
    0x2c60 | 0x2c72 | 0x2c75 => 1
    0x2cf2 | 0xa78b | 0xa7d0 => 1
    0xa7f5 => 1
    0x189..=0x18a | 0x193 => 205
    0x18e => 79
    0x18f => 202
    0x190 => 203
    0x194 => 207
    0x196 | 0x19c => 211
    0x197 => 209
    0x19d => 213
    0x19f => 214
    0x1a6 | 0x1a9 | 0x1ae => 218
    0x1b1..=0x1b2 => 217
    0x1b7 => 219
    0x1c4 | 0x1c7 | 0x1ca => 2
    0x1f1 => 2
    0x1f6 => -97
    0x1f7 => -56
    0x220 | 0x3fd..=0x3ff => -130
    0x23a => 10795
    0x23d => -163
    0x23e => 10792
    0x243 => -195
    0x244 => 69
    0x245 => 71
    0x345 | 0x37f => 116
    0x386 => 38
    0x388..=0x38a => 37
    0x38c | 0x10c80..=0x10cb2 => 64
    0x38e..=0x38f => 63
    0x3cf => 8
    0x3d0 => -30
    0x3d1 => -25
    0x3d5 => -15
    0x3d6 => -22
    0x3f0 => -54
    0x3f1 | 0xa7c4 => -48
    0x3f4 => -60
    0x3f5 => -64
    0x3f9 | 0x1fec => -7
    0x400..=0x40f => 80
    0x4c0 => 15
    0x531..=0x556 | 0x2c00..=0x2c2f => 48
    0x10a0..=0x10c5 | 0x10c7 | 0x10cd => 7264
    0x13f8..=0x13fd | 0x1f08..=0x1f0f | 0x1f18..=0x1f1d => -8
    0x1f28..=0x1f2f | 0x1f38..=0x1f3f | 0x1f48..=0x1f4d => -8
    0x1f68..=0x1f6f | 0x1fb8..=0x1fb9 | 0x1fd8..=0x1fd9 => -8
    0x1fe8..=0x1fe9 => -8
    0x1c80 => -6222
    0x1c81 => -6221
    0x1c82 => -6212
    0x1c83..=0x1c84 => -6210
    0x1c85 => -6211
    0x1c86 => -6204
    0x1c87 => -6180
    0x1c88 => 35267
    0x1c90..=0x1cba | 0x1cbd..=0x1cbf => -3008
    0x1e9b => -58
    0x1f59..=0x1f5f if cp % 2 == 1 => -8
    0x1fba..=0x1fbb => -74
    0x1fbe => -7173
    0x1fc8..=0x1fcb => -86
    0x1fda..=0x1fdb => -100
    0x1fea..=0x1feb => -112
    0x1ff8..=0x1ff9 => -128
    0x1ffa..=0x1ffb => -126
    0x2126 => -7517
    0x212a => -8383
    0x212b => -8262
    0x2132 => 28
    0x2160..=0x216f => 16
    0x24b6..=0x24cf => 26
    0x2c62 => -10743
    0x2c63 => -3814
    0x2c64 => -10727
    0x2c6d => -10780
    0x2c6e => -10749
    0x2c6f => -10783
    0x2c70 => -10782
    0x2c7e..=0x2c7f => -10815
    0xa77d => -35332
    0xa78d => -42280
    0xa7aa | 0xa7ae => -42308
    0xa7ab => -42319
    0xa7ac => -42315
    0xa7ad => -42305
    0xa7b0 => -42258
    0xa7b1 => -42282
    0xa7b2 => -42261
    0xa7b3 => 928
    0xa7c5 => -42307
    0xa7c6 => -35384
    0xab70..=0xabbf => -38864
    0x10400..=0x10427 | 0x104b0..=0x104d3 => 40
    0x10570..=0x1057a | 0x1057c..=0x1058a | 0x1058c..=0x10592 => 39
    0x10594..=0x10595 => 39
    0x1e900..=0x1e921 => 34
    _ => return ch
  }
  (cp + delta).to_char().unwrap_or(ch)
}
