///|
priv enum FieldState {
  Start
  Plain
  Quoted
  Closed
}

///|
fn header_names(row : Array[String]) -> Array[String] {
  let seen : Map[String, Int] = Map([])
  let names = []
  for i, text in row {
    let base = if text.is_empty() { "col\{i + 1}" } else { text }
    let mut name = base
    let mut n = seen.get_or_default(base, 0)
    while seen.contains(name) {
      n += 1
      name = "\{base}_\{n}"
    }
    seen[base] = n.max(1)
    seen[name] = 1
    names.push(name)
  }
  names
}

///|
fn parse_delimited(text : String, sep : Char) -> Document {
  let mut columns : Array[String] = []
  let rows = []
  let mut invalid = 0
  let mut state = Start
  let mut fields : Array[String] = []
  let field = StringBuilder()
  let mut bad = false
  let mut prev_cr = false
  fn end_record() {
    fields.push(field.to_string())
    field.reset()
    if bad || state is Quoted {
      invalid += 1
    } else if columns.is_empty() {
      if fields.any(s => !s.is_blank()) {
        columns = header_names(fields)
      }
    } else if fields.length() > 1 || !(state is Start) {
      let record : Map[String, Json] = Map([])
      for i, name in columns {
        if i < fields.length() {
          record[name] = Json::string(fields[i])
        }
      }
      rows.push(Json::object(record))
    }
    fields = []
    state = Start
    bad = false
  }
  for ch in text {
    if prev_cr && ch == '\n' {
      prev_cr = false
      continue
    }
    prev_cr = false
    if state is Quoted {
      if ch == '"' {
        state = Closed
      } else {
        field.write_char(ch)
      }
    } else if ch == sep {
      fields.push(field.to_string())
      field.reset()
      state = Start
    } else if ch == '\r' || ch == '\n' {
      end_record()
      prev_cr = ch == '\r'
    } else if ch == '"' && state is Start {
      state = Quoted
    } else if ch == '"' && state is Closed {
      field.write_char('"')
      state = Quoted
    } else {
      if state is Closed {
        bad = true
      }
      field.write_char(ch)
      state = Plain
    }
  }
  if !fields.is_empty() || !(state is Start) {
    end_record()
  }
  { root: Json::array(rows), columns, invalid, }
}
