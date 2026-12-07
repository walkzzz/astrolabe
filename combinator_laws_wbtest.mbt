///| 组合子代数律 — 随机生成表达式，验证与实现无关的等式。
/// Algebraic laws over randomly generated combinator expressions.
///
/// 这些性质只依赖 `Parser` 的对外语义（成功/失败、推进量、承诺标记），
/// 不依赖任何内部实现，所以既能抓实现回归，也能抓「某条分支偷偷多消耗了输入」
/// 这类只有在大语料上才暴露的问题。

///|
/// 极简表达式 AST：只保留会改变状态语义的构造。
enum LawAst {
  LChar(Char)
  LAny
  LSeq(LawAst, LawAst)
  LAlt(LawAst, LawAst)
  LMany(LawAst)
  LNot(LawAst)
  LAttempt(LawAst)
}

///|
/// 运行结果的可比投影。
struct LawOut {
  ok : Bool
  off : Int32
  val : String
  com : Bool
}

///|
fn law_show(o : LawOut) -> String {
  if o.ok {
    "ok@\{o.off}:\{o.val}"
  } else {
    "fail@\{o.off}:com=\{o.com}"
  }
}

///|
/// 失败时错误位置是「最深推进」的合成结果，不同结合顺序可以合法地不同，
/// 因此只比较 成功/失败 与承诺标记。
fn law_same(a : LawOut, b : LawOut) -> Bool {
  if a.ok != b.ok {
    false
  } else if a.ok {
    a.off == b.off && a.val == b.val
  } else {
    a.com == b.com
  }
}

///|
fn law_repr(ast : LawAst) -> String {
  match ast {
    LChar(c) => "\{c}"
    LAny => "."
    LSeq(l, r) => "(\{law_repr(l)}\{law_repr(r)})"
    LAlt(l, r) => "(\{law_repr(l)}|\{law_repr(r)})"
    LMany(l) => "(\{law_repr(l)})*"
    LNot(l) => "!(\{law_repr(l)})"
    LAttempt(l) => "?(\{law_repr(l)})"
  }
}

///|
/// 16 位安全线性同余，保证四后端结果一致。
fn law_rnd(seed : Int32) -> (Int32, Int32) {
  let s = (seed * 75 + 74) % 65537
  (s, s)
}

///|
fn law_gen(depth : Int32, seed : Int32) -> (LawAst, Int32) {
  let (s0, r0) = law_rnd(seed)
  let kinds = if depth <= 0 { 5 } else { 7 }
  let k = r0 % kinds
  if k == 0 {
    (LChar('a'), s0)
  } else if k == 1 {
    (LChar('b'), s0)
  } else if k == 2 {
    (LAny, s0)
  } else if k == 3 {
    (LChar('c'), s0)
  } else if k == 4 {
    (LSeq(LChar('a'), LChar('b')), s0)
  } else if k == 5 {
    let (l, s1) = law_gen(depth - 1, s0)
    let (r, s2) = law_gen(depth - 1, s1)
    match r0 % 4 {
      0 => (LSeq(l, r), s2)
      1 => (LAlt(l, r), s2)
      2 => (LMany(l), s2)
      _ => (LNot(r), s2)
    }
  } else {
    let (l, s1) = law_gen(depth - 1, s0)
    (LAttempt(l), s1)
  }
}

///|
fn law_interp(ast : LawAst) -> @core.Parser[String] {
  match ast {
    LChar(c) => @sequence.map(@char.char(c), fn(ch) { ch.to_string() })
    LAny => @sequence.map(@char.any_char(), fn(ch) { ch.to_string() })
    LSeq(l, r) => {
      let pl = law_interp(l)
      let pr = law_interp(r)
      @sequence.map(@sequence.seq2(pl, pr), fn(p) { p.0 + p.1 })
    }
    LAlt(l, r) => @branch.alt(law_interp(l), law_interp(r))
    LMany(l) => {
      let p = law_interp(l)
      @sequence.map(@sequence.many(p), fn(arr) {
        let mut out = ""
        for s in arr {
          out = out + s
        }
        out
      })
    }
    LNot(l) =>
      @sequence.map(@branch.not_followed_by(law_interp(l)), fn(_) { "" })
    LAttempt(l) => @branch.attempt(law_interp(l))
  }
}

///|
/// 判断表达式是否可能零宽成功（避免 `many` 无限循环）。
fn law_nullable(ast : LawAst) -> Bool {
  match ast {
    LChar(_) => false
    LAny => false
    LSeq(l, r) => law_nullable(l) && law_nullable(r)
    LAlt(l, r) => law_nullable(l) || law_nullable(r)
    LMany(_) => true
    LNot(_) => true
    LAttempt(l) => law_nullable(l)
  }
}

///|
fn law_run(p : @core.Parser[String], s : String) -> LawOut {
  let st = @core.State::new(s)
  match (p.run)(st) {
    @core.Success(v, st2) => { ok: true, off: st2.offset, val: v, com: false, }
    @core.Failure(e) =>
      { ok: false, off: e.pos().offset, val: "", com: e.committed(), }
  }
}

///|
fn law_inputs() -> Array[String] {
  ["", "a", "b", "ab", "ba", "aab", "abc", "cba", "aaaa", "abab", "x", "cab"]
}

///|
/// 生成 60 个深度 ≤3 的表达式。
fn law_exprs() -> Array[LawAst] {
  let out : Array[LawAst] = []
  let mut seed = 424242
  let mut i = 0
  while i < 60 {
    let (ast, ns) = law_gen(3, seed)
    out.push(ast)
    seed = ns
    i = i + 1
  }
  out
}

///|
test "law: evaluation is deterministic" {
  let mut checks = 0
  for ast in law_exprs() {
    let p = law_interp(ast)
    for s in law_inputs() {
      let a = law_run(p, s)
      let b = law_run(p, s)
      assert_eq(law_show(a), law_show(b))
      checks = checks + 1
    }
  }
  assert_true(checks >= 700)
}

///|
test "law: alt returns the first success unchanged" {
  let exprs = law_exprs()
  let mut checks = 0
  let mut i = 0
  while i + 1 < exprs.length() {
    let p = law_interp(exprs[i])
    let q = law_interp(exprs[i + 1])
    let both = @branch.alt(p, q)
    for s in law_inputs() {
      let op = law_run(p, s)
      if op.ok {
        assert_eq(law_show(law_run(both, s)), law_show(op))
        checks = checks + 1
      }
    }
    i = i + 2
  }
  assert_true(checks > 0)
}

///|
test "law: attempt makes any failure backtrackable" {
  let exprs = law_exprs()
  let mut checks = 0
  let mut i = 0
  while i + 1 < exprs.length() {
    let p = law_interp(exprs[i])
    let q = law_interp(exprs[i + 1])
    for s in law_inputs() {
      let op = law_run(p, s)
      if !op.ok {
        // p 失败后，attempt(p) 必须等价于「什么都没做」，于是整体等价于 q。
        let combined = law_run(@branch.alt(@branch.attempt(p), q), s)
        let only_q = law_run(q, s)
        assert_true(
          law_same(combined, only_q),
          msg="\{law_repr(exprs[i])} on \{s}",
        )
        checks = checks + 1
      }
    }
    i = i + 2
  }
  assert_true(checks > 0)
}

///|
test "law: alt is associative on observable outcomes" {
  let exprs = law_exprs()
  let mut checks = 0
  let mut i = 0
  while i + 2 < exprs.length() {
    let p = law_interp(exprs[i])
    let q = law_interp(exprs[i + 1])
    let r = law_interp(exprs[i + 2])
    let left = @branch.alt(@branch.alt(p, q), r)
    let right = @branch.alt(p, @branch.alt(q, r))
    for s in law_inputs() {
      assert_true(
        law_same(law_run(left, s), law_run(right, s)),
        msg="alt assoc: \{law_repr(exprs[i])} | \{law_repr(exprs[i + 1])} | \{law_repr(exprs[i + 2])} on \{s}",
      )
      checks = checks + 1
    }
    i = i + 3
  }
  assert_true(checks > 0)
}

///|
test "law: seq is associative and concatenates values" {
  let exprs = law_exprs()
  let mut checks = 0
  let mut i = 0
  while i + 2 < exprs.length() {
    let p = law_interp(exprs[i])
    let q = law_interp(exprs[i + 1])
    let r = law_interp(exprs[i + 2])
    let left = @sequence.map(@sequence.seq2(@sequence.seq2(p, q), r), fn(t) {
      t.0.0 + t.0.1 + t.1
    })
    let right = @sequence.map(@sequence.seq2(p, @sequence.seq2(q, r)), fn(t) {
      t.0 + t.1.0 + t.1.1
    })
    for s in law_inputs() {
      let a = law_run(left, s)
      let b = law_run(right, s)
      assert_eq(law_show(a), law_show(b))
      if a.ok {
        assert_eq(a.val, b.val)
      }
      checks = checks + 1
    }
    i = i + 3
  }
  assert_true(checks > 0)
}

///|
test "law: many reaches a fixpoint after the first pass" {
  let mut checks = 0
  for ast in law_exprs() {
    if law_nullable(ast) {
      continue
    }
    let p = law_interp(ast)
    let mp = @sequence.map(@sequence.many(p), fn(_arr) { "" })
    for s in law_inputs() {
      let first = law_run(mp, s)
      // 本库语义：序列中后续失败即承诺（`pbind` 会给错误打 commit），
      // 所以 `many` 只可能「成功」或「已承诺失败」，不允许静默吞掉输入后成功。
      assert_true(
        first.ok || first.com,
        msg="many neither succeeded nor committed: \{law_repr(ast)} on \{s}: \{law_show(first)}",
      )
      if first.ok && first.off > 0 {
        // 第二轮必须零消耗。
        let st = @core.State::new(s)
        st.advance_by(first.off)
        match (mp.run)(st) {
          @core.Success(v2, st2) => {
            assert_eq(st2.offset, first.off)
            assert_eq(v2.length(), 0)
            checks = checks + 1
          }
          @core.Failure(_) => fail("many must always succeed")
        }
      }
    }
  }
  assert_true(checks > 0)
}

///|
test "law: not_followed_by is the complement and consumes nothing" {
  let mut checks = 0
  for ast in law_exprs() {
    let p = law_interp(ast)
    let n = @sequence.map(@branch.not_followed_by(p), fn(_) { "" })
    for s in law_inputs() {
      let op = law_run(p, s)
      let on = law_run(n, s)
      assert_eq(on.ok, !op.ok)
      assert_eq(on.off, 0)
      checks = checks + 1
    }
  }
  assert_true(checks > 0)
}

///|
test "law: parse_full implies parse_prefix with empty remainder" {
  let mut checks = 0
  for ast in law_exprs() {
    let p = law_interp(ast)
    for s in law_inputs() {
      match p.parse_full(s) {
        Ok(v) =>
          match p.parse_prefix(s) {
            Ok(pair) => {
              assert_eq(pair.0, v)
              assert_eq(pair.1, "")
              checks = checks + 1
            }
            Err(e) =>
              fail("parse_prefix failed after parse_full: \{e.format()}")
          }
        Err(_) => ()
      }
    }
  }
  assert_true(checks > 0)
}

///|
test "law: recover only runs its fallback on failure" {
  let mut checks = 0
  for ast in law_exprs() {
    let p = law_interp(ast)
    let fallback = @sequence.pure("FALLBACK")
    let rec = @branch.recover(p, fn(_) { fallback })
    for s in law_inputs() {
      let op = law_run(p, s)
      let orc = law_run(rec, s)
      if op.ok {
        assert_eq(law_show(orc), law_show(op))
        checks = checks + 1
      } else if !op.com {
        assert_eq(orc.ok, true)
        assert_eq(orc.val, "FALLBACK")
        assert_eq(orc.off, 0)
        checks = checks + 1
      }
    }
  }
  assert_true(checks > 0)
}
