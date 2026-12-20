# lib

Libraries written in Simple itself. There's no package manager or search
path yet: import a file by its path, relative to the importing file.

```simp
import "../lib/json.simp";
```

## json.simp

RFC 8259 JSON in plain safe Simple, no `unsafe`, no `extern`.

- `json_parse(src) -> (list JsonNode, int, error)`: the nodes, the index of
  the root, and an error whose message carries the byte offset of the
  problem. Nodes form a tree through int indices (`first_child`,
  `next_sibling`, -1 for none), the way the guide says to model trees.
- `json_stringify(nodes, root) -> str`: compact JSON. Numbers and string
  contents are kept as the exact source bytes, so parse then stringify of
  compact input gives back the same bytes.
- Lookups: `json_kind`, `json_get_key`, `json_get_index`, `json_child_count`,
  `json_bool_val`, `json_num_raw`, `json_str_raw`, `json_str_decoded`.
  Kinds are 0 null, 1 bool, 2 number, 3 string, 4 array, 5 object.
- Nesting is capped at 512 levels; the parser and serializer use an explicit
  stack, never recursion.

`json_str_decoded` turns `\n \t \" \\ \/` and ASCII `\uXXXX` into bytes and
leaves other `\uXXXX` escapes as written, until Simple can make a str from
an arbitrary byte (simple-lang #21).

`examples/json.simp` round-trips about 1.1 MB. On an M5 the parse of 1 MB
takes about 5 ms.
