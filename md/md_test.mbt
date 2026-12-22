///|
let sample_doc : String =
  #|---
  #|name: sample-runbook
  #|version: 2
  #|---
  #|# Service Runbook
  #|
  #|Intro paragraph here.
  #|
  #|## Setup
  #|
  #|Run the following script:
  #|```sh
  #|# This comment must NOT be parsed as a heading
  #|echo "hello"
  #|```
  #|
  #|## Deployment
  #|
  #|- [x] Build release binary
  #|- [ ] Smoke test staging
  #|
  #|See [Release Guide](https://example.com/release) for details.
  #|
  #|| Env | Port | Owner |
  #|| --- | --- | --- |
  #|| staging | 8080 | platform |
  #|| prod | 443 | sre |
  #|
  #|## Troubleshooting
  #|
  #|Check logs on error.
  #|

///|
test "parse_markdown ignores headings inside fenced code blocks and parses frontmatter" {
  let doc = @md.parse_markdown(sample_doc)
  assert_eq(doc.frontmatter.length(), 2)
  assert_eq(doc.sections.length(), 4)
  assert_eq(doc.sections[0].title, "Service Runbook")
  assert_eq(doc.sections[1].title, "Setup")
  assert_eq(doc.sections[2].title, "Deployment")
  assert_eq(doc.sections[3].title, "Troubleshooting")
}

///|
test "render_markdown single-shot section filter returns matched body plus other outline" {
  let opts = { ..@md.MdOptions::default(), section_queries: ["deploy"], }
  let out = @md.render_markdown("runbook.md", sample_doc, opts)
  assert_true(out.contains("Smoke test staging"))
  assert_true(out.contains("OTHER SECTIONS (outline)"))
  assert_true(out.contains("Troubleshooting"))
  assert_true(!out.contains("Check logs on error."))
}

///|
test "render_markdown extracts tasks, tables, and links" {
  let tasks = @md.render_markdown("runbook.md", sample_doc, {
    ..@md.MdOptions::default(),
    tasks_only: true,
  })
  assert_true(tasks.contains("- [x] Build release binary"))
  assert_true(tasks.contains("- [ ] Smoke test staging"))

  let tables = @md.render_markdown("runbook.md", sample_doc, {
    ..@md.MdOptions::default(),
    tables_only: true,
  })
  assert_true(tables.contains("Env\tPort\tOwner"))
  assert_true(tables.contains("prod\t443\tsre"))

  let links = @md.render_markdown("runbook.md", sample_doc, {
    ..@md.MdOptions::default(),
    links_only: true,
  })
  assert_true(links.contains("Release Guide\thttps://example.com/release"))
}

///|
test "render_markdown outline mode is drastically smaller than full document" {
  let out = @md.render_markdown("runbook.md", sample_doc, {
    ..@md.MdOptions::default(),
    outline_only: true,
  })
  assert_true(out.contains("H2"))
  assert_true(out.contains("Deployment"))
  assert_true(out.length() < sample_doc.length())
}

///|
test "render_markdown section filter includes child subsections" {
  let nested =
    #|# Root
    #|## Deploy
    #|Overview
    #|### Canary
    #|Deploy 5%
    #|### Rollback
    #|Run rollback
    #|## Logs
    #|Inspect logs
    #|
  let out = @md.render_markdown("nested.md", nested, {
    ..@md.MdOptions::default(),
    section_queries: ["deploy"],
  })
  assert_true(out.contains("Deploy 5%"))
  assert_true(out.contains("Run rollback"))
  assert_true(!out.contains("Inspect logs"))
  assert_true(out.contains("OTHER SECTIONS (outline)"))
}
