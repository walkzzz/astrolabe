///| JSON 值类型 — JSON 解析的输出。

///|

///|
/// JSON value type — the output of JSON parsing.
#derive(Debug, Eq)
pub(all) enum JValue {
  JNull
  JBool(Bool)
  JNum(Double)
  JStr(String)
  JArr(Array[JValue])
  JObj(Array[(String, JValue)])
}

///|
pub extend JValue with Eq::{not_equal, equal}

///|
pub extend JValue with @debug.Debug::{to_repr}

///| 对字符串进行 JSON 转义处理（内部辅助函数）。

///|

///|
/// Internal helper: escape a string for JSON output.
fn stringify_string(s : String) -> String {
  let hexdigits = "0123456789abcdef"
  let mut result : String = "\""
  // Iterate over code points, never over UTF-16 code units: a surrogate pair
  // such as an emoji occupies two units but one code point, so indexing with
  // `s.length()` would step into the middle of the pair and panic.
  for ch in s.to_array() {
    let code = ch.to_int()
    if ch == '"' {
      result = result + "\\\""
    } else if ch == '\\' {
      result = result + "\\\\"
    } else if ch == '\n' {
      result = result + "\\n"
    } else if ch == '\r' {
      result = result + "\\r"
    } else if ch == '\t' {
      result = result + "\\t"
    } else if code < 0x20 {
      result = result +
        "\\u00" +
        hexdigits.get_char(code / 16).unwrap().to_string() +
        hexdigits.get_char(code % 16).unwrap().to_string()
    } else {
      result = result + ch.to_string()
    }
  }
  result = result + "\""
  result
}

///| 将 `JValue` 转换为 JSON 字符串表示。

///|

///|
/// Convert a `JValue` to its JSON string representation.
pub fn JValue::stringify(self : JValue) -> String noraise {
  match self {
    JNull => "null"
    JBool(b) => if b { "true" } else { "false" }
    JNum(d) => d.to_string()
    JStr(s) => stringify_string(s)
    JArr(arr) => {
      let parts = arr.map(fn(v) { v.stringify() })
      "[\{parts.join(", ")}]"
    }
    JObj(pairs) => {
      let parts = pairs.map(fn(p) {
        stringify_string(p.0) + ": " + p.1.stringify()
      })
      "{\{parts.join(", ")}}"
    }
  }
}

///| 尝试将字符串解析为 Double，失败返回 None。

///|

///|
/// Try to parse a string as Double, returning None on failure.
fn try_parse_double(s : String) -> Double? {
  Some(@string.parse_double(s.to_string_view())) catch {
    _ => None
  }
}

///|
/// 将 4 位十六进制字符串解析为码点数值，失败返回 None。
/// Parse four hex digits into a code point value, or None on malformed input.
fn hex4_to_code(s : String) -> Int32? {
  if s.length() != 4 {
    return None
  }
  let mut code : Int32 = 0
  for i in 0..<4 {
    let c = s.get_char(i).unwrap()
    let n = c.to_int()
    let digit : Int32 = if n >= '0'.to_int() && n <= '9'.to_int() {
      n - '0'.to_int()
    } else if n >= 'a'.to_int() && n <= 'f'.to_int() {
      n - 'a'.to_int() + 10
    } else if n >= 'A'.to_int() && n <= 'F'.to_int() {
      n - 'A'.to_int() + 10
    } else {
      return None
    }
    code = code * 16 + digit
  }
  Some(code)
}

///| 从 state 收集连续数字到字符串。

///|

///|
/// Collect consecutive digits from state into a string.
fn collect_digits(state : @core.State) -> String {
  let mut acc : String = ""
  let done : Bool = false
  while !done {
    match state.peek() {
      Some(ch) if ch >= '0' && ch <= '9' => {
        state.advance_one()
        acc = acc + ch.to_string()
      }
      _ => break
    }
  }
  acc
}

///| 解析 JSON 空白符（空格、制表符、换行），丢弃结果。

///|

///|
/// Parse JSON whitespace (space, tab, newline), discarding the result.
fn ws() -> @core.Parser[Unit] {
  @char.skip(
    @sequence.many(
      @char.satisfy(
        fn(c) { c == ' ' || c == '\t' || c == '\n' || c == '\r' },
        label="whitespace",
      ),
    ),
  )
}

///| 解析字面量 `null`。

///|

///|
/// Parse the literal `null`.
fn null_() -> @core.Parser[JValue] {
  @sequence.map(@char.string("null"), fn(_) { JNull })
}

///| 解析 JSON 布尔值（`true` / `false`）。

///|

///|
/// Parse a JSON boolean (`true` / `false`).
fn bool_() -> @core.Parser[JValue] {
  @branch.alt(
    @sequence.map(@char.string("true"), fn(_) { JBool(true) }),
    @sequence.map(@char.string("false"), fn(_) { JBool(false) }),
  )
}

///| 解析 JSON 数字。

///|

///|
/// Parse a JSON number.
fn number() -> @core.Parser[JValue] {
  @core.Parser::of(fn(state) {
    let negative = match state.peek() {
      Some('-') => {
        state.advance_one()
        true
      }
      _ => false
    }
    let int_part = collect_digits(state)
    if int_part.length() == 0 {
      return @core.Failure(
        @core.ParseError::at(pos=state.pos, expected="number"),
      )
    }
    // RFC 8259: an integer part is either a single `0` or a non-zero digit
    // followed by digits. `01`, `00` and `-0123` are not JSON numbers.
    if int_part.length() > 1 && int_part.get_char(0) == Some('0') {
      return @core.Failure(
        @core.ParseError::at(pos=state.pos, expected="no leading zero"),
      )
    }
    let frac_part : String = match state.peek() {
      Some('.') => {
        state.advance_one()
        let frac = collect_digits(state)
        // The fraction is `1*DIGIT`, so a bare '.' is not a number.
        if frac.length() == 0 {
          return @core.Failure(
            @core.ParseError::at(pos=state.pos, expected="digit after '.'"),
          )
        }
        "." + frac
      }
      _ => ""
    }
    let exp_part : String = match state.peek() {
      Some('e') => {
        state.advance_one()
        parse_exp(state)
      }
      Some('E') => {
        state.advance_one()
        parse_exp(state)
      }
      _ => ""
    }
    let num_str : String = (if negative { "-" } else { "" }) +
      int_part +
      frac_part +
      exp_part
    match try_parse_double(num_str) {
      Some(d) => @core.Success(JNum(d), state)
      None =>
        @core.Failure(
          @core.ParseError::at(pos=state.pos, expected="valid number"),
        )
    }
  })
}

///| 解析 'e'/'E' 之后的指数部分。

///|

///|
/// Parse the exponent part after 'e'/'E'.
fn parse_exp(state : @core.State) -> String {
  let sign : String = match state.peek() {
    Some('+') => {
      state.advance_one()
      "+"
    }
    Some('-') => {
      state.advance_one()
      "-"
    }
    _ => ""
  }
  let exp = collect_digits(state)
  "e" + sign + exp
}

///| 解析 JSON 字符串（含转义序列）。

///|

///|
/// Parse a JSON string (with escape sequences).
fn string_() -> @core.Parser[JValue] {
  @core.Parser::of(fn(state) {
    match state.peek() {
      Some('"') => {
        state.advance_one()
        match parse_string_body(state) {
          @core.Failure(err) => @core.Failure(err)
          @core.Success(s, st) => @core.Success(JStr(s), st)
        }
      }
      _ =>
        @core.Failure(
          @core.ParseError::at(pos=state.pos, expected="JSON string"),
        )
    }
  })
}

///| 内部：解析开引号后的字符串主体。

///|

///|
/// Internal: parse the string body after the opening quote.
fn parse_string_body(state : @core.State) -> @core.ParseResult[String] {
  let mut acc : String = ""
  let done : Bool = false
  while !done {
    match state.peek() {
      None =>
        return @core.Failure(
          @core.ParseError::at(pos=state.pos, expected="closing \""),
        )
      Some('"') => {
        state.advance_one()
        break
      }
      Some('\\') => {
        state.advance_one()
        match state.peek() {
          Some('"') => {
            state.advance_one()
            acc = acc + "\""
          }
          Some('\\') => {
            state.advance_one()
            acc = acc + "\\"
          }
          Some('/') => {
            state.advance_one()
            acc = acc + "/"
          }
          Some('n') => {
            state.advance_one()
            acc = acc + "\n"
          }
          Some('r') => {
            state.advance_one()
            acc = acc + "\r"
          }
          Some('t') => {
            state.advance_one()
            acc = acc + "\t"
          }
          Some('b') => {
            state.advance_one()
            acc = acc + "\u{8}"
          }
          Some('f') => {
            state.advance_one()
            acc = acc + "\u{c}"
          }
          Some('u') => {
            state.advance_one()
            let hex = state.slice(state.offset, state.offset + 4)
            state.advance_by(4)
            match hex4_to_code(hex) {
              None =>
                return @core.Failure(
                  @core.ParseError::at(pos=state.pos, expected="4 hex digits"),
                )
              Some(code) =>
                if code >= 0xD800 && code <= 0xDBFF {
                  // High surrogate: JSON encodes astral code points as a pair
                  // of \uXXXX escapes, so the next two characters must be the
                  // low half of that pair.
                  if state.peek() != Some('\\') {
                    return @core.Failure(
                      @core.ParseError::at(
                        pos=state.pos,
                        expected="low surrogate escape",
                      ),
                    )
                  }
                  state.advance_one()
                  if state.peek() != Some('u') {
                    return @core.Failure(
                      @core.ParseError::at(
                        pos=state.pos,
                        expected="low surrogate escape",
                      ),
                    )
                  }
                  state.advance_one()
                  let hex2 = state.slice(state.offset, state.offset + 4)
                  state.advance_by(4)
                  match hex4_to_code(hex2) {
                    Some(lo) if lo >= 0xDC00 && lo <= 0xDFFF => {
                      let cp = 0x10000 + ((code - 0xD800) << 10) + (lo - 0xDC00)
                      match cp.to_char() {
                        Some(ch) => acc = acc + ch.to_string()
                        None =>
                          return @core.Failure(
                            @core.ParseError::at(
                              pos=state.pos,
                              expected="valid code point",
                            ),
                          )
                      }
                    }
                    _ =>
                      return @core.Failure(
                        @core.ParseError::at(
                          pos=state.pos,
                          expected="low surrogate escape",
                        ),
                      )
                  }
                } else if code >= 0xDC00 && code <= 0xDFFF {
                  return @core.Failure(
                    @core.ParseError::at(
                      pos=state.pos,
                      expected="high surrogate before low surrogate",
                    ),
                  )
                } else {
                  match code.to_char() {
                    Some(ch) => acc = acc + ch.to_string()
                    None =>
                      return @core.Failure(
                        @core.ParseError::at(
                          pos=state.pos,
                          expected="valid code point",
                        ),
                      )
                  }
                }
            }
          }
          _ =>
            return @core.Failure(
              @core.ParseError::at(pos=state.pos, expected="valid escape"),
            )
        }
      }
      Some(ch) => {
        // RFC 8259 §7: characters U+0000..U+001F must be escaped inside a
        // string. Accepting a raw newline here would also let one document
        // smuggle line breaks into single-line logs.
        if ch.to_int() < 0x20 {
          return @core.Failure(
            @core.ParseError::at(
              pos=state.pos,
              expected="unescaped control character",
            ),
          )
        }
        state.advance_one()
        acc = acc + ch.to_string()
      }
    }
  }
  @core.Success(acc, state)
}

///| 解析任意 JSON 值。

///|

///|
/// Parse any JSON value.
pub const MAX_DEPTH : Int32 = 512

///|
/// 解析任意 JSON 值（顶层，深度 0）。
pub fn value() -> @core.Parser[JValue] noraise {
  value_at(0)
}

///|
/// 带嵌套深度的值解析：超过 `MAX_DEPTH` 时明确报错，而不是把栈打穿。
fn value_at(depth : Int32) -> @core.Parser[JValue] noraise {
  @branch.choice([
    null_(),
    bool_(),
    number(),
    string_(),
    array_(depth),
    object_(depth),
  ])
}

///| 解析 JSON 数组：`[value, value, ...]`

///|

///|
/// Parse a JSON array: `[value, value, ...]`
fn array_(depth : Int32) -> @core.Parser[JValue] {
  @core.Parser::of(fn(state) {
    match state.peek() {
      Some('[') => {
        if depth >= MAX_DEPTH {
          return @core.Failure(
            @core.ParseError::at(pos=state.pos, expected="nesting depth limit"),
          )
        }
        state.advance_one()
        ignore((ws().run)(state))
        match state.peek() {
          Some(']') => {
            state.advance_one()
            @core.Success(JArr([]), state)
          }
          _ =>
            match (value_at(depth + 1).run)(state) {
              @core.Failure(err) => @core.Failure(err)
              @core.Success(first, st1) =>
                match parse_array_tail(st1, [first], depth) {
                  @core.Failure(err) => @core.Failure(err)
                  @core.Success(items, st2) => @core.Success(JArr(items), st2)
                }
            }
        }
      }
      _ =>
        @core.Failure(
          @core.ParseError::at(pos=state.pos, expected="JSON array"),
        )
    }
  })
}

///| 内部：解析第一个值后的数组剩余项。

///|

///|
/// Internal: parse remaining array items after the first value.
fn parse_array_tail(
  state : @core.State,
  acc : Array[JValue],
  depth : Int32,
) -> @core.ParseResult[Array[JValue]] {
  let items = acc
  // 语法对象是无状态的纯值：把它们提到循环外，一个数组只构造一次。
  // 原实现每个元素都重建一遍 value_at(depth+1)（含整棵 choice 闭包）与 ws()。
  let ws_parser = ws()
  let value_parser = value_at(depth + 1)
  let mut current = state
  while true {
    ignore((ws_parser.run)(current))
    match current.peek() {
      Some(',') => {
        current.advance_one()
        ignore((ws_parser.run)(current))
        match (value_parser.run)(current) {
          @core.Failure(err) => return @core.Failure(err)
          @core.Success(v, st) => {
            items.push(v)
            current = st
          }
        }
      }
      Some(']') => {
        current.advance_one()
        break
      }
      _ =>
        return @core.Failure(
          @core.ParseError::at(pos=current.pos, expected=", or ]"),
        )
    }
  }
  @core.Success(items, current)
}

///| 解析 JSON 对象：`{"key": value, ...}`

///|

///|
/// Parse a JSON object: `{"key": value, ...}`
fn object_(depth : Int32) -> @core.Parser[JValue] {
  @core.Parser::of(fn(state) {
    match state.peek() {
      Some('{') => {
        if depth >= MAX_DEPTH {
          return @core.Failure(
            @core.ParseError::at(pos=state.pos, expected="nesting depth limit"),
          )
        }
        state.advance_one()
        ignore((ws().run)(state))
        match state.peek() {
          Some('}') => {
            state.advance_one()
            @core.Success(JObj([]), state)
          }
          _ =>
            match (pair_(depth + 1).run)(state) {
              @core.Failure(err) => @core.Failure(err)
              @core.Success(p, st1) =>
                match parse_object_tail(st1, [p], depth) {
                  @core.Failure(err) => @core.Failure(err)
                  @core.Success(pairs, st2) => @core.Success(JObj(pairs), st2)
                }
            }
        }
      }
      _ =>
        @core.Failure(
          @core.ParseError::at(pos=state.pos, expected="JSON object"),
        )
    }
  })
}

///| 内部：解析第一对之后的对象剩余键值对。

///|

///|
/// Internal: parse remaining object pairs after the first one.
fn parse_object_tail(
  state : @core.State,
  acc : Array[(String, JValue)],
  depth : Int32,
) -> @core.ParseResult[Array[(String, JValue)]] {
  let pairs = acc
  let ws_parser = ws()
  let pair_parser = pair_(depth + 1)
  let mut current = state
  while true {
    ignore((ws_parser.run)(current))
    match current.peek() {
      Some(',') => {
        current.advance_one()
        ignore((ws_parser.run)(current))
        match (pair_parser.run)(current) {
          @core.Failure(err) => return @core.Failure(err)
          @core.Success(p, st) => {
            pairs.push(p)
            current = st
          }
        }
      }
      Some('}') => {
        current.advance_one()
        break
      }
      _ =>
        return @core.Failure(
          @core.ParseError::at(pos=current.pos, expected=", or }"),
        )
    }
  }
  @core.Success(pairs, current)
}

///| 解析键值对：`"key": value`

///|

///|
/// Parse a key-value pair: `"key": value`
fn pair_(depth : Int32) -> @core.Parser[(String, JValue)] {
  let ws_parser = ws()
  let string_parser = string_()
  let value_parser = value_at(depth)
  @core.Parser::of(fn(state) {
    match (string_parser.run)(state) {
      @core.Failure(err) => @core.Failure(err)
      @core.Success(JStr(key), st1) => {
        ignore((ws_parser.run)(st1))
        match st1.peek() {
          Some(':') => {
            st1.advance_one()
            ignore((ws_parser.run)(st1))
            match (value_parser.run)(st1) {
              @core.Failure(err) => @core.Failure(err)
              @core.Success(val_, st2) => @core.Success((key, val_), st2)
            }
          }
          _ => @core.Failure(@core.ParseError::at(pos=st1.pos, expected=":"))
        }
      }
      @core.Success(_, _) =>
        @core.Failure(
          @core.ParseError::at(pos=state.pos, expected="string key"),
        )
    }
  })
}

///| 将完整 JSON 字符串解析为 `JValue`。

///|

///|
/// Parse a complete JSON string into a `JValue`.
#warnings("-result_error_return")
pub fn parse(input : String) -> Result[JValue, @core.ParseError] noraise {
  // 文法每次调用构造一遍：实测（docs/performance_report.md 五点七）把整条文法缓存成
  // 单例只让标量快 30%，却让对象/数组慢 10~18%，所以不缓存。真正的成本在每个元素
  // 重建 value_at(depth+1) / pair_(depth+1)，已在 parse_*_tail 里提到循环外。
  let ws_parser = ws()
  let value_parser = value()
  let p = @sequence.bind(ws_parser, fn(_) {
    @sequence.bind(value_parser, fn(v) {
      @sequence.bind(ws_parser, fn(_) {
        @sequence.map(@char.end_of_input(), fn(_) { v })
      })
    })
  })
  @core.Parser::parse(p, input)
}
