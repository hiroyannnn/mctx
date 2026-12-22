///|
priv suberror TomlError {
  InvalidToml
}

///|
priv struct TomlReader {
  chars : Array[Char]
  mut pos : Int
}

///|
fn TomlReader::peek(self : TomlReader) -> Char {
  if self.pos < self.chars.length() {
    self.chars[self.pos]
  } else {
    '\u{0}'
  }
}

///|
fn TomlReader::take(self : TomlReader, ch : Char) -> Bool {
  if self.peek() != ch {
    return false
  }
  self.pos += 1
  true
}

///|
fn TomlReader::expect(self : TomlReader, ch : Char) -> Unit raise TomlError {
  guard self.take(ch) else { raise InvalidToml }
}

///|
fn TomlReader::skip(self : TomlReader, lines : Bool) -> Unit {
  while self.pos < self.chars.length() {
    match self.peek() {
      ' ' | '\t' => self.pos += 1
      '\n' if lines => self.pos += 1
      '#' if lines =>
        while self.pos < self.chars.length() && self.peek() != '\n' {
          self.pos += 1
        }
      _ => break
    }
  }
}

///|
fn TomlReader::unicode_escape(
  self : TomlReader,
  digits : Int,
) -> Char raise TomlError {
  let mut code = 0
  for i = 0; i < digits; i = i + 1 {
    let ch = self.peek()
    guard ch.is_ascii_hexdigit() else { raise InvalidToml }
    let n = if ch.is_ascii_digit() {
      ch.to_int() - '0'.to_int()
    } else {
      ch.to_ascii_lowercase().to_int() - 'a'.to_int() + 10
    }
    code = code * 16 + n
    guard code <= 0x10ffff else { raise InvalidToml }
    self.pos += 1
  }
  guard code.to_char() is Some(ch) else { raise InvalidToml }
  ch
}

///|
fn TomlReader::quoted(
  self : TomlReader,
  allow_multi : Bool,
) -> String raise TomlError {
  let quote = self.peek()
  self.pos += 1
  let multi = allow_multi &&
    self.peek() == quote &&
    self.chars.get(self.pos + 1) == Some(quote)
  if multi {
    self.pos += 2
    ignore(self.take('\n'))
  }
  let buf = StringBuilder()
  while self.pos < self.chars.length() {
    let ch = self.peek()
    self.pos += 1
    if ch == quote {
      if !multi {
        return buf.to_string()
      }
      if self.take(quote) {
        if self.take(quote) {
          for n = 0; n < 2 && self.take(quote); n = n + 1 {
            buf.write_char(quote)
          }
          return buf.to_string()
        }
        buf.write_char(quote)
      }
      buf.write_char(quote)
    } else if ch == '\\' && quote == '"' {
      if multi && self.peek().is_ascii_whitespace() {
        self.skip(false)
        self.expect('\n')
        while self.peek().is_ascii_whitespace() {
          self.pos += 1
        }
        continue
      }
      let escape = self.peek()
      self.pos += 1
      let decoded = match escape {
        '"' | '\\' => escape
        'b' => '\u{8}'
        't' => '\t'
        'n' => '\n'
        'f' => '\u{c}'
        'r' => '\r'
        'u' => self.unicode_escape(4)
        'U' => self.unicode_escape(8)
        _ => raise InvalidToml
      }
      buf.write_char(decoded)
    } else {
      if ch.is_ascii_control() && ch != '\t' && !(multi && ch == '\n') {
        raise InvalidToml
      }
      buf.write_char(ch)
    }
  }
  raise InvalidToml
}

///|
fn TomlReader::key_path(self : TomlReader) -> Array[String] raise TomlError {
  let parts = []
  while true {
    self.skip(false)
    if self.peek() == '"' || self.peek() == '\'' {
      parts.push(self.quoted(false))
    } else {
      let start = self.pos
      while self.pos < self.chars.length() {
        let c = self.peek()
        if !c.is_ascii_alphabetic() &&
          !c.is_ascii_digit() &&
          c != '_' &&
          c != '-' {
          break
        }
        self.pos += 1
      }
      guard self.pos > start else { raise InvalidToml }
      parts.push(String::from_array(self.chars[start:self.pos]))
    }
    self.skip(false)
    guard parts.length() <= 64 else { raise InvalidToml }
    if !self.take('.') {
      break
    }
  }
  parts
}

///|
fn toml_table(
  root : Map[String, Json],
  path : ArrayView[String],
  append : Bool,
) -> Map[String, Json] raise TomlError {
  let mut current = root
  for i, k in path {
    if append && i == path.length() - 1 {
      let item = Json::empty_object()
      match current.get(k) {
        None => current[k] = Json::array([item])
        Some(Array(items)) => items.push(item)
        _ => raise InvalidToml
      }
    }
    current = match current.get(k) {
      Some(Object(table)) => table
      Some(Array(items)) => {
        guard items.last() is Some(Object(last)) else { raise InvalidToml }
        last
      }
      None => {
        let child : Map[String, Json] = Map([])
        current[k] = Json::object(child)
        child
      }
      _ => raise InvalidToml
    }
  }
  current
}

///|
fn TomlReader::assign(
  self : TomlReader,
  table : Map[String, Json],
  depth : Int,
) -> Unit raise TomlError {
  let path = self.key_path()
  self.expect('=')
  let end = path.length() - 1
  let parent = toml_table(table, path[:end], false)
  let key = path[end]
  guard !parent.contains(key) else { raise InvalidToml }
  parent[key] = self.value(depth)
}

///|
fn TomlReader::atom(self : TomlReader) -> Json raise TomlError {
  let start = self.pos
  while self.pos < self.chars.length() {
    match self.peek() {
      ' ' | '\t' | '\n' | '#' | ',' | ']' | '}' => break
      _ => self.pos += 1
    }
  }
  let raw = String::from_array(self.chars[start:self.pos])
  if raw == "false" || raw == "true" {
    return Json::boolean(raw == "true")
  }
  if raw.contains("_") {
    let hex = raw.has_prefix("0x")
    fn digit(ch : Char) -> Bool {
      if hex {
        ch.is_ascii_hexdigit()
      } else {
        ch.is_ascii_digit()
      }
    }
    for i = start; i < self.pos; i = i + 1 {
      if self.chars[i] == '_' &&
        (
          i == start ||
          i + 1 == self.pos ||
          !digit(self.chars[i - 1]) ||
          !digit(self.chars[i + 1])
        ) {
        raise InvalidToml
      }
    }
  }
  let s = raw.replace_all(old="_", new="")
  if s.has_prefix("0x") || s.has_prefix("0b") || s.has_prefix("0o") {
    let base = if s.has_prefix("0x") {
      16
    } else if s.has_prefix("0b") {
      2
    } else {
      8
    }
    let n = @string.parse_int64(s[2:], base~) catch { _ => raise InvalidToml }
    return Json::number(n.to_double(), repr=n.to_string())
  }
  let decimal = s.strip_prefix("+").unwrap_or(s[:])
  let number = @json.parse(decimal) catch { _ => raise InvalidToml }
  guard number is Number(_) else { raise InvalidToml }
  number
}

///|
fn TomlReader::value(self : TomlReader, depth : Int) -> Json raise TomlError {
  guard depth < 64 else { raise InvalidToml }
  self.skip(false)
  match self.peek() {
    '"' | '\'' => Json::string(self.quoted(true))
    '[' => {
      self.pos += 1
      let parts = []
      self.skip(true)
      while !self.take(']') {
        parts.push(self.value(depth + 1))
        self.skip(true)
        if self.take(']') {
          break
        }
        self.expect(',')
        self.skip(true)
      }
      Json::array(parts)
    }
    '{' => {
      self.pos += 1
      let table : Map[String, Json] = Map([])
      self.skip(false)
      while !self.take('}') {
        self.assign(table, depth + 1)
        self.skip(false)
        if self.take('}') {
          break
        }
        self.expect(',')
        self.skip(false)
      }
      Json::object(table)
    }
    _ => self.atom()
  }
}

///|
fn parse_toml(text : String) -> Json raise TomlError {
  let reader : TomlReader = {
    chars: text.replace_all(old="\r\n", new="\n").to_array(),
    pos: 0,
  }
  let root : Map[String, Json] = Map([])
  let mut table = root
  reader.skip(true)
  while reader.pos < reader.chars.length() {
    if reader.take('[') {
      let append = reader.take('[')
      let path = reader.key_path()
      reader.expect(']')
      if append {
        reader.expect(']')
      }
      table = toml_table(root, path[:], append)
    } else {
      reader.assign(table, 0)
    }
    reader.skip(false)
    if reader.pos < reader.chars.length() &&
      reader.peek() != '\n' &&
      reader.peek() != '#' {
      raise InvalidToml
    }
    reader.skip(true)
  }
  Json::object(root)
}
