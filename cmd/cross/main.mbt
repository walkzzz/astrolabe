///| 跨语言差分语料发射器 — 把「输入 / 我们的判定 / 我们的序列化」打到 stdout，
/// 由 `scripts/cross_json_diff.mjs` 用 Node 的 `JSON.parse` 对拍。
///
/// 输出格式（每行）：
///   <hex(utf8 input)> \t <OK|ERR> \t <hex(utf8 stringify) 或 ->
///
/// hex 是为了让任意字节（控制字符、孤立代理以外的 Unicode）都能安全穿过管道。

///|
fn cr_lcg(seed : Int32) -> (Int32, Int32) {
  let s = (seed * 75 + 74) % 65537
  (s, s)
}

///|
fn cr_hex_byte(b : Int32) -> String {
  let digits = "0123456789abcdef"
  digits.get_char(b / 16).unwrap().to_string() +
  digits.get_char(b % 16).unwrap().to_string()
}

///|
/// UTF-8 编码后转 hex（小写，无分隔）。
fn cr_hex(s : String) -> String {
  let mut out = ""
  for ch in s.to_array() {
    let c = ch.to_int()
    if c < 0x80 {
      out = out + cr_hex_byte(c)
    } else if c < 0x800 {
      out = out + cr_hex_byte(0xC0 + (c >> 6)) + cr_hex_byte(0x80 + (c & 0x3F))
    } else if c < 0x10000 {
      out = out +
        cr_hex_byte(0xE0 + (c >> 12)) +
        cr_hex_byte(0x80 + ((c >> 6) & 0x3F)) +
        cr_hex_byte(0x80 + (c & 0x3F))
    } else {
      out = out +
        cr_hex_byte(0xF0 + (c >> 18)) +
        cr_hex_byte(0x80 + ((c >> 12) & 0x3F)) +
        cr_hex_byte(0x80 + ((c >> 6) & 0x3F)) +
        cr_hex_byte(0x80 + (c & 0x3F))
    }
  }
  out
}

///|
fn cr_escape(s : String) -> String {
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
fn cr_str(seed : Int32) -> (String, Int32) {
  let pool : Array[String] = [
    "a", "Z", "0", "中文", "😀", "\n", "\"", "\\", "\t", "𝄞", " ", "é", "",
  ]
  let (s0, r0) = cr_lcg(seed)
  let n = r0 % 5
  let mut out = ""
  let mut s = s0
  let mut i = 0
  while i < n {
    let (ns, v) = cr_lcg(s)
    out = out + pool[v % pool.length()]
    s = ns
    i = i + 1
  }
  (out, s)
}

///|
fn cr_num(seed : Int32) -> (String, Int32) {
  let (s0, r0) = cr_lcg(seed)
  let (s1, r1) = cr_lcg(s0)
  let (s2, r2) = cr_lcg(s1)
  let kind = r0 % 4
  if kind == 0 {
    ((r1 % 100000).to_string(), s2)
  } else if kind == 1 {
    ("-" + (r1 % 1000).to_string(), s2)
  } else if kind == 2 {
    ((r1 % 1000).to_string() + "." + (r2 % 1000).to_string(), s2)
  } else {
    ((r1 % 100).to_string() + "e" + (r2 % 20).to_string(), s2)
  }
}

///|
fn cr_json(depth : Int32, seed : Int32) -> (String, Int32) {
  let (s0, r0) = cr_lcg(seed)
  let kinds = if depth <= 0 { 5 } else { 7 }
  let k = r0 % kinds
  if k == 0 {
    ("null", s0)
  } else if k == 1 {
    ("true", s0)
  } else if k == 2 {
    ("false", s0)
  } else if k == 3 {
    cr_num(s0)
  } else if k == 4 {
    let (raw, s1) = cr_str(s0)
    (cr_escape(raw), s1)
  } else if k == 5 {
    let (s1, r1) = cr_lcg(s0)
    let n = r1 % 4
    let mut out = "["
    let mut s = s1
    let mut i = 0
    while i < n {
      if i > 0 {
        out = out + ","
      }
      let (child, ns) = cr_json(depth - 1, s)
      out = out + child
      s = ns
      i = i + 1
    }
    (out + "]", s)
  } else {
    let (s1, r1) = cr_lcg(s0)
    let n = r1 % 4
    let mut out = "{"
    let mut s = s1
    let mut i = 0
    while i < n {
      if i > 0 {
        out = out + ","
      }
      out = out + "\"k" + i.to_string() + "\":"
      let (child, ns) = cr_json(depth - 1, s)
      out = out + child
      s = ns
      i = i + 1
    }
    (out + "}", s)
  }
}

///|
fn cr_emit(text : String) -> Unit {
  match @json.parse(text) {
    Ok(v) => println("\{cr_hex(text)}\tOK\t\{cr_hex(v.stringify())}")
    Err(_) => println("\{cr_hex(text)}\tERR\t-")
  }
}

///|
fn main {
  // 1) 合法文档：双方都应接受，且语义相等
  let mut seed = 987654
  let mut i = 0
  while i < 220 {
    let (doc, ns) = cr_json(4, seed)
    seed = ns
    cr_emit(doc)
    i = i + 1
  }
  // 2) 结构变异：接受/拒绝判定应一致
  let alphabet : Array[String] = [
    "{", "}", "[", "]", ",", ":", "\"", "\\", "0", "1", "-", ".", "e", " ", "a",
    "中", "\t",
  ]
  let mut j = 0
  while j < 160 {
    let (doc, ns) = cr_json(3, seed)
    seed = ns
    let (ms, m) = cr_lcg(seed)
    seed = ms
    let chars = doc.to_array()
    let pos = m % (chars.length() + 1)
    let mutated = if pos >= chars.length() {
      doc + alphabet[m % alphabet.length()]
    } else {
      chars[pos] = alphabet[m / 7 % alphabet.length()].get_char(0).unwrap()
      String::from_array(chars)
    }
    cr_emit(mutated)
    j = j + 1
  }
}
