///| 分支错误变换语义 — `map_error` 必须原样传递成功，失败时才映射。
/// `map_error` must pass successes through untouched and only map failures.

///|
fn mchar(c : Char) -> @core.Parser[Char] {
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
test "map_error: success value and cursor are untouched" {
  let state = @core.State::new("abc")
  match (map_error(mchar('a'), fn(e) { e }).run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => fail("expected Ok")
  }
}

///|
test "map_error: failure is transformed but keeps committed flag" {
  let state = @core.State::new("abc")
  let p = map_error(mchar('z'), fn(e) {
    @core.ParseError::at(pos=e.pos(), expected="rewritten")
  })
  match (p.run)(state) {
    @core.Failure(err) => {
      assert_eq(err.expected_joined(), "rewritten")
      assert_false(err.committed())
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "map_error: committed failure stays committed after mapping" {
  let state = @core.State::new("abc")
  let inner : @core.Parser[Char] = @core.Parser::of(fn(st) {
    @core.Failure(@core.ParseError::at(pos=st.pos, expected="hard").commit())
  })
  let p = map_error(inner, fn(e) { e.with_context("outer") })
  match (p.run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.context(), "outer")
    }
    @core.Success(_, _) => fail("expected Err")
  }
}
