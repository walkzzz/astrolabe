///| 分支组合子的状态语义回归 — 回溯必须恢复游标，承诺必须阻止回溯。
/// Regression tests for cursor semantics of the branching combinators.

///|
/// 匹配单个指定字符的自足解析器（避免测试依赖其它包）。
fn tchar(c : Char) -> @core.Parser[Char] {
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
/// 消耗恰好 n 个字符并返回最后一个字符；不足 n 时失败（已消耗部分不回滚）。
fn tconsume(n : Int32) -> @core.Parser[Char] {
  @core.Parser::of(fn(state) {
    let mut i = 0
    let mut last = ' '
    while i < n && !state.is_eof() {
      match state.peek() {
        Some(c) => last = c
        None => ()
      }
      state.advance_one()
      i = i + 1
    }
    if i == n {
      @core.Success(last, state)
    } else {
      @core.Failure(
        @core.ParseError::at(pos=state.pos, expected=n.to_string() + " chars"),
      )
    }
  })
}

///|
test "branch: alt restores cursor when first branch partially consumes" {
  let state = @core.State::new("ab")
  let p = alt(tconsume(3), tchar('b'))
  match (p.run)(state) {
    @core.Failure(_) => assert_eq(state.offset, 0)
    @core.Success(_, _) => assert_true(false)
  }
}

///|
test "branch: alt tries second branch from the original position" {
  let state = @core.State::new("ab")
  let p = alt(tconsume(3), tchar('a'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: alt keeps progress of a successful branch" {
  let state = @core.State::new("ab")
  let p = alt(tchar('a'), tchar('b'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: committed failure is not backtracked" {
  let state = @core.State::new("ab")
  let p = alt(commit(tconsume(3)), tchar('a'))
  match (p.run)(state) {
    @core.Success(_, _) => assert_true(false)
    @core.Failure(err) => {
      assert_true(err.committed())
      // The cursor stays where the committed branch left it.
      assert_eq(state.offset, 2)
    }
  }
}

///|
test "branch: attempt downgrades commit and rewinds" {
  let state = @core.State::new("ab")
  let p = alt(attempt(commit(tconsume(3))), tchar('a'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: alt merges errors from both arms" {
  let state = @core.State::new("z")
  let p = alt(tchar('a'), tchar('b'))
  match (p.run)(state) {
    @core.Success(_, _) => assert_true(false)
    @core.Failure(err) => {
      let expected = err.expected()
      assert_eq(expected.length(), 2)
      assert_eq(state.offset, 0)
    }
  }
}

///|
test "branch: nested alt respects truncation boundary" {
  // ((consume 2 | 'b') | 'a') on "ab": the inner alt must not leak the
  // progress of the failed consume into either alternative.
  let inner = alt(tconsume(3), tchar('b'))
  let outer = alt(inner, tchar('a'))
  let state = @core.State::new("ab")
  match (outer.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: choice tries alternatives in order" {
  let state = @core.State::new("ab")
  let p = choice([tchar('b'), tchar('a'), tchar('c')])
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: empty choice always fails without consuming" {
  let state = @core.State::new("ab")
  let p : @core.Parser[Char] = choice([])
  match (p.run)(state) {
    @core.Success(_, _) => assert_true(false)
    @core.Failure(_) => assert_eq(state.offset, 0)
  }
}

///|
test "branch: choice skips a partially consuming failed arm" {
  let state = @core.State::new("ab")
  let p = choice([tconsume(3), tconsume(2)])
  match (p.run)(state) {
    @core.Success(_, _) => assert_eq(state.offset, 2)
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: not_followed_by succeeds when the pattern is absent" {
  let state = @core.State::new("ab")
  let p = not_followed_by(tchar('b'))
  match (p.run)(state) {
    @core.Success(_, _) => assert_eq(state.offset, 0)
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: not_followed_by fails without consuming" {
  let state = @core.State::new("ab")
  let p = not_followed_by(tchar('a'))
  match (p.run)(state) {
    @core.Success(_, _) => assert_true(false)
    @core.Failure(_) => assert_eq(state.offset, 0)
  }
}

///|
test "branch: label keeps the committed flag" {
  let state = @core.State::new("z")
  let p = alt(label(commit(tchar('a')), "letter a"), tchar('z'))
  match (p.run)(state) {
    @core.Success(_, _) => assert_true(false)
    @core.Failure(err) => assert_true(err.committed())
  }
}

///|
test "branch: reject fails immediately" {
  let state = @core.State::new("abc")
  let p : @core.Parser[Char] = reject("never")
  match (p.run)(state) {
    @core.Success(_, _) => assert_true(false)
    @core.Failure(_) => assert_eq(state.offset, 0)
  }
}

///|
test "branch: succeed consumes nothing" {
  let state = @core.State::new("abc")
  let p = succeed(42)
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 42)
      assert_eq(state.offset, 0)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: recover can consume after failure" {
  let state = @core.State::new("ab")
  let p = recover(tchar('z'), fn(_) { tchar('a') })
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: alt over astral literals keeps code point alignment" {
  let state = @core.State::new("😀")
  let p = alt(tchar('中'), tchar('😀'))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.to_int(), 0x1F600)
      assert_eq(state.offset, 1)
      assert_true(state.is_eof())
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: recover rewinds before running the fallback" {
  let state = @core.State::new("ab")
  let p = recover(tconsume(3), fn(_) { tchar('a') })
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: recover keeps progress on success" {
  let state = @core.State::new("ab")
  let p = recover(tchar('a'), fn(_) { tchar('b') })
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v, 'a')
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}

///|
test "branch: alt on astral prefix does not split the pair" {
  let state = @core.State::new("😀🎉")
  let p = alt(tconsume(3), tconsume(1))
  match (p.run)(state) {
    @core.Success(v, _) => {
      assert_eq(v.to_int(), 0x1F600)
      assert_eq(state.offset, 1)
    }
    @core.Failure(_) => assert_true(false)
  }
}
