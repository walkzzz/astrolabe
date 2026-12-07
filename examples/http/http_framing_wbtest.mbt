///| framing 层（Content-Length / Transfer-Encoding / chunked）的边界测试。

///|
fn fh(name : String, value : String) -> Header {
  { name, value, }
}

///|
fn fcl(n : Int32) -> Array[Header] {
  [fh("Content-Length", n.to_string())]
}

///|
fn fte(v : String) -> Array[Header] {
  [fh("Transfer-Encoding", v)]
}

///|
test "content-length: 接受、重复一致、按字节计长" {
  assert_eq(decode_body(fcl(6), "中文"), Ok("中文"))
  assert_eq(
    decode_body([fh("content-length", " 2 "), fh("Content-Length", "2")], "ab"),
    Ok("ab"),
  )
  // 3 个字节的 UTF-8 字符按字节算，不是按字符算
  assert_eq(decode_body(fcl(3), "中"), Ok("中"))
  assert_eq(
    decode_body(fcl(2), "中"),
    Err(BodyLengthMismatch(expected=2, actual=3)),
  )
}

///|
test "content-length: 非法与重复冲突" {
  assert_eq(decode_body(fcl(0), ""), Ok(""))
  assert_eq(
    decode_body([fh("Content-Length", "")], ""),
    Err(InvalidContentLength("")),
  )
  assert_eq(
    decode_body([fh("Content-Length", "abc")], ""),
    Err(InvalidContentLength("abc")),
  )
  assert_eq(
    decode_body([fh("Content-Length", "-1")], ""),
    Err(InvalidContentLength("-1")),
  )
  assert_eq(
    decode_body([fh("Content-Length", "01234567890")], ""),
    Err(InvalidContentLength("01234567890")),
  )
  assert_eq(
    decode_body([fh("Content-Length", "9999999999")], ""),
    Err(InvalidContentLength("9999999999")),
  )
  assert_eq(
    decode_body([fh("Content-Length", "2"), fh("Content-Length", "3")], "ab"),
    Err(InvalidContentLength("3")),
  )
}

///|
test "chunked: 基本、多块、扩展、trailer、大写十六进制" {
  assert_eq(
    decode_body(fte("chunked"), "4\r\nWiki\r\n5\r\npedia\r\n0\r\n\r\n"),
    Ok("Wikipedia"),
  )
  assert_eq(
    decode_body(fte("Chunked"), "a\r\n0123456789\r\n0\r\n\r\n"),
    Ok("0123456789"),
  )
  assert_eq(
    decode_body(fte("chunked"), "1;name=value\r\na\r\n0\r\n\r\n"),
    Ok("a"),
  )
  assert_eq(
    decode_body(fte("chunked"), "1\r\na\r\n0\r\nX-Trace: 1\r\nY: 2\r\n\r\n"),
    Ok("a"),
  )
  assert_eq(decode_body(fte("chunked"), "0\r\n\r\n"), Ok(""))
  // 分块切在 UTF-8 多字节字符中间也必须正确拼回
  let split : Array[Byte] = [
    b'1', b'\r', b'\n', b'\xE4', b'\r', b'\n', b'2', b'\r', b'\n', b'\xB8', b'\xAD',
    b'\r', b'\n', b'0', b'\r', b'\n', b'\r', b'\n',
  ]
  assert_eq(
    decode_body_bytes(fte("chunked"), Bytes::from_array(split)),
    Ok("中"),
  )
}

///|
test "chunked: 每一类畸形都必须拒绝" {
  let te = fte("chunked")
  assert_eq(
    decode_body(te, "\r\n0\r\n\r\n"),
    Err(BadChunk(reason="chunk size")),
  )
  assert_eq(
    decode_body(te, "000000001\r\na\r\n0\r\n\r\n"),
    Err(BadChunk(reason="chunk size too long")),
  )
  assert_eq(
    decode_body(te, "1\rX"),
    Err(BadChunk(reason="chunk line terminator")),
  )
  assert_eq(
    decode_body(te, "1\r\naX"),
    Err(BadChunk(reason="chunk data terminator")),
  )
  assert_eq(
    decode_body(te, "5\r\nab\r\n"),
    Err(BadChunk(reason="chunk data truncated")),
  )
  assert_eq(
    decode_body(te, "FFFFFFFF\r\nx"),
    Err(BadChunk(reason="chunk size overflow")),
  )
  assert_eq(
    decode_body(te, "0\r\n"),
    Err(BadChunk(reason="unterminated trailer")),
  )
  assert_eq(
    decode_body(te, "0\r\nX"),
    Err(BadChunk(reason="unterminated trailer")),
  )
  assert_eq(
    decode_body(te, "0\r\nnocolon\r\n\r\n"),
    Err(BadChunk(reason="malformed trailer")),
  )
  assert_eq(
    decode_body(te, "0\r\n\r\nx"),
    Err(BadChunk(reason="data after last chunk")),
  )
  assert_eq(decode_body(te, "1\r\na\r\n"), Err(BadChunk(reason="chunk size")))
}

///|
test "transfer-encoding 与 content-length 互斥" {
  assert_eq(
    decode_body(
      [fh("Transfer-Encoding", "chunked"), fh("Content-Length", "0")],
      "",
    ),
    Err(ConflictingFraming),
  )
  assert_eq(
    decode_body(fte("gzip"), ""),
    Err(UnsupportedTransferEncoding("gzip")),
  )
  assert_eq(
    decode_body(
      [fh("Transfer-Encoding", "chunked"), fh("Transfer-Encoding", "chunked")],
      "0\r\n\r\n",
    ),
    Err(UnsupportedTransferEncoding("chunked,chunked")),
  )
}

///|
test "没有 framing 头就不能有 body" {
  assert_eq(decode_body([], ""), Ok(""))
  assert_eq(decode_body([fh("Host", "a")], ""), Ok(""))
  assert_eq(decode_body([fh("Host", "a")], "x"), Err(UnexpectedBody(actual=1)))
}

///|
test "非法 UTF-8 的 body 必须报错而不是替换" {
  let bad : Bytes = Bytes::from_array([b'\xFF', b'\xFE'])
  assert_eq(decode_body_bytes(fcl(2), bad), Err(BadUtf8))
  let raw = Bytes::from_array([
    b'2', b'\r', b'\n', b'\xFF', b'\xFE', b'\r', b'\n', b'0', b'\r', b'\n', b'\r',
    b'\n',
  ])
  assert_eq(decode_body_bytes(fte("chunked"), raw), Err(BadUtf8))
}

///|
test "chunked 字节级模糊：不 panic、结果确定、接受即自洽" {
  let seeds : Array[String] = [
    "4\r\nWiki\r\n5\r\npedia\r\n0\r\n\r\n", "1;e\r\na\r\n0\r\nX: 1\r\n\r\n", "a\r\n0123456789\r\n0\r\n\r\n",
    "0\r\n\r\n", "3\r\n中\r\n0\r\n\r\n",
  ]
  let mut seed : Int32 = 20241207
  for s in seeds {
    let base = @utf8.encode(s).to_array()
    let mut trial = 0
    while trial < 60 {
      let bytes = base.copy()
      seed = (seed * 75 + 74) % 65537
      let pos = seed.to_int() % (bytes.length() + 1)
      seed = (seed * 75 + 74) % 65537
      let op = seed.to_int() % 3
      let mutated : Bytes = if op == 0 && pos < bytes.length() {
        bytes[pos] = bytes[pos] + b'\x01'
        Bytes::from_array(bytes)
      } else if op == 1 && pos < bytes.length() {
        let arr : Array[Byte] = []
        for k in 0..<bytes.length() {
          if k != pos {
            arr.push(bytes[k])
          }
        }
        Bytes::from_array(arr)
      } else {
        let arr : Array[Byte] = []
        for k in 0..<bytes.length() {
          if k == pos {
            arr.push(b'\r')
          }
          arr.push(bytes[k])
        }
        Bytes::from_array(arr)
      }
      let first = decode_body_bytes(
        [fh("Transfer-Encoding", "chunked")],
        mutated,
      )
      let second = decode_body_bytes(
        [fh("Transfer-Encoding", "chunked")],
        mutated,
      )
      assert_eq(first, second)
      match first {
        Ok(body) => assert_true(@utf8.encode(body).length() <= mutated.length())
        Err(_) => ()
      }
      trial = trial + 1
    }
  }
}

///|
test "请求 + framing 串起来：头部决定 body 边界" {
  let req = @core.Parser::parse(
    parse_request(),
    "POST /upload HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\n\r\nhello",
  )
  match req {
    Err(_) => assert_true(false)
    Ok(r) => assert_eq(decode_body(r.headers, "hello"), Ok("hello"))
  }
}
