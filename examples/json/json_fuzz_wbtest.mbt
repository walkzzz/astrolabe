///| JSON 随机回归 — 确定性生成器构造文档，验证「解析 → 序列化 → 再解析」稳定。
/// Deterministic fuzzing: parse(stringify(parse(x))) must be a fixed point.

///|
/// 16 位安全线性同余（乘积 < 5e6，四后端结果一致）。
fn frnd(seed : Int32) -> (Int32, Int32) {
  let s = (seed * 75 + 74) % 65537
  (s, s)
}

///|
/// 独立实现的 JSON 字符串转义（测试侧写入器，与被测实现互为对照）。
fn fesc(s : String) -> String {
  let hex = "0123456789abcdef"
  let mut out = "\""
  for ch in s.to_array() {
    let code = ch.to_int()
    if ch == '"' {
      out = out + "\\\""
    } else if ch == '\\' {
      out = out + "\\\\"
    } else if ch == '\n' {
      out = out + "\\n"
    } else if ch == '\r' {
      out = out + "\\r"
    } else if ch == '\t' {
      out = out + "\\t"
    } else if code < 0x20 {
      out = out +
        "\\u00" +
        hex.get_char(code / 16).unwrap().to_string() +
        hex.get_char(code % 16).unwrap().to_string()
    } else {
      out = out + ch.to_string()
    }
  }
  out + "\""
}

///|
/// 生成随机原始字符串（含中文、emoji、音符、控制字符、引号、反斜杠）。
fn fstr(seed : Int32) -> (String, Int32) {
  let pool : Array[String] = [
    "a", "Z", "0", "中文", "😀", "\n", "\"", "\\", "\t", "𝄞", " ", "é",
  ]
  let (s0, r0) = frnd(seed)
  let n = r0 % 5
  let mut out = ""
  let mut s = s0
  let mut i = 0
  while i < n {
    let (ns, v) = frnd(s)
    out = out + pool[v % pool.length()]
    s = ns
    i = i + 1
  }
  (out, s)
}

///|
/// 生成随机 JSON 文档文本。
fn fjson(depth : Int32, seed : Int32) -> (String, Int32) {
  let (s0, r0) = frnd(seed)
  let kinds = if depth <= 0 { 5 } else { 7 }
  let kind = r0 % kinds
  if kind == 0 {
    ("null", s0)
  } else if kind == 1 {
    ("true", s0)
  } else if kind == 2 {
    ("false", s0)
  } else if kind == 3 {
    let (s1, n) = frnd(s0)
    ((n % 100000).to_string(), s1)
  } else if kind == 4 {
    let (raw, s1) = fstr(s0)
    (fesc(raw), s1)
  } else if kind == 5 {
    farr(depth - 1, s0)
  } else {
    fobj(depth - 1, s0)
  }
}

///|
fn farr(depth : Int32, seed : Int32) -> (String, Int32) {
  let (s0, r0) = frnd(seed)
  let n = r0 % 4
  let mut out = "["
  let mut s = s0
  let mut i = 0
  while i < n {
    if i > 0 {
      out = out + ","
    }
    let (child, ns) = fjson(depth, s)
    out = out + child
    s = ns
    i = i + 1
  }
  (out + "]", s)
}

///|
fn fobj(depth : Int32, seed : Int32) -> (String, Int32) {
  let (s0, r0) = frnd(seed)
  let n = r0 % 4
  let mut out = "{"
  let mut s = s0
  let mut i = 0
  while i < n {
    if i > 0 {
      out = out + ","
    }
    out = out + "\"k" + i.to_string() + "\":"
    let (child, ns) = fjson(depth, s)
    out = out + child
    s = ns
    i = i + 1
  }
  (out + "}", s)
}

///|
/// 序列化结果里不允许出现未转义的控制字符。
fn fno_raw_control(s : String) -> Bool {
  for ch in s.to_array() {
    if ch.to_int() < 0x20 {
      return false
    }
  }
  true
}

///|
test "json fuzz: 200 generated documents are parse/stringify fixed points" {
  let mut seed = 12345
  let mut i = 0
  while i < 200 {
    let (text, ns) = fjson(4, seed)
    seed = ns
    match parse(text) {
      Ok(v) => {
        let once = v.stringify()
        assert_true(fno_raw_control(once))
        match parse(once) {
          Ok(v2) => {
            let twice = v2.stringify()
            assert_eq(twice, once)
            assert_true(v == v2)
          }
          Err(e) =>
            fail(
              "reparse failed #" +
              i.to_string() +
              ": " +
              once +
              " / " +
              e.format(),
            )
        }
      }
      Err(e) =>
        fail(
          "parse failed #" + i.to_string() + ": " + text + " / " + e.format(),
        )
    }
    i = i + 1
  }
}

///|
test "json fuzz: deeper nesting keeps the round-trip stable" {
  let mut seed = 777
  let mut i = 0
  while i < 80 {
    let (text, ns) = fjson(6, seed)
    seed = ns
    match parse(text) {
      Ok(v) =>
        assert_eq(parse(v.stringify()).unwrap().stringify(), v.stringify())
      Err(e) =>
        fail(
          "parse failed #" + i.to_string() + ": " + text + " / " + e.format(),
        )
    }
    i = i + 1
  }
}

///|
test "json fuzz: arbitrary token soup never panics and Ok results are stable" {
  let alphabet : Array[String] = [
    "{", "}", "[", "]", ",", ":", "\"", "\\", "u", "d", "8", "3", "a", " ", "\n",
    "0", "-", ".", "e", "😀", "中", "\u0001", "null", "true",
  ]
  let mut seed = 424242
  let mut i = 0
  while i < 300 {
    let (s0, r0) = frnd(seed)
    let n = r0 % 10
    let mut text = ""
    let mut s = s0
    let mut j = 0
    while j < n {
      let (ns, v) = frnd(s)
      text = text + alphabet[v % alphabet.length()]
      s = ns
      j = j + 1
    }
    seed = s
    match parse(text) {
      Ok(v) => {
        let once = v.stringify()
        assert_true(fno_raw_control(once))
        assert_eq(parse(once).unwrap().stringify(), once)
      }
      Err(_) => ()
    }
    i = i + 1
  }
}
