///| JSON 严格性回归 — RFC 8259 明确禁止、但宽松实现容易放过的输入。
/// Strictness regressions found by differential testing against core/json.

///|
fn strict_err(text : String) -> @core.ParseError raise {
  match parse(text) {
    Ok(_) => fail("expected rejection: \{text}")
    Err(e) => e
  }
}

///|
test "json strict: leading zeros are rejected" {
  for text in ["01", "007", "00", "-01", "00.5", "[01]", "{\"a\":02}"] {
    let e = strict_err(text)
    assert_eq(e.expected_joined(), "no leading zero")
  }
  // 单独的 0 仍然合法
  for text in ["0", "-0", "0.5", "10", "0e0"] {
    match parse(text) {
      Ok(_) => ()
      Err(e) => fail("expected acceptance: \{text}: \{e.format()}")
    }
  }
}

///|
test "json strict: a fraction needs at least one digit" {
  for text in ["1.", "1.e5", "-1.", "[1.]", "1.E2"] {
    let e = strict_err(text)
    assert_eq(e.expected_joined(), "digit after '.'")
  }
  for text in ["1.0", "0.0", "-0.5", "1.25e3"] {
    match parse(text) {
      Ok(_) => ()
      Err(e) => fail("expected acceptance: \{text}: \{e.format()}")
    }
  }
}

///|
test "json strict: raw control characters inside strings are rejected" {
  let cases : Array[String] = [
    "\"\t\"", "\"\n\"", "\"\r\"", "\"a\u{1}b\"", "\"a\u{1f}b\"",
  ]
  for text in cases {
    let e = strict_err(text)
    assert_eq(e.expected_joined(), "unescaped control character")
  }
  // 转义形式必须仍然接受，DEL(0x7F) 不是控制字符（RFC 只禁 U+0000..U+001F）
  for text in ["\"\\t\"", "\"\\n\"", "\"\\u0001\"", "\"a\u{7f}b\""] {
    match parse(text) {
      Ok(_) => ()
      Err(e) => fail("expected acceptance: \{text}: \{e.format()}")
    }
  }
}

///|
test "json strict: numbers keep their full value" {
  match parse("12345678901234567890") {
    Ok(JNum(d)) => assert_true(d > 1.2e19 && d < 1.3e19)
    _ => fail("expected a number")
  }
  match parse("5e-324") {
    Ok(JNum(d)) => assert_true(d > 0.0)
    _ => fail("expected a subnormal number")
  }
}
