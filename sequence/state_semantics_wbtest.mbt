///| 序列组合子的状态语义回归 — 截断、重复与分隔符边界。
/// Regression tests for sequence combinators at the state level.

///|
fn schar(c : Char) -> @core.Parser[Char] {
  @core.Parser::of(fn(state) {
    match state.peek() {
      Some(x) if x == c => {
        state.advance_one()
        @core.Success(x, state)
      }
      _ =>
        @core.Failure(
          @core.ParseError::at(pos=state.pos, expected=c.to_string()),
        )
    }
  })
}

///|
test "sequence: count_min_max stops exactly at max" {
  match count_min_max(min=1, max=3, schar('a')).parse("aaaaa") {
    Ok(v) => assert_eq(v.length(), 3)
    Err(_) => assert_true(false)
  }
}

///|
test "sequence: count_min_max rejects below min" {
  match count_min_max(min=2, max=3, schar('a')).parse("a") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
}

///|
test "sequence: count_min_max accepts exact min and max" {
  match count_min_max(min=2, max=4, schar('a')).parse("aa") {
    Ok(v) => assert_eq(v.length(), 2)
    Err(_) => assert_true(false)
  }
  match count_min_max(min=2, max=4, schar('a')).parse("aaaa") {
    Ok(v) => assert_eq(v.length(), 4)
    Err(_) => assert_true(false)
  }
}

///|
test "sequence: count_min_max leaves the max boundary unconsumed" {
  let state = @core.State::new("aaaaa")
  let p = count_min_max(min=1, max=2, schar('a'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 2)
      assert_eq(state.offset, 2)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "sequence: many stops on first failure without consuming" {
  let state = @core.State::new("aaab")
  let p = many(schar('a'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 3)
      assert_eq(state.offset, 3)
      assert_eq(state.peek(), Some('b'))
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "sequence: many on zero matches succeeds with empty array" {
  match many(schar('a')).parse("b") {
    Ok(v) => assert_eq(v.length(), 0)
    Err(_) => assert_true(false)
  }
}

///|
test "sequence: many1 requires at least one" {
  match many1(schar('a')).parse("b") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
  match many1(schar('a')).parse("aa") {
    Ok(v) => assert_eq(v.length(), 2)
    Err(_) => assert_true(false)
  }
}

///|
test "sequence: sep_by does not consume a trailing separator" {
  let state = @core.State::new("a,a,")
  let p = sep_by(schar('a'), schar(','))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 2)
      assert_eq(state.offset, 3)
      assert_eq(state.peek(), Some(','))
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "sequence: sep_end_by consumes a trailing separator" {
  let state = @core.State::new("a,a,")
  let p = sep_end_by(schar('a'), schar(','))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 2)
      assert_eq(state.offset, 4)
      assert_true(state.is_eof())
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "sequence: count consumes exactly n" {
  let state = @core.State::new("aaa")
  let p = count(2, schar('a'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 2)
      assert_eq(state.offset, 2)
    }
    @core.Failure(_) => assert_true(false)
  }
  match count(4, schar('a')).parse("aaa") {
    Ok(_) => assert_true(false)
    Err(_) => assert_true(true)
  }
}

///|
test "sequence: option leaves state untouched on failure" {
  let state = @core.State::new("b")
  let p = option(schar('a'), 'z')
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'z')
      assert_eq(state.offset, 0)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "sequence: chainl1 folds left associatively" {
  let digit = @core.Parser::of(fn(state) {
    match state.peek() {
      Some(c) if c >= '0' && c <= '9' => {
        state.advance_one()
        @core.Success(c, state)
      }
      _ => @core.Failure(@core.ParseError::at(pos=state.pos, expected="digit"))
    }
  })
  let op = map(schar('-'), fn(_) { fn(a : Char, _b : Char) { a } })
  match chainl1(digit, op).parse("1-2-3") {
    Ok(v) => assert_eq(v, '1')
    Err(_) => assert_true(false)
  }
}

///|
test "sequence: astral input keeps code point alignment" {
  let state = @core.State::new("😀😀x")
  let p = many(schar('😀'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 2)
      assert_eq(state.offset, 2)
      assert_eq(state.peek(), Some('x'))
    }
    @core.Failure(_) => assert_true(false)
  }
}
