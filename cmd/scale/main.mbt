///| 规模基准的可控负载：给定目标字符数，构造一个扁平 JSON 数组并重复解析。
///
/// 输出一行 `ok <size> <reps>`，供 `scripts/check_scale.mjs` 用「进程总时长 -
/// 空跑基线」估算单次解析耗时。计时留在 Node 侧，避免把平台相关的时钟 API
/// 变成库的依赖。

///|
fn sc_doc(size : Int32) -> String {
  let out = "["
  let mut s = out
  let mut i = 0
  while s.length() < size {
    if i > 0 {
      s = s + ","
    }
    s = s + (i % 1000).to_string()
    i = i + 1
  }
  s + "]"
}

///|
fn main {
  let args = @env.args()
  let size = if args.length() > 1 {
    @string.parse_int(args[1]) catch {
      _ => 8192
    }
  } else {
    8192
  }
  let reps = if args.length() > 2 {
    @string.parse_int(args[2]) catch {
      _ => 1
    }
  } else {
    1
  }
  let doc = sc_doc(size)
  let mut n = 0
  while n < reps {
    match @json.parse(doc) {
      Ok(_) => ()
      Err(_) => {
        println("bad")
        return
      }
    }
    n = n + 1
  }
  println("ok \{doc.length()} \{reps}")
}
