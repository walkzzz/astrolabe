///| 规模正确性：大输入与深嵌套不能靠「递归到吐」通过。

///|
test "500 层嵌套数组：解析与序列化都正确" {
  let n = 500
  let src = "[".repeat(n) + "1" + "]".repeat(n)
  match parse(src) {
    Err(_) => assert_true(false)
    Ok(v) => assert_eq(v.stringify(), src)
  }
}

///|
test "嵌套深度超限：明确报错而不是栈溢出" {
  let n = MAX_DEPTH + 8
  let src = "[".repeat(n) + "1" + "]".repeat(n)
  match parse(src) {
    Ok(_) => assert_true(false)
    Err(e) => assert_true(e.expected().contains("nesting depth limit"))
  }
  // 对象走另一条递归路径，也要被同一把尺子拦住
  let obj_src = "{\"a\":".repeat(n) + "1" + "}".repeat(n)
  match parse(obj_src) {
    Ok(_) => assert_true(false)
    Err(e) => assert_true(e.expected().contains("nesting depth limit"))
  }
}

///|
test "1 MiB 字符串字面量" {
  let n = 1000000
  let src = "\"" + "a".repeat(n) + "\""
  match parse(src) {
    Err(_) => assert_true(false)
    Ok(v) =>
      match v {
        JStr(s) => assert_eq(s.length(), n)
        _ => assert_true(false)
      }
  }
}

///|
test "10 万元素数组：长度与首尾元素" {
  let n = 100000
  let mut src = "["
  let mut i = 0
  while i < n {
    if i > 0 {
      src = src + ","
    }
    src = src + (i % 7).to_string()
    i = i + 1
  }
  src = src + "]"
  match parse(src) {
    Err(_) => assert_true(false)
    Ok(v) =>
      match v {
        JArr(a) => {
          assert_eq(a.length(), n)
          assert_eq(a[0], JNum(0.0))
          assert_eq(a[n - 1].stringify(), "4")
        }
        _ => assert_true(false)
      }
  }
}
