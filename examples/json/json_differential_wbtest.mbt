///| 外部差分测试 — 与 MoonBit 官方 `moonbitlang/core/json` 对拍。
/// Differential testing against the reference JSON implementation.
///
/// 三条断言：
/// 1. 接受/拒绝判定一致（同一份语料，含合法、边界、非法、随机变异）；
/// 2. 参考实现序列化出的文本，我们必须能解析出等价值；
/// 3. 我们序列化出的文本，参考实现必须能解析，且再回到我们这里值不变。
///
/// 已知且被接受的差异（不在此文件放宽）：重复键语义（我们保留全部键值对，
/// 参考实现用 Map 覆盖）、嵌套上限（参考实现默认 128，我们不做上限）。

///|
/// 参考实现解析；None 表示拒绝。
fn ref_parse(text : String) -> @corejson.Json? {
  Some(@corejson.parse(text)) catch {
    _ => None
  }
}

///|
/// 固定语料：合法、边界、非法三类。
fn diff_corpus() -> Array[String] {
  [
    // --- 合法：标量 ---
    "null", "true", "false", "0", "-0", "1", "-1", "1.5", "-1.5", "1e10", "1E-10",
    "0.0001", "12345678901234567890", "1e308", "5e-324",
    // --- 合法：字符串 ---
     "\"\"", "\"a\"", "\"中文\"", "\"😀\"", "\"中文😀abc\"", "\"\\u00e9\"",
    "\"\\ud83d\\ude00\"", "\"\\uD83D\\uDE00\"", "\"a\\nb\"", "\"\\/\"", "\"\\\\\"",
    "\"\\\"q\\\"\"", "\"\\b\\f\\r\\t\"", "\"\\u0000\"", "\"\\u001f\"", "\"𝄞\"",
    "\"\\u007f\"",
    // --- 合法：容器 ---
     "[]", "[1,2,3]", "[[[]]]", "{}", "{\"a\":1}", "{\"a\":{\"b\":[1,2,{\"c\":null}]}}",
    " [ 1 , 2 ] ", "\n{\"a\" : 1}\r\n", "[true,false,null]", "{\"k\":[{}]}", "[[1.5e-3],[true]]",
    "{\"a\":[0],\"b\":{}}",
    // --- 合法：数字边界 ---
     "0.0", "-0.0", "1E+10", "2e-3", "0e0", "1234567890.12345",
    // --- 非法：字面量 / 结构 ---
     "", " ", "nul", "tru", "fals", "[1,]", "{\"a\":1,}", "{\"a\"}", "{\"a\":}",
    "\"abc", "'a'", "[1 2]", "NaN", "Infinity", "-Infinity", "{\"a\":1}x", "[,]",
    "{,}", "[}", "{]", "0x10", "1_000",
    // --- 非法：数字形式 ---
     "01", "00", "007", "-01", "1.", "1.e5", "1.0.0", "1e", "1e+", "1e--1", "-",
    "+",
    // --- 非法：转义 / 裸控制字符 ---
     "\"\\u12\"", "\"\\uZZZZ\"", "\"\\x41\"", "\"\t\"", "\"\n\"", "\"\r\"", "\"\u{1}\"",
    "\"\u{1f}\"",
  ]
}

///|
/// 断言语料上接受/拒绝判定完全一致；不一致直接列出并失败。
test "differential: accept/reject parity on the curated corpus" {
  let ours_ok_ref_err : Array[String] = []
  let ours_err_ref_ok : Array[String] = []
  for text in diff_corpus() {
    let ok_ours = match parse(text) {
      Ok(_) => true
      Err(_) => false
    }
    let ok_ref = match ref_parse(text) {
      Some(_) => true
      None => false
    }
    if ok_ours && !ok_ref {
      ours_ok_ref_err.push(text)
    } else if !ok_ours && ok_ref {
      ours_err_ref_ok.push(text)
    }
  }
  if ours_ok_ref_err.length() > 0 {
    println("we accept, reference rejects:")
    for t in ours_ok_ref_err {
      println("  \{t}")
    }
  }
  if ours_err_ref_ok.length() > 0 {
    println("we reject, reference accepts:")
    for t in ours_err_ref_ok {
      println("  \{t}")
    }
  }
  assert_eq(ours_ok_ref_err.length(), 0)
  assert_eq(ours_err_ref_ok.length(), 0)
}

///|
/// 双方都接受时，语义值必须一致：把参考值序列化后交给我们解析，再比较。
test "differential: semantic equality where both parsers accept" {
  let mut compared = 0
  for text in diff_corpus() {
    match (parse(text), ref_parse(text)) {
      (Ok(v), Some(j)) => {
        let rendered = j.stringify()
        match parse(rendered) {
          Ok(v2) => {
            assert_eq(v, v2)
            compared = compared + 1
          }
          Err(e) =>
            fail("cannot reparse reference output \{rendered}: \{e.format()}")
        }
      }
      _ => ()
    }
  }
  assert_true(compared >= 45)
}

///|
/// 我们序列化的结果必须被参考实现接受，且语义不变（跨实现 round-trip）。
test "differential: our output is valid for the reference implementation" {
  let mut checked = 0
  for text in diff_corpus() {
    match parse(text) {
      Ok(v) => {
        let mine = v.stringify()
        match ref_parse(mine) {
          Some(j) =>
            match parse(j.stringify()) {
              Ok(v2) => {
                assert_eq(v, v2)
                checked = checked + 1
              }
              Err(e) =>
                fail("reparse of \{j.stringify()} failed: \{e.format()}")
            }
          None => fail("reference rejects our output: \{mine}")
        }
      }
      Err(_) => ()
    }
  }
  assert_true(checked >= 45)
}

///|
/// 在生成文档上做单字符变异，逐例比对接受/拒绝判定（结构变异差分）。
test "differential: mutated generated documents keep parity" {
  let alphabet : Array[String] = [
    "{", "}", "[", "]", ",", ":", "\"", "\\", "0", "1", "-", ".", "e", " ", "\n",
    "a", "中",
  ]
  let mut seed = 777
  let mut i = 0
  let divergence : Array[String] = []
  while i < 120 {
    let (doc, ns) = fjson(3, seed)
    seed = ns
    let (ds, k) = frnd(seed)
    seed = ds
    let pos = k % (doc.length() + 1)
    let (ps, pick) = frnd(seed)
    seed = ps
    let ins = alphabet[pick % alphabet.length()]
    let chars = doc.to_array()
    let mutated = if pos >= chars.length() {
      doc + ins
    } else {
      chars[pos] = ins.get_char(0).unwrap()
      String::from_array(chars)
    }
    let ok_ours = match parse(mutated) {
      Ok(_) => true
      Err(_) => false
    }
    let ok_ref = match ref_parse(mutated) {
      Some(_) => true
      None => false
    }
    if ok_ours != ok_ref {
      divergence.push(mutated)
    }
    i = i + 1
  }
  if divergence.length() > 0 {
    println("divergences on mutated docs:")
    for t in divergence {
      println("  \{t}")
    }
  }
  assert_eq(divergence.length(), 0)
}
