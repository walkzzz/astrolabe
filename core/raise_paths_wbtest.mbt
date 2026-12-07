///| `raise` 包装的成功路径 — 只要能成功返回，就说明异常包装没有误伤正常结果。
/// Happy paths of the raise wrappers: a successful parse must return the value.

///|
fn rachar(c : Char) -> Parser[Char] {
  Parser::of(fn(state) {
    match state.peek() {
      Some(x) if x == c => {
        state.advance_one()
        Success(x, state)
      }
      _ => Failure(ParseError::at(pos=state.pos, expected=c.to_string()))
    }
  })
}

///|
test "core: parse_full_raise returns the parsed value on success" {
  assert_eq(rachar('a').parse_full_raise("a"), 'a')
}

///|
test "core: parse_full_raise rejects trailing input via raise" {
  let mut raised = false
  try {
    let _ = rachar('a').parse_full_raise("ab")
  } catch {
    _ => raised = true
  }
  assert_true(raised)
}

///|
test "core: parse_full accepts exactly-consumed input" {
  match rachar('a').parse_full("a") {
    Ok(v) => assert_eq(v, 'a')
    Err(_) => fail("expected Ok")
  }
}

///|
test "core: parse_prefix consumes a code point and returns the exact remainder" {
  let state = State::new("中😀ab")
  match (rachar('中').run)(state) {
    Success(v, st) => {
      assert_eq(v, '中')
      assert_eq(String::from_array(st.chars[st.offset:]), "😀ab")
    }
    Failure(_) => fail("expected Ok")
  }
}
