///| JSON 层 Unicode 回归 — 转义、代理对、stringify 往返。
/// Regression tests for JSON-level Unicode handling.

///|
fn hex4x(n : Int32) -> String {
  let digits = "0123456789ABCDEF"
  let mut s = ""
  let mut v = n
  for _ in 0..<4 {
    s = digits.get_char(v % 16).unwrap().to_string() + s
    v = v / 16
  }
  s
}

///|
fn parse_str(src : String) -> String? {
  match parse(src) {
    Ok(JStr(s)) => Some(s)
    _ => None
  }
}

///|
test "json-unicode: every BMP escape parses except surrogate halves" {
  let mut bad = 0
  let bad_list : Array[Int32] = []
  for n in 0..<65536 {
    if n >= 0xD800 && n <= 0xDFFF {
      continue
    }
    let src = "\"\\u" + hex4x(n) + "\""
    match parse(src) {
      Ok(_) => ()
      Err(_) => {
        bad = bad + 1
        if bad_list.length() < 8 {
          bad_list.push(n)
        }
      }
    }
  }
  assert_eq(bad, 0)
}

///|
test "json-unicode: lone surrogate escapes are rejected" {
  for n in [0xD800, 0xD83D, 0xDBFF, 0xDC00, 0xDE00, 0xDFFF] {
    let src = "\"\\u" + hex4x(n) + "\""
    match parse(src) {
      Ok(_) => assert_true(false)
      Err(_) => assert_true(true)
    }
  }
}

///|
test "json-unicode: surrogate pairs decode to one code point" {
  match parse_str("\"\\ud83d\\ude00\"") {
    Some(s) => {
      assert_eq(s.char_length(), 1)
      assert_eq(s.to_array()[0].to_int(), 0x1F600)
    }
    None => assert_true(false)
  }
  match parse_str("\"\\uD800\\uDC00\"") {
    Some(s) => assert_eq(s.to_array()[0].to_int(), 0x10000)
    None => assert_true(false)
  }
  match parse_str("\"\\uDBFF\\uDFFF\"") {
    Some(s) => assert_eq(s.to_array()[0].to_int(), 0x10FFFF)
    None => assert_true(false)
  }
}

///|
test "json-unicode: malformed escapes are rejected" {
  let cases = [
    "\"\\u12\"", "\"\\uZZZZ\"", "\"\\u\"", "\"\\uD83D\"", "\"\\uD83Dx\"", "\"\\uD83D\\u0041\"",
    "\"\\uDE00\"",
  ]
  for src in cases {
    match parse(src) {
      Ok(_) => assert_true(false)
      Err(_) => assert_true(true)
    }
  }
}

///|
test "json-unicode: literal astral characters round trip" {
  let s = "中文😀🎉a"
  let out = JStr(s).stringify()
  match parse_str(out) {
    Some(back) => assert_eq(back, s)
    None => assert_true(false)
  }
}

///|
test "json-unicode: stringify escapes control characters" {
  let out = JStr("\u{1}\u{1f}\n\t\r\"\\").stringify()
  assert_eq(out, "\"\\u0001\\u001f\\n\\t\\r\\\"\\\\\"")
}

///|
test "json-unicode: stringify does not split surrogate pairs" {
  let mut src = ""
  for _ in 0..<64 {
    src = src + "😀"
  }
  let out = JStr(src).stringify()
  match parse_str(out) {
    Some(back) => assert_eq(back, src)
    None => assert_true(false)
  }
}

///|
test "json-unicode: empty and ascii boundary strings" {
  for s in ["", "a", " ", "\u{0}", "\u{7f}", "é"] {
    let out = JStr(s).stringify()
    match parse_str(out) {
      Some(back) => assert_eq(back, s)
      None => assert_true(false)
    }
  }
}

///|
test "json-unicode: array of astral strings round trips" {
  let v = JArr([JStr("😀"), JStr("中"), JStr("")])
  let out = v.stringify()
  match parse(out) {
    Ok(back) => assert_eq(back.stringify(), out)
    Err(_) => assert_true(false)
  }
}

///|
test "json-unicode: nested structures with astral values" {
  let v = JObj([("k😀", JArr([JNum(1.0), JStr("🎉")]))])
  let out = v.stringify()
  match parse(out) {
    Ok(back) => assert_eq(back.stringify(), out)
    Err(_) => assert_true(false)
  }
}

///|
test "json-unicode: 500-level nesting parses without crash" {
  let mut s = ""
  for _ in 0..<500 {
    s = s + "["
  }
  for _ in 0..<500 {
    s = s + "]"
  }
  match parse(s) {
    Ok(_) => assert_true(true)
    Err(_) => assert_true(false)
  }
}
