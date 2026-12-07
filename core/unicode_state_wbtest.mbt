///| Unicode 与 UTF-16 边界回归 — State 的全部游标运算必须以 code point 为单位。
/// Regression tests for Unicode: every cursor operation is code-point based.

///|
test "unicode: offsets are code point based for mixed scripts" {
  let s = State::new("a中😀")
  assert_eq(s.remaining(), 3)
  assert_false(s.is_eof())
  assert_eq(s.peek(), Some('a'))
  s.advance_one()
  assert_eq(s.peek(), Some('中'))
  assert_eq(s.pos.column, 2)
  s.advance_one()
  assert_eq(s.peek(), Some('😀'))
  assert_eq(s.pos.column, 3)
  s.advance_one()
  assert_true(s.is_eof())
  assert_eq(s.remaining(), 0)
  assert_eq(s.peek(), None)
}

///|
test "unicode: astral plane characters count as one" {
  let s = State::new("😀🎉")
  assert_eq(s.remaining(), 2)
  s.advance_one()
  assert_eq(s.peek(), Some('🎉'))
  s.advance_one()
  assert_true(s.is_eof())
}

///|
test "unicode: slice is code point indexed and clamps" {
  let s = State::new("中a😀")
  assert_eq(s.slice(0, 3), "中a😀")
  assert_eq(s.slice(0, 1), "中")
  assert_eq(s.slice(1, 2), "a")
  assert_eq(s.slice(2, 3), "😀")
  assert_eq(s.slice(0, 99), "中a😀")
  assert_eq(s.slice(2, 1), "")
  assert_eq(s.slice(-5, 2), "中a")
  assert_eq(s.slice(99, 120), "")
}

///|
test "unicode: advance_by tolerates overrun without panicking" {
  let s = State::new("😀")
  s.advance_by(10)
  assert_true(s.is_eof())
  assert_eq(s.offset, 1)
  s.advance_by(0)
  assert_eq(s.offset, 1)
}

///|
test "unicode: pos tracks newlines across astral chars" {
  let s = State::new("😀\n中\n")
  s.advance_one()
  assert_eq(s.pos.line, 1)
  assert_eq(s.pos.column, 2)
  s.advance_one()
  assert_eq(s.pos.line, 2)
  assert_eq(s.pos.column, 1)
  s.advance_one()
  assert_eq(s.pos.line, 2)
  assert_eq(s.pos.column, 2)
  s.advance_one()
  assert_eq(s.pos.line, 3)
  assert_eq(s.pos.column, 1)
}

///|
test "unicode: empty input is immediately at eof" {
  let s = State::new("")
  assert_true(s.is_eof())
  assert_eq(s.remaining(), 0)
  assert_eq(s.peek(), None)
  assert_eq(s.slice(0, 5), "")
  s.advance_one()
  assert_eq(s.offset, 0)
  assert_eq(s.pos.column, 1)
}

///|
test "unicode: supplementary code points count as one each" {
  let a = (0x10000 : Int32).to_char().unwrap()
  let b = (0x10FFFF : Int32).to_char().unwrap()
  let s = State::new(a.to_string() + b.to_string())
  assert_eq(s.remaining(), 2)
  assert_eq(s.peek(), Some(a))
  s.advance_one()
  assert_eq(s.peek(), Some(b))
  s.advance_one()
  assert_true(s.is_eof())
}

///|
test "unicode: combining marks and zero width chars stay one unit each" {
  let s = State::new("e\u{0301}中")
  assert_eq(s.remaining(), 3)
  assert_eq(s.slice(0, 2), "e\u{0301}")
  assert_eq(s.slice(2, 3), "中")
}

///|
test "unicode: surrogate code units are not valid characters" {
  // Surrogate halves are UTF-16 code units, not Unicode scalar values, so a
  // Char can never hold one. This is the invariant that keeps `offset` from
  // landing inside a pair.
  assert_true((0xD800 : Int32).to_char() is None)
  assert_true((0xDBFF : Int32).to_char() is None)
  assert_true((0xDC00 : Int32).to_char() is None)
  assert_true((0xDFFF : Int32).to_char() is None)
  assert_true((0xD7FF : Int32).to_char() is Some(_))
  assert_true((0xE000 : Int32).to_char() is Some(_))
  assert_true((0x10FFFF : Int32).to_char() is Some(_))
}

///|
test "unicode: 1000 astral chars round trip through state" {
  let mut src = ""
  for _ in 0..<1000 {
    src = src + "😀"
  }
  let s = State::new(src)
  assert_eq(s.remaining(), 1000)
  let mut n = 0
  while !s.is_eof() {
    s.advance_one()
    n = n + 1
  }
  assert_eq(n, 1000)
  assert_eq(s.remaining(), 0)
}
