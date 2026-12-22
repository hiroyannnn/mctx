///|
fn body(report : String) -> String {
  report.after("\n").unwrap().to_owned()
}

///|
test "defaults and immutable source fingerprint" {
  let options = @data.DataOptions::default()
  assert_true(options.format is Auto)
  assert_true(
    !options.schema_only &&
    options.select_cols.is_empty() &&
    options.where_exprs.is_empty(),
  )
  assert_eq(options.get_path, "")
  assert_eq(options.stats_col, "")
  assert_eq(options.limit, 50)
  assert_eq(options.tail, 0)
  assert_eq(options.max_tokens, 1200)
  assert_eq(options.max_line, 200)
  let text = "\u{feff}{\"message\":\"hello\",\"active\":false}"
  let report = @data.inspect_data("input.JSON", text, options)
  let hash = @budget.short_sha256(text)
  let tokens = @budget.estimate_tokens(text)
  assert_true(
    report.has_prefix(
      "# DATA input.JSON fmt:json sha256:\{hash} keys:2 tok:~\{tokens}\n",
    ),
  )
  assert_true(report.contains("message: string = hello"))
  assert_true(report.contains("active: bool = false"))
}

///|
test "sniff pretty JSON, JSON lines, tabular text and TOML" {
  let opts = @data.DataOptions::default()
  for
    (sample, fmt) in [
      (" {\n\"x\":1\n}", "json"),
      (" [\n {\"x\":2},\n {\"x\":3}\n]", "json"),
      ("{\"x\":1}\n\n{\"x\":2}\n", "jsonl"),
      ("[1]\n[2]\n", "jsonl"),
      ("k\tv\n1\tone", "tsv"),
      ("k,v\n1,one", "csv"),
      ("name = \"abc,def\"", "toml"),
      ("# comment\n[box]\nkey = 3", "toml"),
      ("[[box]]\nkey = 3", "toml"),
    ] {
    let report = @data.inspect_data("input", sample, opts)
    assert_true(report.contains(" fmt:\{fmt} "))
    assert_true(!report.contains("# error"))
  }
  let forced = @data.inspect_data("source.json", "a,b\nx,y", {
    ..opts,
    format: Csv,
  })
  assert_true(forced.contains(" fmt:csv "))
  assert_true(forced.contains("a\tb\nx\ty\n"))
}

///|
test "array projection applies nested predicates before tail and limit" {
  let rows =
    #|[{"id":1,"meta":{"status":"ok"},"text":"Alpha","kind":"a"},
    #| {"id":2,"meta":{"status":"ok"},"text":"alpha","kind":"skip"},
    #| {"id":3,"meta":{"status":"ok"},"text":"AlphaBeta","kind":"c"},
    #| {"id":4,"meta":{"status":"no"},"text":"alpha","kind":"d"},
    #| {"id":5,"meta":{"status":"ok"},"text":"other","kind":"e"},
    #| {"id":6,"meta":{"status":"ok"},"text":"ALPHA","kind":"f"},
    #| {"id":7,"text":"Alpha","kind":"missing"}]
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["id", "meta.status", "kind"],
    where_exprs: ["meta.status=ok", "kind!=skip", "text~aLPha"],
    tail: 2,
  }
  let output = @data.inspect_data("rows.json", rows, opts)
  assert_true(output.contains("rows:7"))
  assert_eq(body(output), "id\tmeta.status\tkind\n3\tok\tc\n6\tok\tf\n")
  let first = @data.inspect_data("rows.json", rows, {
    ..opts,
    tail: 0,
    limit: 1,
  })
  assert_eq(body(first), "id\tmeta.status\tkind\n1\tok\ta\n")
}

///|
test "JSONL skips blank records and reports malformed lines" {
  let text = "\r\n{\"id\":1,\"meta\":{\"status\":\"ok\"}}\r\nbad\n \t\n{\"id\":2}\n{\n"
  let opts = {
    ..@data.DataOptions::default(),
    where_exprs: ["meta.status=ok"],
    select_cols: ["id", "meta.status", "missing"],
  }
  let report = @data.inspect_data("stream.ndjson", text, opts)
  assert_true(report.contains("fmt:jsonl"))
  assert_true(report.contains("rows:2"))
  assert_true(report.contains("invalid:2"))
  assert_eq(body(report), "id\tmeta.status\tmissing\n1\tok\t\n")
  let empty = @data.inspect_data("stream.jsonl", "bad\n\n", opts)
  assert_true(empty.contains("rows:0"))
  assert_true(empty.contains("invalid:1"))
}

///|
test "CSV quotes, embedded CRLF, escaped quotes and trailing empty cells" {
  let text = "\r\nid,label,note,extra\r\n1,\"red,blue\",\"say \"\"yes\"\"\",\r\n2,\"a\r\nb\",\"x\ty\",end"
  let output = @data.inspect_data("rows.csv", text, {
    ..@data.DataOptions::default(),
    select_cols: ["label", "note", "extra", "id"],
  })
  assert_true(output.contains("rows:2"))
  assert_eq(
    body(output),
    "label\tnote\textra\tid\nred,blue\tsay \"yes\"\t\t1\na b\tx y\tend\t2\n",
  )
}

///|
test "TSV preserves empty cells and literal dotted headers" {
  let text = "\nkey\tmeta.status\ttag\nA\tok\t\nB\tno\tx\nC\tok\tfoo\n"
  let opts = {
    ..@data.DataOptions::default(),
    where_exprs: ["meta.status=ok"],
    select_cols: ["tag", "key"],
  }
  assert_eq(
    body(@data.inspect_data("rows.tsv", text, opts)),
    "tag\tkey\n\tA\nfoo\tC\n",
  )
}

///|
test "nested get handles mixed arrays, null, false and invalid indices" {
  let text =
    #|{"items":[{"name":"first"},false,0,null,["a","b"]]}
  for
    (key, expected) in [
      ("items.0.name", "first"),
      ("items.1", "false"),
      ("items.2", "0"),
      ("items.3", "null"),
      ("items.4", "[\"a\",\"b\"]"),
      ("items.4.1", "b"),
      ("items.-1", "# not found: items.-1"),
      ("items.99", "# not found: items.99"),
      ("items.999999999999999", "# not found: items.999999999999999"),
    ] {
    let opts = { ..@data.DataOptions::default(), get_path: key, }
    assert_eq(
      body(@data.inspect_data("nested.json", text, opts)),
      expected + "\n",
    )
  }
}

///|
test "scalar and mixed roots have a stable value column" {
  let opts = @data.DataOptions::default()
  assert_eq(body(@data.inspect_data("value.json", "42", opts)), "42\n")
  let rows = "[1,\"two\",{\"name\":\"three\"},false,null]"
  let output = @data.inspect_data("rows.json", rows, {
    ..opts,
    select_cols: ["value", "name"],
  })
  assert_eq(body(output), "value\tname\n1\t\ntwo\t\n\tthree\nfalse\t\n\t\n")
  let invalid = @data.inspect_data("value.json", "{bad", opts)
  assert_eq(body(invalid), "# error: invalid json\n")
}

///|
test "schema shows bounded depth and length without serializing arrays" {
  let text = "{\"items\":[" +
    "12345,".repeat(2000) +
    "9],\"a\":{\"b\":{\"c\":{\"d\":{\"hidden\":1}}}}}"
  let opts = { ..@data.DataOptions::default(), schema_only: true, }
  let output = @data.inspect_data("nested.json", text, opts)
  assert_true(output.contains("items: array[2001]"))
  assert_true(output.contains("items[]: number"))
  assert_true(output.contains("a.b.c.d: object"))
  assert_true(!output.contains("hidden"))
  assert_true(!output.contains("12345"))
  assert_true(output.length() < 300)
}

///|
test "schema infers delimited types and counts nonempty samples" {
  let text = "key,count,live,empty\none,5,true,\ntwo,,false,\nthree,7,true,"
  let opts = { ..@data.DataOptions::default(), schema_only: true, }
  let output = body(@data.inspect_data("rows.csv", text, opts))
  assert_eq(
    output, "column\ttype\tnon-empty\tsample\nkey\tstring\t3\tone\ncount\tnumber\t2\t5\nlive\tbool\t3\ttrue\nempty\tnull\t0\t\n",
  )
}

///|
test "stats use all matching rows with deterministic ties and no empty groups" {
  let text = "tag\tflag\nz\t1\nb\t1\na\t1\nz\t1\n\t1\nx\t0\n"
  let opts = {
    ..@data.DataOptions::default(),
    where_exprs: ["flag=1"],
    stats_col: "tag",
    limit: 1,
  }
  assert_eq(
    body(@data.inspect_data("counts.tsv", text, opts)),
    "# stats tag rows:5 non-empty:4 unique:3\ncount\tvalue\n2\tz\n1\ta\n1\tb\n",
  )
}

///|
test "stats use nested keys and cap frequency output at twenty" {
  let text = StringBuilder()
  for i = 0; i < 25; i = i + 1 {
    text.write_string("{\"meta\":{\"tag\":\"v\{i + 10}\"}}\n")
  }
  let opts = { ..@data.DataOptions::default(), stats_col: "meta.tag", }
  let result = body(@data.inspect_data("events.jsonl", text.to_string(), opts))
  assert_true(result.contains("rows:25 non-empty:25 unique:25"))
  assert_eq(@budget.split_lines(result).length(), 22)
  assert_true(result.has_suffix("1\tv29\n"))
}

///|
test "TOML sections, arrays of tables, literal strings, inline objects and comments" {
  let text =
    #|title = "box #1" # outside
    #|meta.active = true
    #|[settings]
    #|size = +1_024
    #|rate = 0.25
    #|tags = [
    #|  'red,blue', # comment
    #|  "green",
    #|]
    #|[[items]]
    #|name = 'one'
    #|info = { score = 3, flags = [false, true] }
    #|[[items]]
    #|name = "two"
    #|[items.detail]
    #|mark = "\u2605"
  for
    (key, expected) in [
      ("title", "box #1"),
      ("meta.active", "true"),
      ("settings.size", "1024"),
      ("settings.rate", "0.25"),
      ("settings.tags.0", "red,blue"),
      ("items.0.info.flags.1", "true"),
      ("items.0.info.score", "3"),
      ("items.1.name", "two"),
      ("items.1.detail.mark", "★"),
    ] {
    let opts = { ..@data.DataOptions::default(), get_path: key, }
    assert_eq(
      body(@data.inspect_data("input.toml", text, opts)),
      expected + "\n",
    )
  }
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["title", "settings.size", "items.1.name"],
    where_exprs: ["meta.active=true", "settings.tags.0~BLUE"],
  }
  assert_eq(
    body(@data.inspect_data("input.toml", text, opts)),
    "title\tsettings.size\titems.1.name\nbox #1\t1024\ttwo\n",
  )
  let schema = @data.inspect_data("input.toml", text, {
    ..@data.DataOptions::default(),
    schema_only: true,
  })
  assert_true(schema.contains("items: array[2]"))
  assert_true(schema.contains("items[].name: string"))
}

///|
test "TOML multiline strings, escapes and literal content" {
  let text =
    #|text = """
    #|line one
    #|line two # kept"""
    #|raw = 'x\ny'
    #|quote = "a\"b\tc"
    #|joined = """one\
    #|   two"""
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["text", "raw", "quote", "joined"],
  }
  assert_eq(
    body(@data.inspect_data("input.toml", text, opts)),
    "text\traw\tquote\tjoined\nline one line two # kept\tx\\ny\ta\"b c\tonetwo\n",
  )
}

///|
test "malformed input and invalid where fail without dumping source" {
  for
    sample in [
      "a=[1,", "[section", "a = \"oops", "key=", "v = {z=1,z=2}", "a=1\n[a]\nv=2",
    ] {
    let output = @data.inspect_data(
      "invalid.toml",
      sample,
      @data.DataOptions::default(),
    )
    assert_eq(body(output), "# error: invalid toml\n")
  }
  let opts = { ..@data.DataOptions::default(), where_exprs: ["broken"], }
  assert_eq(
    body(@data.inspect_data("x.csv", "a\nb", opts)),
    "# error: invalid where expression\n",
  )
}

///|
test "default preview caps at twenty, explicit projection can be unlimited" {
  let text = "id\n" + "x\n".repeat(65)
  let opts = @data.DataOptions::default()
  let preview = body(@data.inspect_data("rows.csv", text, opts))
  assert_eq(preview, "# columns:1 rows:65\nid\n" + "x\n".repeat(20))
  let selected = { ..opts, select_cols: ["id"], }
  assert_eq(
    body(@data.inspect_data("rows.csv", text, selected)),
    "id\n" + "x\n".repeat(50),
  )
  assert_eq(
    body(@data.inspect_data("rows.csv", text, { ..selected, limit: 0, })),
    "id\n" + "x\n".repeat(65),
  )
}

///|
test "positive budgets include headers, unicode, newlines and truncation marker" {
  let text = "n\tword\n" + "1\t文字🎈abcdef\n".repeat(100)
  for budget = 1; budget <= 100; budget = budget + 1 {
    let opts = {
      ..@data.DataOptions::default(),
      max_tokens: budget,
      limit: 0,
      select_cols: ["word"],
    }
    let output = @data.inspect_data("rows.tsv", text, opts)
    assert_true(@budget.estimate_tokens(output) <= budget)
    if budget >= 30 {
      assert_true(output.contains("# truncated"))
      assert_true(output.has_prefix("# DATA rows.tsv"))
    }
  }
}

///|
test "max line counts characters including clipping indicator" {
  let text = "{\"v\":\"" + "🎈".repeat(120) + "\"}"
  let opts = { ..@data.DataOptions::default(), get_path: "v", max_line: 16, }
  let result = @data.inspect_data("input.json", text, opts)
  for line in @budget.split_lines(result) {
    assert_true(line.char_length() <= 16)
  }
  assert_eq(body(result), "🎈".repeat(15) + "…\n")
}

///|
test "wide cells keep short trailing columns visible" {
  let text = "note,flag\n" + "x".repeat(1000) + ",last"
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["note", "flag"],
    max_line: 72,
  }
  let result = body(@data.inspect_data("wide.csv", text, opts))
  assert_true(result.has_suffix("…\tlast\n"))
  assert_eq(@budget.split_lines(result)[1].char_length(), 72)
}

///|
test "budget truncation preserves complete TSV records" {
  let text = "id,label\n" + "1,red-blue\n".repeat(50)
  for tokens = 25; tokens < 55; tokens = tokens + 1 {
    let opts = {
      ..@data.DataOptions::default(),
      select_cols: ["id", "label"],
      max_tokens: tokens,
    }
    let output = @data.inspect_data("input.csv", text, opts)
    assert_true(@budget.estimate_tokens(output) <= tokens)
    for line in @budget.split_lines(body(output)) {
      assert_true(
        line == "id\tlabel" || line == "1\tred-blue" || line == "# truncated",
      )
    }
  }
}

///|
test "a single array of TOML tables can be filtered and projected as rows" {
  let input =
    #|version = 1
    #|[[items]]
    #|id = 1
    #|meta.status = "ok"
    #|[[items]]
    #|id = 2
    #|meta.status = "skip"
    #|[[items]]
    #|id = 3
    #|meta.status = "ok"
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["id"],
    where_exprs: ["meta.status=ok"],
  }
  assert_eq(body(@data.inspect_data("input.toml", input, opts)), "id\n1\n3\n")
  let root = {
    ..@data.DataOptions::default(),
    select_cols: ["version", "items.1.id"],
  }
  assert_eq(
    body(@data.inspect_data("input.toml", input, root)),
    "version\titems.1.id\n1\t2\n",
  )
}

///|
test "JSONL schema keeps nested sample arrays and objects compact" {
  let text = "{\"a\":[" +
    "101,".repeat(1000) +
    "0],\"b\":{\"k\":\"large\"}}\n{\"a\":null,\"b\":false}\n"
  let opts = { ..@data.DataOptions::default(), schema_only: true, }
  let output = body(@data.inspect_data("stream.jsonl", text, opts))
  assert_eq(
    output, "column\ttype\tnon-empty\tsample\na\tarray\t1\tarray[1001]\nb\tmixed\t2\tobject{1}\n",
  )
}

///|
test "projection reduces a repeated JSON object stream by at least half" {
  let text = "{\"category\":\"blue\",\"quantity\":123,\"active\":true}\n".repeat(
    60,
  )
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["category", "quantity", "active"],
    limit: 0,
  }
  let output = @data.inspect_data("stream.jsonl", text, opts)
  assert_eq(
    body(output),
    "category\tquantity\tactive\n" + "blue\t123\ttrue\n".repeat(60),
  )
  assert_true(
    @budget.estimate_tokens(output) * 2 < @budget.estimate_tokens(text),
  )
}

///|
test "CSV preserves quoted blanks, disambiguates duplicate headers and skips incomplete quotes" {
  let text = "id,id,\n1,a,\"\"\n2,b,\n3,c,\"broken"
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["id", "id_2", "col3"],
  }
  let output = @data.inspect_data("rows.csv", text, opts)
  assert_eq(body(output), "id\tid_2\tcol3\n1\ta\t\n2\tb\t\n")
  assert_true(output.contains("invalid:1"))
}

///|
test "JSON exact match preserves operators inside the value" {
  let rows =
    #|[{"key":"X!=Y~Z"},{"key":"x!=y~z"}]
  let opts = {
    ..@data.DataOptions::default(),
    select_cols: ["key"],
    where_exprs: ["key=X!=Y~Z"],
  }
  assert_eq(body(@data.inspect_data("data.json", rows, opts)), "key\nX!=Y~Z\n")
}

///|
test "long input names leave space for format, hash, counts and size" {
  let path = "q".repeat(300) + ".csv"
  let opts = { ..@data.DataOptions::default(), max_line: 80, }
  let result = @data.inspect_data(path, "name\ntest", opts)
  let header = @budget.split_lines(result)[0]
  assert_true(header.has_prefix("# DATA q"))
  assert_true(header.contains("… fmt:csv sha256:"))
  assert_true(header.has_suffix("rows:1 tok:~3"))
  assert_eq(header.char_length(), 80)
}

///|
test "TOML integers remain JSON numbers in inline tables" {
  let value = "n = { hex = 0xFF, oct = 0o17, bin = 0b1010, exact = 9007199254740993 }"
  let result = @data.inspect_data("sample.toml", value, {
    ..@data.DataOptions::default(),
    get_path: "n",
  })
  assert_eq(
    body(result),
    "{\"hex\":255,\"oct\":15,\"bin\":10,\"exact\":9007199254740993}\n",
  )
}

///|
test "TOML rejects misplaced separators in a number" {
  for n in ["_2", "1_", "1__0", "-_5", "1._0", "1e_3", "0x_FF"] {
    let result = @data.inspect_data(
      "input.toml",
      "n = " + n,
      @data.DataOptions::default(),
    )
    assert_eq(body(result), "# error: invalid toml\n")
  }
}

///|
test "first nonempty delimited header and empty rows are distinct" {
  let opts = { ..@data.DataOptions::default(), select_cols: ["key", "value"], }
  let text = "\n,\nkey,value\n,\nx,y\n"
  let output = @data.inspect_data("input.csv", text, opts)
  assert_true(output.contains("rows:2"))
  assert_eq(body(output), "key\tvalue\n\t\nx\ty\n")
}

///|
test "empty objects and arrays have compact summaries" {
  let opts = @data.DataOptions::default()
  assert_eq(body(@data.inspect_data("empty.json", "{}", opts)), "object{0}\n")
  assert_eq(
    body(@data.inspect_data("empty.json", "[]", opts)),
    "# columns:0 rows:0\n",
  )
}

///|
test "tail keeps original order after JSONL filtering" {
  let text =
    #|{"id":1,"active":true}
    #|{"id":2,"active":false}
    #|{"id":3,"active":true}
    #|{"id":4,"active":true}
    #|{"id":5,"active":false}
  let options = {
    ..@data.DataOptions::default(),
    where_exprs: ["active=true"],
    tail: 2,
  }
  assert_eq(
    body(@data.inspect_data("input.jsonl", text, options)),
    "id\tactive\n3\ttrue\n4\ttrue\n",
  )
}

///|
test "substring matching folds Unicode without changing selected text or exact matches" {
  let text = "id,tag\n1,Écho\n2,straße\n3,ΣΟΣ\n4,合成ＡＢＣ\n5,𐐀\n"
  for
    (part, expected) in [
      ("éCH", "1\tÉcho"),
      ("STRASSE", "2\tstraße"),
      ("σος", "3\tΣΟΣ"),
      ("合成ａｂｃ", "4\t合成ＡＢＣ"),
      ("𐐨", "5\t𐐀"),
    ] {
    let opts = {
      ..@data.DataOptions::default(),
      where_exprs: ["tag~" + part],
      select_cols: ["id", "tag"],
    }
    assert_eq(
      body(@data.inspect_data("case.csv", text, opts)),
      "id\ttag\n" + expected + "\n",
    )
  }
  let opts = {
    ..@data.DataOptions::default(),
    where_exprs: ["tag=écho"],
    select_cols: ["id"],
  }
  assert_eq(body(@data.inspect_data("case.csv", text, opts)), "id\n")
}
