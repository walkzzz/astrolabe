///| ParserLike 适配层的错误路径 — 首失败直通、已承诺不回溯、默认值回退。
/// Error paths of the ParserLike adapters.

///|
/// 消耗一个字符；输入为空时返回未承诺失败。
fn pchar(c : Char) -> Parser[Char] {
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
test "pbind: first failure passes through without running the continuation" {
  let state = State::new("abc")
  let first : (State) -> ParseResult[Char] = fn(st) {
    Failure(ParseError::at(pos=st.pos, expected="first"))
  }
  let p = pbind(first, fn(_) { pchar('z') })
  match (p.run)(state) {
    Failure(err) => {
      assert_eq(err.expected_joined(), "first")
      assert_false(err.committed())
      assert_eq(state.offset, 0)
    }
    Success(_, _) => fail("expected Err")
  }
}

///|
test "palt: first success is returned without touching the second branch" {
  let state = State::new("abc")
  let one : (State) -> ParseResult[Int32] = fn(_) { Success(1, state) }
  let two : (State) -> ParseResult[Int32] = fn(_) {
    Failure(ParseError::at(pos=state.pos, expected="two"))
  }
  match (palt(one, two).run)(state) {
    Success(v, _) => assert_eq(v, 1)
    Failure(_) => fail("expected Ok")
  }
}

///|
test "palt: committed failure does not fall back to the second branch" {
  let state = State::new("abc")
  let one : (State) -> ParseResult[Int32] = fn(st) {
    Failure(ParseError::at(pos=st.pos, expected="locked").commit())
  }
  let two : (State) -> ParseResult[Int32] = fn(_) { Success(2, state) }
  match (palt(one, two).run)(state) {
    Failure(err) => assert_eq(err.expected_joined(), "locked")
    Success(_, _) => fail("expected Err")
  }
}

///|
test "poption: committed failure propagates instead of defaulting" {
  let state = State::new("abc")
  let run : (State) -> ParseResult[Int32] = fn(st) {
    Failure(ParseError::at(pos=st.pos, expected="locked").commit())
  }
  match (poption(run, -1).run)(state) {
    Failure(err) => assert_true(err.committed())
    Success(_, _) => fail("expected Err")
  }
}
