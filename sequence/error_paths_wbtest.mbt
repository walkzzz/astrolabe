///| 序列类组合子的错误路径回归 — 每条失败分支的承诺标记与游标位置。
/// Error-path regression for sequence combinators: commitment flag + cursor.

///|
/// 匹配单个字符，未承诺失败。
fn echar(c : Char) -> @core.Parser[Char] {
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
/// 立即失败（未承诺），不消耗输入。
fn efail() -> @core.Parser[Char] {
  @core.Parser::of(fn(state) {
    @core.Failure(@core.ParseError::at(pos=state.pos, expected="boom"))
  })
}

///|
/// 立即失败且已承诺，不消耗输入。
fn ecommit() -> @core.Parser[Char] {
  @core.Parser::of(fn(state) {
    @core.Failure(
      @core.ParseError::at(pos=state.pos, expected="locked").commit(),
    )
  })
}

///|
/// 零宽度成功（用于触发 many1 的零消耗防护）。
fn ezero() -> @core.Parser[Int32] {
  @core.Parser::of(fn(state) { @core.Success(0, state) })
}

///|
/// 消耗一个字符后返回成功；若已到输入末尾则已承诺失败。
fn econsume_or_commit() -> @core.Parser[Char] {
  @core.Parser::of(fn(state) {
    if state.is_eof() {
      @core.Failure(
        @core.ParseError::at(pos=state.pos, expected="more input").commit(),
      )
    } else {
      let c = state.peek().unwrap()
      state.advance_one()
      @core.Success(c, state)
    }
  })
}

///|
/// 匹配 `+` 并返回右结合的合并函数。
fn eplus() -> @core.Parser[(Char, Char) -> Char] {
  map(echar('+'), fn(_) { fn(_a : Char, b : Char) { b } })
}

///|
test "seq2: first failure propagates uncommitted, cursor untouched" {
  let state = @core.State::new("abc")
  match (seq2(efail(), echar('a')).run)(state) {
    @core.Failure(err) => {
      assert_false(err.committed())
      assert_eq(err.expected_joined(), "boom")
      assert_eq(state.offset, 0)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "seq2: second failure is committed" {
  let state = @core.State::new("ab")
  match (seq2(echar('a'), echar('z')).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.pos().offset, 1)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "seq3: first failure uncommitted" {
  let state = @core.State::new("abc")
  match (seq3(efail(), echar('b'), echar('c')).run)(state) {
    @core.Failure(err) => assert_false(err.committed())
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "seq3: second failure committed at offset 1" {
  let state = @core.State::new("abc")
  match (seq3(echar('a'), echar('z'), echar('c')).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.pos().offset, 1)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "seq3: third failure committed at offset 2" {
  let state = @core.State::new("abc")
  match (seq3(echar('a'), echar('b'), echar('z')).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.pos().offset, 2)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "seq4: each position fails committed after a successful prefix" {
  let cases : Array[(Int32, @core.Parser[(Char, Char, Char, Char)])] = [
    (0, seq4(echar('z'), echar('b'), echar('c'), echar('d'))),
    (1, seq4(echar('a'), echar('z'), echar('c'), echar('d'))),
    (2, seq4(echar('a'), echar('b'), echar('z'), echar('d'))),
    (3, seq4(echar('a'), echar('b'), echar('c'), echar('z'))),
  ]
  for item in cases {
    let expected_offset = item.0
    let state = @core.State::new("abcd")
    match (item.1.run)(state) {
      @core.Failure(err) => {
        // 第一个解析器未承诺；其余解析器失败必须已承诺。
        assert_eq(err.committed(), expected_offset > 0)
        assert_eq(err.pos().offset, expected_offset)
      }
      @core.Success(_, _) => fail("expected Err")
    }
  }
}

///|
test "filter: inner failure passes through unchanged" {
  let state = @core.State::new("xyz")
  match (filter(efail(), fn(_) { true }).run)(state) {
    @core.Failure(err) => {
      assert_false(err.committed())
      assert_eq(err.expected_joined(), "boom")
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "filter: predicate rejection reports the label at the advanced cursor" {
  let state = @core.State::new("abc")
  match (filter(echar('a'), fn(_) { false }, label="digits").run)(state) {
    @core.Failure(err) => {
      assert_false(err.committed())
      assert_eq(err.expected_joined(), "digits")
      assert_eq(err.pos().offset, 1)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "validate: inner failure passes through" {
  let state = @core.State::new("abc")
  match (validate(efail(), fn(c) { Ok(c) }).run)(state) {
    @core.Failure(err) => assert_eq(err.expected_joined(), "boom")
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "validate: Err result becomes an uncommitted label error" {
  let state = @core.State::new("abc")
  let vf : (Char) -> Result[Char, String] = fn(_) { Err("rejected") }
  match (validate(echar('a'), vf, label="checked").run)(state) {
    @core.Failure(err) => {
      assert_eq(err.expected_joined(), "checked")
      assert_false(err.committed())
      assert_eq(err.pos().offset, 1)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "chainl1: first operand failure is uncommitted" {
  let state = @core.State::new("+a")
  match (chainl1(echar('a'), eplus()).run)(state) {
    @core.Failure(err) => {
      assert_false(err.committed())
      assert_eq(state.offset, 0)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "chainl1: missing right operand after operator is committed" {
  let state = @core.State::new("a+")
  match (chainl1(echar('a'), eplus()).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.pos().offset, 2)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "chainr1: first operand failure is uncommitted" {
  let state = @core.State::new("+a")
  match (chainr1(echar('a'), eplus()).run)(state) {
    @core.Failure(err) => assert_false(err.committed())
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "chainr1: failure deep in the recursion stays committed" {
  let state = @core.State::new("a+a+")
  match (chainr1(echar('a'), eplus()).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.pos().offset, 4)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "many1: zero-width success is rejected instead of looping" {
  let state = @core.State::new("abc")
  match (many1(ezero()).run)(state) {
    @core.Failure(err) => {
      assert_true(err.expected_joined().contains("zero-width"))
      assert_false(err.committed())
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "many1: committed failure propagates" {
  let state = @core.State::new("abc")
  match (many1(ecommit()).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.expected_joined(), "locked")
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "many1: committed failure on the second iteration propagates" {
  let state = @core.State::new("a")
  match (many1(econsume_or_commit()).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.expected_joined(), "more input")
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "sep_by: committed failure on the first item propagates" {
  let state = @core.State::new(",a")
  match (sep_by(ecommit(), echar(',')).run)(state) {
    @core.Failure(err) => assert_true(err.committed())
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "sep_by: committed failure after a separator propagates" {
  let state = @core.State::new("a,")
  match (sep_by(econsume_or_commit(), echar(',')).run)(state) {
    @core.Failure(err) => {
      assert_true(err.committed())
      assert_eq(err.expected_joined(), "more input")
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "count: first repetition failure is uncommitted" {
  let state = @core.State::new("b")
  match (count(2, echar('a')).run)(state) {
    @core.Failure(err) => {
      assert_false(err.committed())
      assert_eq(state.offset, 0)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "count: zero repetitions never runs the parser" {
  let state = @core.State::new("b")
  match (count(0, efail()).run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 0)
      assert_eq(state.offset, 0)
    }
    @core.Failure(_) => fail("expected Ok")
  }
}

///|
test "many_till: element failure before the terminator passes through" {
  let state = @core.State::new("b;")
  match (many_till(echar('a'), echar(';')).run)(state) {
    @core.Failure(err) => {
      assert_false(err.committed())
      assert_eq(state.offset, 0)
    }
    @core.Success(_, _) => fail("expected Err")
  }
}

///|
test "many_till: terminator matched immediately yields empty and resets cursor" {
  let state = @core.State::new(";abc")
  match (many_till(echar('a'), echar(';')).run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.length(), 0)
      assert_eq(state.offset, 0)
    }
    @core.Failure(_) => fail("expected Ok")
  }
}

///|
test "skip_many: committed failure propagates" {
  let state = @core.State::new("abc")
  match (skip_many(ecommit()).run)(state) {
    @core.Failure(err) => assert_true(err.committed())
    @core.Success(_, _) => fail("expected Err")
  }
}
