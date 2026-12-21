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

## process.simp

Works on macOS and Linux: it reads errno through the `errno()` built-in and
uses only fcntl constants the two share.

Child processes, pipes, and Chromium's `--remote-debugging-pipe` (fd 3 / fd 4)
layout, written in plain Simple over `extern` + `unsafe` (requires `str_from`
and `cstr`).

- `proc_spawn(path, args, env) -> (Proc, error)`: launches `path` via
  `posix_spawn` (`posix_spawnp` only when `path` contains no `/`), setting
  `argv[0]` to `path` and passing `env` explicitly as `"KEY=value"` entries
  (the parent's environment is never inherited). `Proc` holds `pid`, `stdin`
  (child fd 0), `stdout` (child fd 1), `cdp_in` (child fd 3), and `cdp_out`
  (child fd 4). Pipe ends are moved to `>= 10` with `F_DUPFD_CLOEXEC` before
  `dup2`, so target fds never collide and parent-kept fds carry `FD_CLOEXEC`.
- `proc_run(path, args, env) -> (str, int, error)`: spawns, closes stdin and
  CDP pipes, reads stdout to EOF, waits, and returns `(stdout, exit_code, err)`.
- `fd_write(fd, data) -> error`, `fd_read(fd, max) -> (str, error)` (`""` at
  EOF), `fd_close(fd) -> error`, `proc_wait(pid) -> (int, error)`, and
  `proc_kill(pid, signal) -> error`.

## strings.simp

Common string helpers in plain safe Simple, no `unsafe`, no `extern`.

- Search: `str_find(s, sub) -> int` (`-1` if absent),
  `str_find_from(s, sub, start) -> int`, `str_contains(s, sub) -> bool`,
  `str_starts_with(s, prefix) -> bool`, `str_ends_with(s, suffix) -> bool`.
  Uses KMP for multi-byte patterns (O(n + m) worst case) and a direct byte
  loop for 1-byte patterns.
- Split / join: `str_split(s, sep) -> (list str, error)` (empty `sep` is an
  error value; adjacent or edge separators produce `""`),
  `str_join(parts, sep) -> str` (balanced pairwise chunk merge).
- Transform: `str_trim(s)`, `str_trim_left(s)`, `str_trim_right(s)` (ASCII
  whitespace), `str_replace(s, old, new)` (all non-overlapping occurrences;
  empty `old` returns `s`), `str_to_lower(s)` and `str_to_upper(s)` (ASCII
  only), `str_repeat(s, n)` (binary squaring; `n <= 0` returns `""`).

See `examples/strings_lib.simp`.

## http.simp

HTTP/HTTPS client over libcurl (in-memory via `open_memstream`, no temp files).
Link with `--link curl`:

```sh
simplec program.simp --link curl -o program
```

Works on macOS and Linux using ABI-stable libcurl option numbers.

- `http_init() -> error`: call once at startup (calls
  `curl_global_init(CURL_GLOBAL_DEFAULT)`). Never init/cleanup per request.
- `http_opts_default() -> HttpOpts`: `timeout_s = 30`,
  `connect_timeout_s = 10`, `max_body_bytes = 4194304` (4 MiB, enforced by a
  streaming write callback), `follow_redirects = false`, `https_only = true`
  (only `https://`, plus `http://127.0.0.1` for local tests).
- `http_get(url, headers, opts) -> (HttpResponse, error)` and
  `http_post(url, headers, body, opts) -> (HttpResponse, error)`:
  `HttpResponse` has `status: int`, `body: str`, and
  `headers: map str str` with lower-case header names.
- `open_memstream` buffers are read only after `fflush()` so pointers and
  sizes are guaranteed up to date (never before flush/close).

See `examples/http.simp`.
