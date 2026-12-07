// HTTP/1.1 报文边界（framing）层：把「头部 + 原始 body」变成一个确定的消息体。
//
// 这一层是请求走私（request smuggling）的经典战场，因此规则保守到近乎挑剔：
//   - `Transfer-Encoding` 只接受唯一的 `chunked`，且与 `Content-Length` 互斥；
//   - `Content-Length` 必须是纯十进制、可重复但必须完全一致、不得越界；
//   - 没有 framing 头时必须没有 body；
//   - chunked 必须严格 `size[;ext]CRLF data CRLF`，最后 `0CRLF [trailer] CRLF`，
//     且不允许在终止块之后还有字节。
//
// 所有长度都以**字节**计（先 UTF-8 编码），这也是唯一正确的计法。

///|
/// 报文边界错误。
#derive(Debug, Eq)
pub enum FramingError {
  ConflictingFraming
  UnsupportedTransferEncoding(String)
  InvalidContentLength(String)
  BodyLengthMismatch(expected~ : Int32, actual~ : Int32)
  UnexpectedBody(actual~ : Int32)
  BadChunk(reason~ : String)
  BadUtf8
}

///|
fn fr_trim(s : String) -> String {
  let cs = s.to_array()
  let mut a = 0
  let mut b = cs.length()
  while a < b && (cs[a] == ' ' || cs[a] == '\t') {
    a = a + 1
  }
  while b > a && (cs[b - 1] == ' ' || cs[b - 1] == '\t') {
    b = b - 1
  }
  String::from_array(cs[a:b])
}

///|
fn fr_lower(s : String) -> String {
  String::from_array(
    s
    .to_array()
    .map(fn(c) {
      let n = c.to_int()
      if n >= 65 && n <= 90 {
        Int32::unsafe_to_char(n + 32)
      } else {
        c
      }
    }),
  )
}

///|
fn fr_values(headers : Array[Header], name : String) -> Array[String] {
  let want = fr_lower(name)
  let out : Array[String] = []
  for h in headers {
    if fr_lower(h.name) == want {
      out.push(fr_trim(h.value))
    }
  }
  out
}

///|
fn fr_all_digits(s : String) -> Bool {
  if s.length() == 0 {
    return false
  }
  for ch in s.to_array() {
    let n = ch.to_int()
    if n < 48 || n > 57 {
      return false
    }
  }
  true
}

///|
fn fr_int(s : String) -> Result[Int32, FramingError] {
  if !fr_all_digits(s) || s.length() > 10 {
    return Err(InvalidContentLength(s))
  }
  let mut v = 0
  for ch in s.to_array() {
    let d = ch.to_int() - 48
    if v > (2147483647 - d) / 10 {
      return Err(InvalidContentLength(s))
    }
    v = v * 10 + d
  }
  Ok(v)
}

///|
fn fr_is_hex(b : Byte) -> Bool {
  let n = b.to_int()
  (n >= 48 && n <= 57) || (n >= 65 && n <= 70) || (n >= 97 && n <= 102)
}

///|
fn fr_hex_val(b : Byte) -> Int32 {
  let n = b.to_int()
  if n >= 48 && n <= 57 {
    n - 48
  } else if n >= 65 && n <= 70 {
    n - 55
  } else {
    n - 87
  }
}

///|
/// 严格解码 chunked body（不含头部），返回拼好的字节。
fn fr_chunked(bytes : Bytes) -> Result[Bytes, FramingError] {
  let out : Array[Byte] = []
  fr_chunk_at(bytes, 0, out)
}

///|
fn fr_chunk_at(
  bytes : Bytes,
  start_at : Int32,
  out : Array[Byte],
) -> Result[Bytes, FramingError] {
  let n = bytes.length()
  let mut i = start_at
  {
    let start = i
    while i < n && fr_is_hex(bytes.at(i)) {
      i = i + 1
    }
    if i == start {
      return Err(BadChunk(reason="chunk size"))
    }
    if i - start > 8 {
      return Err(BadChunk(reason="chunk size too long"))
    }
    let mut size = 0
    for k in start..<i {
      size = size * 16 + fr_hex_val(bytes.at(k))
    }
    if size < 0 {
      return Err(BadChunk(reason="chunk size overflow"))
    }
    // 可选的 chunk extension：忽略到行尾 CR 之前的一切
    if i < n && bytes.at(i).to_int() == 59 {
      while i < n && bytes.at(i).to_int() != 13 {
        i = i + 1
      }
    }
    if i + 1 >= n ||
      bytes.at(i).to_int() != 13 ||
      bytes.at(i + 1).to_int() != 10 {
      return Err(BadChunk(reason="chunk line terminator"))
    }
    i = i + 2
    if size == 0 {
      while true {
        if i + 1 < n &&
          bytes.at(i).to_int() == 13 &&
          bytes.at(i + 1).to_int() == 10 {
          i = i + 2
          break
        }
        if i >= n {
          return Err(BadChunk(reason="unterminated trailer"))
        }
        let ts = i
        while i < n && bytes.at(i).to_int() != 13 {
          i = i + 1
        }
        if i + 1 >= n || bytes.at(i + 1).to_int() != 10 {
          return Err(BadChunk(reason="unterminated trailer"))
        }
        let mut has_colon = false
        for k in ts..<i {
          if bytes.at(k).to_int() == 58 {
            has_colon = true
          }
        }
        if !has_colon {
          return Err(BadChunk(reason="malformed trailer"))
        }
        i = i + 2
      }
      if i != n {
        return Err(BadChunk(reason="data after last chunk"))
      }
      return Ok(Bytes::from_array(out))
    }
    if i + size > n {
      return Err(BadChunk(reason="chunk data truncated"))
    }
    for k in 0..<size {
      out.push(bytes.at(i + k))
    }
    i = i + size
    if i + 1 >= n ||
      bytes.at(i).to_int() != 13 ||
      bytes.at(i + 1).to_int() != 10 {
      return Err(BadChunk(reason="chunk data terminator"))
    }
    i = i + 2
  }
  fr_chunk_at(bytes, i, out)
}

///|
/// 按 HTTP/1.1 规则解出消息体。
///
/// `raw` 是头部之后、连接上剩余的原始文本；返回真正属于该消息的 body。
pub fn decode_body(
  headers : Array[Header],
  raw : String,
) -> Result[String, FramingError] noraise {
  decode_body_bytes(headers, @utf8.encode(raw))
}

///|
/// 同上，但以字节为单位——长度语义只在字节域成立。
pub fn decode_body_bytes(
  headers : Array[Header],
  raw_bytes : Bytes,
) -> Result[String, FramingError] noraise {
  let te = fr_values(headers, "transfer-encoding")
  let cl = fr_values(headers, "content-length")
  if te.length() > 0 {
    if cl.length() > 0 {
      return Err(ConflictingFraming)
    }
    if te.length() != 1 || fr_lower(te[0]) != "chunked" {
      return Err(UnsupportedTransferEncoding(te.join(",")))
    }
    match fr_chunked(raw_bytes) {
      Err(e) => Err(e)
      Ok(body) => Ok(@utf8.decode(body)) catch { _ => Err(BadUtf8) }
    }
  } else if cl.length() > 0 {
    let first = cl[0]
    for v in cl {
      if v != first {
        return Err(InvalidContentLength(v))
      }
    }
    match fr_int(first) {
      Err(e) => Err(e)
      Ok(expected) =>
        if expected != raw_bytes.length() {
          Err(BodyLengthMismatch(expected~, actual=raw_bytes.length()))
        } else {
          Ok(@utf8.decode(raw_bytes)) catch {
            _ => Err(BadUtf8)
          }
        }
    }
  } else if raw_bytes.length() > 0 {
    Err(UnexpectedBody(actual=raw_bytes.length()))
  } else {
    Ok("")
  }
}
