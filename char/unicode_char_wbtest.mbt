///| Unicode 边界回归 — char 包的组合子必须按 code point 计数。
/// Regression tests: char combinators count code points, not UTF-16 units.

///|
test "unicode-char: any_char consumes one astral char" {
  match any_char().parse("😀中") {
    Ok(c) => assert_eq(c.to_int(), 0x1F600)
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: string matches astral literal" {
  match string("😀").parse("😀xy") {
    Ok(s) => assert_eq(s, "😀")
    Err(_) => assert_true(false)
  }
  match string("😀").parse_full("😀") {
    Ok(s) => assert_eq(s, "😀")
    Err(_) => assert_true(false)
  }
  // Prefix mismatch must fail without consuming.
  match string("😀").parse("😁") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
}

///|
test "unicode-char: string length is measured in code points" {
  // "中a😀" has 4 UTF-16 units but 3 code points.
  match string("中a😀").parse("中a😀!") {
    Ok(s) => assert_eq(s, "中a😀")
    Err(_) => assert_true(false)
  }
  match string("中a😀").parse("中a😀") {
    Ok(s) => assert_eq(s, "中a😀")
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: take counts code points and fails cleanly past eof" {
  match take(1).parse("中文😀") {
    Ok(s) => assert_eq(s, "中")
    Err(_) => assert_true(false)
  }
  match take(2).parse("中文😀") {
    Ok(s) => assert_eq(s, "中文")
    Err(_) => assert_true(false)
  }
  match take(3).parse("中文😀") {
    Ok(s) => assert_eq(s, "中文😀")
    Err(_) => assert_true(false)
  }
  match take(4).parse("中文😀") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
  match take(0).parse("😀") {
    Ok(s) => assert_eq(s, "")
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: take on astral-only input" {
  match take(2).parse("😀🎉") {
    Ok(s) => assert_eq(s, "😀🎉")
    Err(_) => assert_true(false)
  }
  match take(3).parse("😀🎉") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
}

///|
test "unicode-char: take_while stops at astral boundary" {
  let p = take_while(fn(c) { c != '!' })
  match p.parse("😀中!") {
    Ok(s) => assert_eq(s, "😀中")
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: take_while1 requires one match" {
  let p = take_while1(fn(c) { c == '中' })
  match p.parse("中中a") {
    Ok(s) => assert_eq(s, "中中")
    Err(_) => assert_true(false)
  }
  match p.parse("a") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
}

///|
test "unicode-char: char_range and satisfy work on BMP" {
  match char_range('一', '龥').parse("中") {
    Ok(c) => assert_eq(c, '中')
    Err(_) => assert_true(false)
  }
  match satisfy(fn(c) { c.to_int() > 0xFFFF }).parse("😀") {
    Ok(c) => assert_eq(c.to_int(), 0x1F600)
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: skip and peek handle astral" {
  match skip(peek(any_char())).parse("😀x") {
    Ok(_) => assert_true(true)
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: parse_prefix returns code-point aligned remainder" {
  match any_char().parse_prefix("😀中x") {
    Ok(pair) => {
      assert_eq(pair.0.to_int(), 0x1F600)
      assert_eq(pair.1, "中x")
    }
    Err(_) => assert_true(false)
  }
}

///|
test "unicode-char: peek rewinds when the inner parser fails" {
  let state = @core.State::new("ab")
  let inner : @core.Parser[Char] = @core.Parser::of(fn(st) {
    st.advance_one()
    @core.Failure(@core.ParseError::at(pos=st.pos, expected="boom"))
  })
  let p = peek(inner)
  match (p.run)(state) {
    @core.Failure(_) => assert_eq(state.offset, 0)
    @core.Success(_, _) => assert_true(false)
  }
}

///|
test "unicode-char: peek rewinds on success" {
  let state = @core.State::new("😀x")
  let p = peek(any_char())
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.to_int(), 0x1F600)
      assert_eq(state.offset, 0)
    }
    @core.Failure(_) => assert_true(false)
  }
}
