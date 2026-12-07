///| HTTP/URI 结构校验回归 — 字节级模糊暴露出的 5 个「接受不该接受的输入」。
/// Structural validation regressions found by byte-level fuzzing.

///|
fn http_reject_uri(text : String) -> Unit raise {
  match parse_uri_string(text) {
    Ok(u) => fail("expected rejection: \{text} -> \{u.to_string()}")
    Err(_) => ()
  }
}

///|
fn http_reject_request(text : String) -> Unit raise {
  match parse_request_string(text) {
    Ok(r) => fail("expected rejection: \{text} -> \{r.to_string()}")
    Err(_) => ()
  }
}

///|
test "uri: scheme must start with a letter and contain scheme chars only" {
  // 旧实现只要求「冒号前的任意字符」，于是这些全部被接受
  http_reject_uri("1http://example.com")
  http_reject_uri("+http://example.com")
  http_reject_uri("ht tp://example.com")
  http_reject_uri("://example.com")
  // 合法 scheme 继续通过
  for
    text in [
      "http://example.com", "h://x", "a+b-c.d://x", "HTTPS://example.com",
    ] {
    match parse_uri_string(text) {
      Ok(_) => ()
      Err(e) => fail("expected acceptance: \{text}: \{e.format()}")
    }
  }
}

///|
test "uri: host rejects spaces, controls and delimiters" {
  http_reject_uri("http://exa mple.com")
  http_reject_uri("http://example.com\n")
  http_reject_uri("http://exa\tmple.com")
  http_reject_uri("http://a@b")
  http_reject_uri("http://a\\b")
  for
    text in ["http://例子.测试", "http://127.0.0.1:80/", "http://a-b_c.d/"] {
    match parse_uri_string(text) {
      Ok(_) => ()
      Err(e) => fail("expected acceptance: \{text}: \{e.format()}")
    }
  }
}

///|
test "uri: port range is enforced, not silently dropped" {
  assert_true(parse_uri_string("http://a:65535/") is Ok(_))
  assert_true(parse_uri_string("http://a:0/") is Ok(_))
  // 旧实现把越界端口解析成 None（等于「没有端口」），这是最危险的一种宽容
  http_reject_uri("http://a:65536/")
  http_reject_uri("http://a:999999/")
  http_reject_uri("http://a:-1/")
}

///|
test "uri: convenience parser validates the whole string" {
  // 旧实现用 parse（前缀语义），尾部垃圾会被静默忽略
  http_reject_uri("https://a.com junk")
  http_reject_uri("https://a.com/path\nignored")
  assert_true(parse_uri_string("https://a.com/path") is Ok(_))
}

///|
test "request: header names follow the RFC token grammar" {
  http_reject_request("GET / HTTP/1.1\r\nBad Header: x\r\n\r\n")
  http_reject_request("GET / HTTP/1.1\r\na@b: 1\r\n\r\n")
  http_reject_request("GET / HTTP/1.1\r\nna,me: 1\r\n\r\n")
  http_reject_request("GET / HTTP/1.1\r\nna;me: 1\r\n\r\n")
  http_reject_request("GET / HTTP/1.1\r\nna\"me: 1\r\n\r\n")
  match parse_request_string("GET / HTTP/1.1\r\nX-Trace-Id: abc\r\n\r\n") {
    Ok(r) => assert_eq(r.headers.length(), 1)
    Err(e) => fail("expected acceptance: \{e.format()}")
  }
}

///|
test "request: optional whitespace after the header colon" {
  // RFC 7230 允许零个或多个 OWS；旧实现强制恰好一个空格
  for
    text in [
      "GET / HTTP/1.1\r\nHost:x\r\n\r\n", "GET / HTTP/1.1\r\nHost:   x\r\n\r\n",
      "GET / HTTP/1.1\r\nHost:\tx\r\n\r\n",
    ] {
    match parse_request_string(text) {
      Ok(r) => assert_eq(r.headers[0].value, "x")
      Err(e) => fail("expected acceptance: \{text}: \{e.format()}")
    }
  }
  // 冒号后直接 CRLF 是空值，不是错误
  match parse_request_string("GET / HTTP/1.1\r\nX:\r\n\r\n") {
    Ok(r) => assert_eq(r.headers[0].value, "")
    Err(e) => fail("expected empty header value: \{e.format()}")
  }
}

///|
test "request: header values reject C0 controls except HTAB" {
  http_reject_request("GET / HTTP/1.1\r\nX: a\u{1}b\r\n\r\n")
  http_reject_request("GET / HTTP/1.1\r\nX: a\u{1f}b\r\n\r\n")
  match parse_request_string("GET / HTTP/1.1\r\nX: a\tb\r\n\r\n") {
    Ok(r) => assert_eq(r.headers[0].value, "a\tb")
    Err(e) => fail("expected acceptance of HTAB: \{e.format()}")
  }
}
