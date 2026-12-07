///| HTTP 方法枚举。

///| 标记为 `#non_exhaustive` 以允许未来添加新变体而不破坏下游匹配。

///| 若需更灵活的扩展性（如 WebDAV 的 LOCK/UNLOCK），可改用 `extenum Method`。

///|

///| HTTP method as an enum.

///| Marked `#non_exhaustive` to allow adding variants without breaking downstream matches.

///|
/// For more flexible extensibility (e.g. WebDAV LOCK/UNLOCK), use `extenum Method` instead.
#derive(Debug, Eq)
#non_exhaustive
pub(all) enum Method {
  GET
  POST
  PUT
  DELETE
  HEAD
  OPTIONS
  PATCH
  CONNECT
  TRACE
}

///|
pub extend Method with Eq::{not_equal, equal}

///|
pub extend Method with @debug.Debug::{to_repr}

///|
/// 实现 `Show` 特征，支持 `.to_string()` 点调用。
pub impl Show for Method with fn output(self, logger) {
  match self {
    GET => logger.write_string("GET")
    POST => logger.write_string("POST")
    PUT => logger.write_string("PUT")
    DELETE => logger.write_string("DELETE")
    HEAD => logger.write_string("HEAD")
    OPTIONS => logger.write_string("OPTIONS")
    PATCH => logger.write_string("PATCH")
    CONNECT => logger.write_string("CONNECT")
    TRACE => logger.write_string("TRACE")
  }
}

///|
pub extend Method with Show::{output, to_string}

///| HTTP 版本。

///|

///|
/// HTTP version.
#derive(Debug, Eq)
pub(all) struct Version {
  major : Int32
  minor : Int32
}

///|
pub extend Version with Eq::{not_equal, equal}

///|
pub extend Version with @debug.Debug::{to_repr}

///|
/// 实现 `Show` 特征，输出如 `"HTTP/1.1"`。
pub impl Show for Version with fn output(self, logger) {
  logger.write_string("HTTP/")
  logger.write_string(self.major.to_string())
  logger.write_string(".")
  logger.write_string(self.minor.to_string())
}

///|
pub extend Version with Show::{output, to_string}

///| HTTP 请求行：方法 + 路径 + 版本。

///|

///|
/// HTTP request line: method + path + version.
#derive(Debug, Eq)
pub(all) struct RequestLine {
  req_method : Method
  uri : String
  version : Version
}

///|
pub extend RequestLine with Eq::{not_equal, equal}

///|
pub extend RequestLine with @debug.Debug::{to_repr}

///| HTTP 头 — 键值对。

///|

///|
/// HTTP header as a key-value pair.
#derive(Debug, Eq)
pub(all) struct Header {
  name : String
  value : String
}

///|
pub extend Header with Eq::{not_equal, equal}

///|
pub extend Header with @debug.Debug::{to_repr}

///| 已解析的 HTTP 请求（请求行 + 头部）。

///|

///|
/// Parsed HTTP request (request line + headers).
#derive(Debug, Eq)
pub(all) struct Request {
  req_method : Method
  uri : String
  version : Version
  headers : Array[Header]
}

///|
pub extend Request with Eq::{not_equal, equal}

///|
pub extend Request with @debug.Debug::{to_repr}

///| URI 组件。

///|

///|
/// URI components (RFC 3986 subset).
#derive(Debug, Eq)
pub(all) struct Uri {
  scheme : String
  host : String
  port : Int32?
  path : String
  query : String?
  fragment : String?
}

///|
pub extend Uri with Eq::{not_equal, equal}

///|
pub extend Uri with @debug.Debug::{to_repr}

///| 将请求行格式化为字符串，如 `"GET /path HTTP/1.1"`。

///|

///|
/// Format the request line as a string.
pub fn RequestLine::to_string(self : RequestLine) -> String noraise {
  "\{self.req_method} \{self.uri} \{self.version.to_string()}"
}

///| 将头部格式化为字符串，如 `"Content-Type: text/html"`。

///|

///|
/// Format the header as a string.
pub fn Header::to_string(self : Header) -> String noraise {
  "\{self.name}: \{self.value}"
}

///| 将完整请求格式化为字符串。

///|

///|
/// Format the complete request as a string.
pub fn Request::to_string(self : Request) -> String noraise {
  let line = "\{self.req_method} \{self.uri} \{self.version.to_string()}"
  let headers = self.headers.map(fn(h) { h.to_string() }).join("\r\n")
  if headers == "" {
    line + "\r\n\r\n"
  } else {
    line + "\r\n" + headers + "\r\n\r\n"
  }
}

///| 将 URI 格式化为完整字符串。

///|

///|
/// Format the URI as a complete string.
pub fn Uri::to_string(self : Uri) -> String noraise {
  let mut s = "\{self.scheme}://\{self.host}"
  match self.port {
    Some(p) => s = s + ":\{p}"
    None => ()
  }
  s = s + self.path
  match self.query {
    Some(q) => s = s + "?\{q}"
    None => ()
  }
  match self.fragment {
    Some(f) => s = s + "#\{f}"
    None => ()
  }
  s
}

///| 当 `pred` 成立时持续消费字符，返回字符串。

///|

///|
/// Parse characters while predicate holds, returning the string.
fn take_while(pred : (Char) -> Bool, label_ : String) -> @core.Parser[String] {
  @sequence.map(@sequence.many(@char.satisfy(pred, label=label_)), fn(chars) {
    let mut s : String = ""
    for c in chars {
      s = s + c.to_string()
    }
    s
  })
}

///| 当 `pred` 成立时消费 1+ 字符，返回字符串。

///|

///|
/// Parse 1+ characters while predicate holds, returning the string.
fn take_while1(pred : (Char) -> Bool, label_ : String) -> @core.Parser[String] {
  @sequence.map(@sequence.many1(@char.satisfy(pred, label=label_)), fn(chars) {
    chars.fold(fn(acc, c) { acc + c.to_string() }, init="")
  })
}

///| 解析 CRLF 或 LF 行尾，丢弃结果。

///|

///|
/// Parse CRLF or LF line ending, discarding it.
fn crlf() -> @core.Parser[Unit] {
  @branch.alt(
    @sequence.map(@char.string("\r\n"), fn(_) { () }),
    @sequence.map(@char.string("\n"), fn(_) { () }),
  )
}

///| 尝试将字符串解析为 Int32，失败返回 None。

///|

///|
/// Try to parse a string as Int32, returning None on failure.
fn try_parse_int(s : String) -> Int32? {
  Some(@string.parse_int(s.to_string_view())) catch {
    _ => None
  }
}

///| 解析 1+ 数字字符为字符串。

///|

///|
/// Parse 1+ digits as a string.
fn digits1() -> @core.Parser[String] {
  take_while1(fn(c) { c >= '0' && c <= '9' }, "digit")
}

///| 解析 HTTP 方法：大写字母直到空格。

///|

///|
/// Parse an HTTP method: uppercase letters until space.
fn http_method() -> @core.Parser[Method] noraise {
  @sequence.bind(
    @char.take_while1(fn(c) { c >= 'A' && c <= 'Z' }, label="HTTP method"),
    fn(tok) {
      match tok {
        "GET" => @sequence.pure(GET)
        "POST" => @sequence.pure(POST)
        "PUT" => @sequence.pure(PUT)
        "DELETE" => @sequence.pure(DELETE)
        "HEAD" => @sequence.pure(HEAD)
        "OPTIONS" => @sequence.pure(OPTIONS)
        "PATCH" => @sequence.pure(PATCH)
        "CONNECT" => @sequence.pure(CONNECT)
        "TRACE" => @sequence.pure(TRACE)
        _ =>
          @core.Parser::of(fn(state) {
            @core.Failure(
              @core.ParseError::at(pos=state.pos, expected="HTTP method"),
            )
          })
      }
    },
  )
}

///| 解析请求目标（URI 路径）：非空格、非换行字符。

///|

///|
/// Parse the request target (URI path): non-space, non-CR, non-LF chars.
fn request_target() -> @core.Parser[String] {
  take_while1(fn(c) { c != ' ' && c != '\r' && c != '\n' }, "request target")
}

///| 解析 HTTP 版本：HTTP/X.Y

///|

///|
/// Parse HTTP version: HTTP/X.Y
fn http_version() -> @core.Parser[Version] {
  @sequence.bind(@char.string("HTTP/"), fn(_) {
    @sequence.bind(digits1(), fn(major_s) {
      let major = match try_parse_int(major_s) {
        Some(n) => n
        None => 0
      }
      @sequence.bind(@char.char('.'), fn(_) {
        @sequence.map(digits1(), fn(minor_s) {
          let minor = match try_parse_int(minor_s) {
            Some(n) => n
            None => 0
          }
          { major, minor, }
        })
      })
    })
  })
}

///| 解析 HTTP 请求行：`METHOD /path HTTP/1.1\r\n`

///|

///|
/// Parse an HTTP request line: `METHOD /path HTTP/1.1\r\n`
pub fn parse_request_line() -> @core.Parser[RequestLine] noraise {
  @sequence.bind(http_method(), fn(m) {
    @sequence.bind(@char.char(' '), fn(_) {
      @sequence.bind(request_target(), fn(uri) {
        @sequence.bind(@char.char(' '), fn(_) {
          @sequence.bind(http_version(), fn(v) {
            @sequence.map(crlf(), fn(_) { { req_method: m, uri, version: v, } })
          })
        })
      })
    })
  })
}

///| 解析单个头部行：`Key: Value\r\n`

///|

///|
/// RFC 7230 §3.2.6 token：头部名只能由 tchar 组成，任何分隔符（`()<>@,;:\"/[]?={}`）、
/// 空白与控制字符都不允许。此前实现只排除了 `:` 和 CR/LF，会把
/// `Bad Header: x`、`a@b: 1` 这类畸形请求当成合法请求。
fn header_is_token_char(c : Char) -> Bool {
  let n = c.to_int()
  if n <= 0x20 || n == 0x7F {
    return false
  }
  c != '(' &&
  c != ')' &&
  c != '<' &&
  c != '>' &&
  c != '@' &&
  c != ',' &&
  c != ';' &&
  c != ':' &&
  c != '\\' &&
  c != '"' &&
  c != '/' &&
  c != '[' &&
  c != ']' &&
  c != '?' &&
  c != '=' &&
  c != '{' &&
  c != '}'
}

///|
/// Parse a single header line: `Key: Value\r\n`
pub fn parse_header() -> @core.Parser[Header] noraise {
  @sequence.bind(take_while1(header_is_token_char, "header name"), fn(name) {
    @sequence.bind(@char.char(':'), fn(_) {
      // RFC 7230 §3.2.4: 冒号后是可选空白（OWS），"Host:x" 与 "Host:  x"
      // 都合法。旧实现强制至少一个空格，会把真实请求判成非法。
      @sequence.bind(
        @char.skip(
          @sequence.many(
            @char.satisfy(
              fn(c) { c == ' ' || c == '\t' },
              label="optional whitespace",
            ),
          ),
        ),
        fn(_) {
          @sequence.bind(
            take_while(
              fn(c) {
                // 字段值允许 HTAB 与可见字符；其余 C0 控制符与 DEL 会破坏
                // 后续日志/转发链路，必须在解析阶段就拒绝。
                c != '\r' &&
                c != '\n' &&
                c.to_int() != 0x7F &&
                !(c.to_int() < 0x20 && c != '\t')
              },
              "header value",
            ),
            fn(value_) {
              @sequence.map(crlf(), fn(_) { { name, value: value_, } })
            },
          )
        },
      )
    })
  })
}

///| 解析所有头部，直到空行。

///|

///|
/// Parse all headers until the empty line.
pub fn parse_headers() -> @core.Parser[Array[Header]] noraise {
  parse_headers_step([])
}

///| 递归收集头部行。

///|

///|
/// Recursively collect header lines.
fn parse_headers_step(acc : Array[Header]) -> @core.Parser[Array[Header]] {
  @branch.alt(
    @sequence.map(crlf(), fn(_) { acc }),
    @sequence.bind(parse_header(), fn(h : Header) {
      let new_acc = acc.copy()
      new_acc.push(h)
      parse_headers_step(new_acc)
    }),
  )
}

///| 解析完整的 HTTP 请求：请求行 + 头部 + 空行。

///|

///|
/// Parse a complete HTTP request: request line + headers + empty line.
pub fn parse_request() -> @core.Parser[Request] noraise {
  @sequence.bind(parse_request_line(), fn(rl) {
    @sequence.bind(parse_headers(), fn(headers) {
      @core.Parser::of(fn(state) {
        @core.Success(
          {
            req_method: rl.req_method,
            uri: rl.uri,
            version: rl.version,
            headers,
          },
          state,
        )
      })
    })
  })
}

///| 解析 URI scheme 部分（冒号前）。

///|

///|
/// Parse URI scheme (before colon).
fn uri_scheme() -> @core.Parser[String] {
  // RFC 3986 §3.1: scheme = ALPHA *( ALPHA / DIGIT / "+" / "-" / "." ).
  // Accepting "1http" or "a b" here would make `parse_uri_string` a weak
  // validator: callers do use it to decide whether a string is a URL.
  @sequence.bind(
    @char.satisfy(
      fn(c) { (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') },
      label="scheme letter",
    ),
    fn(first) {
      @sequence.map(
        take_while(
          fn(c) {
            (c >= 'a' && c <= 'z') ||
            (c >= 'A' && c <= 'Z') ||
            (c >= '0' && c <= '9') ||
            c == '+' ||
            c == '-' ||
            c == '.'
          },
          "scheme char",
        ),
        fn(rest) { first.to_string() + rest },
      )
    },
  )
}

///|
/// 主机名允许的字符：排除分隔符、空白与控制字符（保留非 ASCII 以支持 IRI）。
fn uri_is_host_char(c : Char) -> Bool {
  let n = c.to_int()
  n > 0x20 &&
  n != 0x7F &&
  c != ':' &&
  c != '/' &&
  c != '?' &&
  c != '#' &&
  c != '@' &&
  c != '[' &&
  c != ']' &&
  c != '\\' &&
  c != '"' &&
  c != '<' &&
  c != '>' &&
  c != '^' &&
  c != '`' &&
  c != '{' &&
  c != '|' &&
  c != '}'
}

///|
/// 路径 / 查询 / 片段允许的字符：可见字符（排除空白与 C0/DEL 控制字符）。
fn uri_is_visible(c : Char) -> Bool {
  let n = c.to_int()
  n > 0x20 && n != 0x7F
}

///| 解析 URI host 部分。

///|

///|
/// Parse URI host.
fn uri_host() -> @core.Parser[String] {
  take_while1(uri_is_host_char, "host")
}

///| 解析可选的 URI 端口号。

///|

///|
/// Parse optional URI port number.
fn uri_port() -> @core.Parser[Int32?] {
  @branch.alt(
    @sequence.bind(@char.char(':'), fn(_) {
      @sequence.bind(digits1(), fn(s) {
        match try_parse_int(s) {
          // RFC 3986: port = *DIGIT; a TCP/UDP port is 0..65535. Out-of-range
          // values must fail loudly instead of being reported as "no port".
          Some(n) if n >= 0 && n <= 65535 => @sequence.pure(Some(n))
          _ =>
            @core.Parser::of(fn(st) {
              @core.Failure(
                @core.ParseError::at(pos=st.pos, expected="port 0-65535").commit(),
              )
            })
        }
      })
    }),
    @sequence.pure(None),
  )
}

///| 解析 URI 路径。

///|

///|
/// Parse URI path.
fn uri_path() -> @core.Parser[String] {
  @branch.alt(
    @sequence.bind(@char.char('/'), fn(_) {
      @sequence.map(
        take_while(
          fn(c) { uri_is_visible(c) && c != '?' && c != '#' },
          "path char",
        ),
        fn(rest) { "/" + rest },
      )
    }),
    @sequence.pure("/"),
  )
}

///| 解析可选的 URI 查询字符串。

///|

///|
/// Parse optional URI query string.
fn uri_query() -> @core.Parser[String?] {
  @branch.alt(
    @sequence.bind(@char.char('?'), fn(_) {
      @sequence.map(
        take_while(fn(c) { uri_is_visible(c) && c != '#' }, "query char"),
        fn(s) { Some(s) },
      )
    }),
    @sequence.pure(None),
  )
}

///| 解析可选的 URI 片段标识符。

///|

///|
/// Parse optional URI fragment.
fn uri_fragment() -> @core.Parser[String?] {
  @branch.alt(
    @sequence.bind(@char.char('#'), fn(_) {
      @sequence.map(take_while(uri_is_visible, "fragment char"), fn(s) {
        Some(s)
      })
    }),
    @sequence.pure(None),
  )
}

///| 解析 URI 为其组件。

///|

///|
/// Parse a URI into its components.
pub fn parse_uri() -> @core.Parser[Uri] noraise {
  @sequence.bind(uri_scheme(), fn(scheme) {
    @sequence.bind(@char.string("://"), fn(_) {
      @sequence.bind(uri_host(), fn(host) {
        @sequence.bind(uri_port(), fn(port) {
          @sequence.bind(uri_path(), fn(path) {
            @sequence.bind(uri_query(), fn(query) {
              @sequence.map(uri_fragment(), fn(fragment) {
                { scheme, host, port, path, query, fragment, }
              })
            })
          })
        })
      })
    })
  })
}

///| 便捷函数：将 URI 字符串解析为 `Result`。

///|

///|
/// Convenience: parse a URI string into Result.
#warnings("-result_error_return")
pub fn parse_uri_string(
  input : String,
) -> Result[Uri, @core.ParseError] noraise {
  // 校验语义必须是「整串都是 URI」：parse 会接受前缀，
  // 于是 "https://a.com /ignored" 也能返回 Ok，调用方无法用它判断合法性。
  @core.Parser::parse_full(parse_uri(), input)
}

///| 便捷函数：将 HTTP 请求字符串解析为 `Result`。

///|

///|
/// Convenience: parse an HTTP request string into Result.
#warnings("-result_error_return")
pub fn parse_request_string(
  input : String,
) -> Result[Request, @core.ParseError] noraise {
  @core.Parser::parse_full(parse_request(), input)
}
