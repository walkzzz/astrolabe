// advance_by 的行列账本回归。
// 背景：初版 advance_by 只被"游标最终位置"的断言覆盖，line/column 从未被断言——
// 变异测试 M17（把 '\n' 当 '\r'）与 M18（列号从 0 起）都能存活。这里补两条口径：
//   1) 与 advance_one 逐字符推进的差分对照（Pos 三项全等、剩余长度全等）；
//   2) 换行、多换行、EOF 截断、非正增量、astral 字符的显式期望值。

///|
test "advance_by: line/column parity with advance_one" {
  let samples : Array[String] = [
    "", "abc", "\n", "a\nb", "ab\ncd\nef", "a\n\nb", "\n\n\n", "hello\nworld\n",
    "中文\n换行", "😀\n🎉",
  ]
  for sample in samples {
    let total = State::new(sample).remaining()
    for n in 0..<=total {
      let by_one = State::new(sample)
      let by_batch = State::new(sample)
      for _ in 0..<n {
        by_one.advance_one()
      }
      by_batch.advance_by(n)
      assert_eq(by_batch.pos.line, by_one.pos.line)
      assert_eq(by_batch.pos.column, by_one.pos.column)
      assert_eq(by_batch.pos.offset, by_one.pos.offset)
      assert_eq(by_batch.offset, by_one.offset)
      assert_eq(by_batch.remaining(), by_one.remaining())
    }
  }
}

///|
test "advance_by: explicit expectations across newlines" {
  // "a\nb" 走完 3 个 code point：换行一次 → 第 2 行第 1 列，'b' 之后第 2 列。
  let s = State::new("a\nb")
  s.advance_by(3)
  assert_eq(s.pos.line, 2)
  assert_eq(s.pos.column, 2)
  assert_eq(s.pos.offset, 3)
  assert_eq(s.offset, 3)
  // 停在新行开头：列号必须重置为 1（不是 0，也不是延续上一行的列号）。
  let t = State::new("ab\ncd")
  t.advance_by(3)
  assert_eq(t.pos.line, 2)
  assert_eq(t.pos.column, 1)
  // 连续换行：每个 '\n' 都记一行。
  let u = State::new("a\n\nb")
  u.advance_by(3)
  assert_eq(u.pos.line, 3)
  assert_eq(u.pos.column, 1)
}

///|
test "advance_by: clamps at end of input" {
  let s = State::new("ab")
  s.advance_by(99)
  assert_eq(s.pos.line, 1)
  assert_eq(s.pos.column, 3)
  assert_eq(s.pos.offset, 2)
  assert_eq(s.offset, 2)
  assert_true(s.is_eof())
  // 已在 EOF 上再推进：不越界、不改行列。
  s.advance_by(5)
  assert_eq(s.pos.column, 3)
  assert_eq(s.offset, 2)
}

///|
test "advance_by: non-positive increments are no-ops" {
  let s = State::new("abc")
  s.advance_by(0)
  s.advance_by(-7)
  assert_eq(s.pos.line, 1)
  assert_eq(s.pos.column, 1)
  assert_eq(s.pos.offset, 0)
  assert_eq(s.offset, 0)
  assert_eq(s.peek(), Some('a'))
}

///|
test "advance_by: astral characters count as one column" {
  let s = State::new("😀\n🎉")
  s.advance_by(1)
  assert_eq(s.pos.line, 1)
  assert_eq(s.pos.column, 2)
  s.advance_by(1)
  assert_eq(s.pos.line, 2)
  assert_eq(s.pos.column, 1)
  s.advance_by(1)
  assert_eq(s.pos.line, 2)
  assert_eq(s.pos.column, 2)
  assert_eq(s.offset, 3)
  assert_true(s.is_eof())
}
