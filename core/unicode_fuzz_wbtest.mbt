///| 随机文本游标不变量 — 任意混合脚本输入，逐码点推进后状态必须自洽。
/// Randomized cursor invariants over mixed-script input.

///|
fn urnd(seed : Int32) -> (Int32, Int32) {
  let s = (seed * 75 + 74) % 65537
  (s, s)
}

///|
/// 生成随机混合文本，长度 0..8 个码点。
fn utext(seed : Int32) -> (String, Int32) {
  let pool : Array[String] = [
    "a", "中", "😀", "𝄞", "\n", "é", "😀😀", "中😀", "\t", "Z",
  ]
  let (s0, r0) = urnd(seed)
  let n = r0 % 9
  let mut out = ""
  let mut s = s0
  let mut i = 0
  while i < n {
    let (ns, v) = urnd(s)
    out = out + pool[v % pool.length()]
    s = ns
    i = i + 1
  }
  (out, s)
}

///|
test "core fuzz: advancing over random text stays in code-point space" {
  let mut seed = 2024
  let mut i = 0
  while i < 150 {
    let (text, ns) = utext(seed)
    seed = ns
    let state = State::new(text)
    let mut steps = 0
    while !state.is_eof() {
      assert_true(state.peek() is Some(_))
      state.advance_one()
      steps = steps + 1
      assert_true(steps <= text.char_length())
    }
    assert_eq(steps, text.char_length())
    assert_eq(state.offset, text.char_length())
    assert_eq(state.remaining(), 0)
    assert_eq(state.slice(0, state.offset), text)
    i = i + 1
  }
}

///|
test "core fuzz: advance_by saturates without panicking on every prefix" {
  let mut seed = 5150
  let mut i = 0
  while i < 60 {
    let (text, ns) = utext(seed)
    seed = ns
    let len = text.char_length()
    let mut n = 0
    while n <= len + 2 {
      let state = State::new(text)
      state.advance_by(n)
      assert_eq(state.offset, if n < len { n } else { len })
      assert_eq(state.slice(0, state.offset).char_length(), state.offset)
      n = n + 1
    }
    i = i + 1
  }
}
