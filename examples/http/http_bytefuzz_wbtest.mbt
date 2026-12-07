///| 字节级模糊 — 真实字节流的变异、截断与非法 UTF-8 解码。
/// Byte-level fuzzing for the HTTP/URI examples.
///
/// 字符级模糊只能覆盖「合法 Char 序列」；网络输入不是这样：它可能在任何
/// 字节处被截断、被翻转，甚至包含非法 UTF-8。这里先把语料编码成字节，
/// 在字节上做翻转/删除/插入，再用「替换非法序列」的容错解码还原成字符串，
/// 然后断言两件事：
///   1. 解析器不 panic（panic 会让测试直接失败）；
///   2. 任何 Ok 结果都满足结构不变量（scheme/host/port/path/header 名的形状）。

///|
/// 16 位安全线性同余（与 JSON 模糊同一参数，四后端结果一致）。
fn bfrnd(seed : Int32) -> (Int32, Int32) {
  let s = (seed * 75 + 74) % 65537
  (s, s)
}

///|
/// UTF-8 编码（测试侧独立实现，与被测解析器无关）。
fn bf_encode(s : String) -> Array[Int32] {
  let out : Array[Int32] = []
  for ch in s.to_array() {
    let c = ch.to_int()
    if c < 0x80 {
      out.push(c)
    } else if c < 0x800 {
      out.push(0xC0 + (c >> 6))
      out.push(0x80 + (c & 0x3F))
    } else if c < 0x10000 {
      out.push(0xE0 + (c >> 12))
      out.push(0x80 + ((c >> 6) & 0x3F))
      out.push(0x80 + (c & 0x3F))
    } else {
      out.push(0xF0 + (c >> 18))
      out.push(0x80 + ((c >> 12) & 0x3F))
      out.push(0x80 + ((c >> 6) & 0x3F))
      out.push(0x80 + (c & 0x3F))
    }
  }
  out
}

///|
/// 容错 UTF-8 解码：非法序列、截断序列一律替换为 U+FFFD。
fn bf_decode_lossy(bytes : Array[Int32]) -> String {
  let mut out = ""
  let n = bytes.length()
  let mut i = 0
  while i < n {
    let b = bytes[i]
    let need = if b < 0x80 {
      0
    } else if b >= 0xC2 && b <= 0xDF {
      1
    } else if b >= 0xE0 && b <= 0xEF {
      2
    } else if b >= 0xF0 && b <= 0xF4 {
      3
    } else {
      -1
    }
    let mut ok = need >= 0
    let mut cp = 0
    if need == 0 {
      cp = b
    } else if need > 0 {
      if i + need >= n {
        ok = false
      } else {
        cp = b & (0x7F >> need)
        let mut k = 1
        while k <= need {
          let cb = bytes[i + k]
          if cb < 0x80 || cb > 0xBF {
            ok = false
          }
          cp = (cp << 6) + (cb & 0x3F)
          k = k + 1
        }
        // 过长编码与代理区都视为非法
        if need == 2 && cp < 0x800 {
          ok = false
        }
        if need == 3 && cp < 0x10000 {
          ok = false
        }
        if cp >= 0xD800 && cp <= 0xDFFF {
          ok = false
        }
        if cp > 0x10FFFF {
          ok = false
        }
      }
    }
    if ok {
      match cp.to_char() {
        Some(ch) => out = out + ch.to_string()
        None => out = out + "\u{FFFD}"
      }
      i = i + need + 1
    } else {
      out = out + "\u{FFFD}"
      i = i + 1
    }
  }
  out
}

///|
fn bf_is_alpha(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
fn bf_is_scheme_char(c : Char) -> Bool {
  bf_is_alpha(c) || (c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.'
}

///|
/// Uri 结构不变量：这些必须对任意输入成立，否则解析器「接受」了不该接受的东西。
fn bf_uri_invariants(u : Uri) -> Unit raise {
  assert_true(u.scheme.length() > 0)
  assert_true(bf_is_alpha(u.scheme.get_char(0).unwrap()))
  for ch in u.scheme.to_array() {
    assert_true(bf_is_scheme_char(ch))
  }
  assert_true(u.host.length() > 0)
  for ch in u.host.to_array() {
    let c = ch.to_int()
    assert_false(c < 0x21 || c == 0x7F)
    assert_false(ch == '/' || ch == '?' || ch == '#' || ch == '@')
  }
  match u.port {
    Some(p) => assert_true(p >= 0 && p <= 65535)
    None => ()
  }
  assert_true(u.path.length() == 0 || u.path.get_char(0) == Some('/'))
  for ch in u.path.to_array() {
    assert_false(ch.to_int() < 0x20)
  }
}

///|
/// Request 结构不变量。
fn bf_request_invariants(r : Request) -> Unit raise {
  assert_true(r.uri.length() > 0)
  assert_true(r.version.major >= 0)
  assert_true(r.version.minor >= 0)
  for h in r.headers {
    assert_true(h.name.length() > 0)
    for ch in h.name.to_array() {
      let c = ch.to_int()
      assert_false(c <= 0x20 || c == 0x7F)
      assert_false(
        ch == ':' || ch == '(' || ch == ')' || ch == '<' || ch == '>',
      )
      assert_false(ch == '@' || ch == ',' || ch == ';' || ch == '"')
      assert_false(
        ch == '/' || ch == '[' || ch == ']' || ch == '?' || ch == '=',
      )
      assert_false(ch == '{' || ch == '}')
    }
    for ch in h.value.to_array() {
      assert_false(ch.to_int() < 0x20 && ch != '\t')
    }
  }
}

///|
fn bf_uri_corpus() -> Array[String] {
  [
    "https://example.com/path?q=1#frag", "http://localhost:8080/api/v2", "ftp://files.server.org/downloads/file.txt",
    "https://api.example.com:443/users?limit=10&offset=20#results", "http://127.0.0.1:80/",
    "https://例子.测试/路径?键=值#片段", "https://example.com/😀?emoji=😀",
    "scheme://host", "a://b", "not-a-uri", "", "://missing-scheme", "http://", "http://host:999999/",
    "http://host:-1/",
  ]
}

///|
fn bf_request_corpus() -> Array[String] {
  [
    "GET / HTTP/1.1\r\nHost: example.com\r\n\r\n", "POST /api/v2/users HTTP/1.0\r\nContent-Type: application/json\r\nContent-Length: 2\r\n\r\n",
    "DELETE /a/b/c HTTP/1.1\r\nX-Trace: abc-123\r\n\r\n", "PUT / HTTP/2.0\r\n\r\n",
    "GET /\r\n\r\n", "GET  / HTTP/1.1\r\n\r\n", "GARBAGE / HTTP/1.1\r\n\r\n", "GET / HTTP/1.1\r\nBad Header: x\r\n\r\n",
    "",
  ]
}

///|
test "byte fuzz: uri byte mutations never break invariants" {
  let mut checked = 0
  let mut seed = 2024
  for base in bf_uri_corpus() {
    let raw = bf_encode(base)
    let mut round = 0
    while round < 40 {
      let (s1, r1) = bfrnd(seed)
      let (s2, r2) = bfrnd(s1)
      let (s3, r3) = bfrnd(s2)
      seed = s3
      let mut_bytes = raw.copy()
      if mut_bytes.length() > 0 {
        let pos = r1 % mut_bytes.length()
        let op = r2 % 4
        if op == 0 {
          mut_bytes[pos] = r3 % 256
        } else if op == 1 {
          mut_bytes[pos] = mut_bytes[pos] ^ (1 << (r3 % 8))
        } else if op == 2 {
          ignore(mut_bytes.remove(pos))
        } else {
          mut_bytes.insert(pos, r3 % 256)
        }
      } else {
        mut_bytes.push(r3 % 256)
      }
      let text = bf_decode_lossy(mut_bytes)
      match parse_uri_string(text) {
        Ok(u) => bf_uri_invariants(u)
        Err(_) => ()
      }
      checked = checked + 1
      round = round + 1
    }
    // 全前缀截断：每一个字节边界都必须安全
    let mut cut = 0
    while cut <= raw.length() {
      let prefix : Array[Int32] = []
      let mut j = 0
      while j < cut {
        prefix.push(raw[j])
        j = j + 1
      }
      let text = bf_decode_lossy(prefix)
      match parse_uri_string(text) {
        Ok(u) => bf_uri_invariants(u)
        Err(_) => ()
      }
      cut = cut + 1
    }
  }
  assert_true(checked == 40 * bf_uri_corpus().length())
}

///|
test "byte fuzz: request byte mutations never break invariants" {
  let mut checked = 0
  let mut seed = 9091
  for base in bf_request_corpus() {
    let raw = bf_encode(base)
    let mut round = 0
    while round < 40 {
      let (s1, r1) = bfrnd(seed)
      let (s2, r2) = bfrnd(s1)
      let (s3, r3) = bfrnd(s2)
      seed = s3
      let mut_bytes = raw.copy()
      if mut_bytes.length() > 0 {
        let pos = r1 % mut_bytes.length()
        let op = r2 % 3
        if op == 0 {
          mut_bytes[pos] = r3 % 256
        } else if op == 1 {
          ignore(mut_bytes.remove(pos))
        } else {
          mut_bytes.insert(pos, r3 % 256)
        }
      } else {
        mut_bytes.push(r3 % 256)
      }
      let text = bf_decode_lossy(mut_bytes)
      match parse_request_string(text) {
        Ok(r) => bf_request_invariants(r)
        Err(_) => ()
      }
      checked = checked + 1
      round = round + 1
    }
    let mut cut = 0
    while cut <= raw.length() {
      let prefix : Array[Int32] = []
      let mut j = 0
      while j < cut {
        prefix.push(raw[j])
        j = j + 1
      }
      let text = bf_decode_lossy(prefix)
      match parse_request_string(text) {
        Ok(r) => bf_request_invariants(r)
        Err(_) => ()
      }
      cut = cut + 1
    }
  }
  assert_true(checked == 40 * bf_request_corpus().length())
}

///|
/// 非法 UTF-8 专项：孤立续字节、过长编码、代理区编码、5 字节序列。
test "byte fuzz: malformed utf-8 is replaced, not fatal" {
  let cases : Array[Array[Int32]] = [
    [0x80],
    [0xBF],
    [0xC0, 0x80],
    [0xE0, 0x80, 0x80],
    [0xF0, 0x80, 0x80, 0x80],
    [0xED, 0xA0, 0x80],
    [0xF8, 0x88, 0x80, 0x80, 0x80],
    [0xE4, 0xB8],
    [0xF0, 0x9F],
  ]
  for raw in cases {
    let text = bf_decode_lossy(raw)
    assert_true(text.length() > 0)
    let mut fffd = 0
    for ch in text.to_array() {
      if ch == '\u{FFFD}' {
        fffd = fffd + 1
      }
    }
    assert_true(fffd >= 1)
    ignore(parse_uri_string(text))
    ignore(parse_request_string(text))
  }
}
