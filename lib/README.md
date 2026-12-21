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

`json_str_decoded` turns every escape into bytes: `\n \t \r \b \f \" \\ \/`,
and `\uXXXX` into UTF-8, with a surrogate pair as one code point and a lone
surrogate as U+FFFD. `json_quote(s) -> str` goes the other way: the JSON string
literal for `s`, quotes included, escaping `"`, `\` and control characters and
keeping UTF-8 as is, so quoting, parsing and decoding gives back the same
bytes. `examples/json_text.simp` checks both with curly quotes, emoji and
Hindi text.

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
- `proc_try_wait(pid) -> (bool, int, error)`: `waitpid` with `WNOHANG`.
  `(false, -1)` while the child runs, `(true, code)` once it has exited (and
  is reaped), with 128 + signal for a signaled child.

- `proc_spawn_with(path, args, env, opts) -> (Proc, error)`: `proc_spawn` with
  `ProcOpts` from `proc_opts()`. `opts.stderr_pipe = true` gives the child's fd 2
  its own pipe, read from `Proc.stderr` (`-1` otherwise). `opts.new_group = true`
  starts the child in a new process group whose id is its pid.
- `proc_exec(path, args, env) -> error`: replaces this program with `path`
  (`execve`), keeping the pid, stdin, stdout, stderr and terminal, with exactly
  `env`. For a wrapper that sets things up and hands over, like an interactive
  login. It returns only if the exec failed.
- `proc_kill_group(pid, signal) -> error`: signals the whole group of a child
  started with `new_group`, so a shell, test run or build it started stops too.
  `proc_kill` signals only the one process; the rest keep running.
- Children start with no signals blocked (`POSIX_SPAWN_SETSIGMASK`), even
  when the parent holds some with `lib/signal.simp`.

## time.simp

Wall-clock time on macOS and Linux. `now_ms()` and `now_ns()` are monotonic,
right for durations and wrong for "when": use these for timestamps.

- `unix_ms() -> int`: milliseconds since 1970-01-01 UTC (`CLOCK_REALTIME`).
- `utc_iso(ms) -> str`: an ISO-8601 UTC timestamp, `2026-12-22T00:05:07.123Z`,
  for any `ms`, before 1970 included.

`examples/time.simp` checks fixed dates (leap days, 2100, the millisecond
before 1970) against known values.

## fs.simp

Folders and paths on macOS and Linux, errors as values. It avoids `struct
stat`, which is laid out differently on the two: existence comes from
`access`, "is a folder" from `access("path/.")` (lookup permission only, so it
works on folders a sandbox can't list), "is a symlink" from `readlink`.

- `mkdir_p(path) -> error`: makes the folder and missing parents; a folder
  that's already there is fine, a file in the way is an error.
- `path_exists(path)`, `is_dir(path)`, `is_symlink(path) -> bool`.
- `change_dir(path) -> error`: makes `path` the working folder (chdir); children
  and a program it `proc_exec`s into start there.
- `real_path(path) -> (str, error)`: the absolute path with symlinks, `.` and
  `..` resolved; the path must exist. On macOS `/tmp` resolves to `/private/tmp`.
- `remove_file(path) -> error`: a file or a symlink, never a folder.
- `remove_tree(path) -> error`: like `rm -rf`, but a missing path is an
  error, `/` is refused, and symlinks are removed as links, never followed.
- `rename_path(from, to) -> error`: rename or move on one file system.

`examples/fs.simp` builds, renames and removes a nested tree in a temp folder
and checks a symlink inside it doesn't take `remove_tree` outside.

## mcp.simp

An MCP server over stdio (JSON-RPC 2.0, one message per line), in safe Simple
over `lib/json.simp` and `fd_read`/`fd_write`. The library answers the protocol
itself (initialize, echoing the client's protocol version; ping; tools/list;
notifications; parse errors as -32700, unknown methods as -32601, unknown
tools as -32602) and hands the program only the tool calls.

- `mcp_tool(name, description, schema_json) -> McpTool` and
  `mcp_server(name, version, tools) -> McpServer`.
- `mcp_next(srv) -> (McpServer, McpCall, bool)`: blocks on stdin until the next
  tool call; `false` once stdin has closed. `McpCall` has `id` (the raw JSON
  id), `tool`, and `args` (the arguments object as JSON text).
- `mcp_reply(call, text, is_error) -> error`: a text result; `is_error` marks a
  tool-level failure that the model sees. `mcp_reply_error(call, code, msg)`
  answers with a JSON-RPC error instead.
- `mcp_feed(srv, chunk)` and `mcp_take(srv) -> (McpServer, McpCall, bool)`: the
  same without blocking, for a program that polls stdin with other fds.

Simple has no function values, so the program runs the loop and dispatches on
`call.tool`. Replies go straight to fd 1 unbuffered; don't `print()` in an MCP
server, since the client reads stdout as protocol. `examples/mcp.simp` serves
`add` and `echo`; Claude Code runs it with an MCP config whose `command` is the
compiled binary.

## signal.simp

Works on macOS and Linux. Stop cleanly on SIGTERM or SIGINT without a signal
handler, so nothing has to be async-signal-safe.

- `signal_hold(sigs) -> error`: blocks the given signals for this process.
  They no longer end it; they wait pending.
- `signal_take(sigs) -> (int, error)`: the first pending signal of `sigs`,
  consumed so it's reported once, or `0`. Call it from the main loop, for
  example after each `poll_fds` timeout.
- `signal_hup()`, `signal_int()`, `signal_term()`: 1, 2 and 15.

`examples/signal.simp` holds SIGTERM and SIGINT, sends both to itself, kills a
child with SIGTERM while they're held, and stops a poll loop on a SIGTERM
sent by another process.

## poll.simp

Works on macOS and Linux (the pollfd layout and the POLL* bits are the same
on both). Wait on several file descriptors at once, for example the stdout
pipes of a few child processes.

- `poll_fds(fds, timeout_ms) -> (list int, error)`: blocks until one fd has
  something to report or the timeout passes (`-1` waits for ever, `0` just
  checks) and returns each fd's revents in the same order. Negative fds are
  skipped and report `0`. If a signal interrupts the wait, every entry is `0`
  and the error is `ok`, so a loop just waits again. An empty list is an error.
- `poll_ready(rev) -> bool`: true for any bit set. Read the fd then; a read
  returning `""` is the end. Linux reports end of file as POLLHUP without
  POLLIN, so testing only for POLLIN hangs there.
- `poll_closed(rev) -> bool`: the other end closed or the fd is in error
  (POLLHUP, POLLERR or POLLNVAL).
- `poll_in()`, `poll_err()`, `poll_hup()`, `poll_nval()`: the bit values.

`examples/poll.simp` reads three children at once, times out on a silent
pipe, and reaps each child with `proc_try_wait`.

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

## sqlite.simp

SQLite3 client library without `sqlite3_exec` callbacks. Link with
`--link sqlite3`:

```sh
simplec program.simp --link sqlite3 -o program
```

Handles (`Db`, `Stmt`, `DbTx`) hold opaque integers, so callers stay in safe
Simple without raw pointers.

- `db_open(path) -> (Db, error)` and `db_close(db) -> error`: opens/closes a
  database (`":memory:"` supported). On open failure, reads `sqlite3_errmsg`
  and closes any allocated handle before returning the error.
- `db_exec(db, sql) -> error`: splits multi-statement SQL on `;` outside quotes
  and comments and runs each statement via `sqlite3_prepare_v2` /
  `sqlite3_step` / `sqlite3_finalize` (draining any rows, e.g. `PRAGMA
  journal_mode=WAL`). `sqlite3_exec` is never called or declared.
- Prepared statements: `db_prepare(db, sql) -> (Stmt, error)`, 1-based
  `bind_int`, `bind_text`, `bind_blob`, `bind_null`, `step(st) -> (int, error)`
  (returning `sqlite_step_row()` = `100`, `sqlite_step_done()` = `101`, or an
  error carrying SQLite's message), `reset`, `clear_bindings`,
  `column_is_null`, `column_int`, `column_text`, `column_blob`, `finalize`.
  Text and blobs are bound with explicit length + `SQLITE_TRANSIENT` and read
  with `sqlite3_column_bytes()` + `str_from()`, so embedded NUL bytes survive.
- Helpers: `db_busy_timeout`, `db_last_insert_rowid`, `db_changes`, `db_errmsg`.
- Transactions: `db_tx(db) -> (DbTx, error)`, `db_tx_commit(tx) -> error`,
  `db_tx_rollback(tx) -> error`.

See `examples/sqlite.simp`.

## sodium.simp

libsodium bindings for sealed boxes, Ed25519 detached signatures, SHA-256,
generic hash (keyed/unkeyed BLAKE2b), random bytes, constant-time equality, and
hex encoding/decoding. Link with
`--link sodium` (on macOS with Homebrew, pass `--libdir "$(brew --prefix
libsodium)/lib"`):

```sh
simplec program.simp --link sodium -o program
```

All keys, signatures, digests, and ciphertexts are `str` (raw NUL-safe bytes)
with exact length checks before calling libsodium; callers stay in safe Simple
with no raw pointers.

- `sodium_init_once() -> error`: wraps `sodium_init()` (called automatically
  by every function; safe to call once at startup before threads).
- Sealed boxes (X25519): `box_keypair() -> (str, str, error)` (32 B pk, 32 B
  sk), `box_seal(msg, pk) -> (str, error)` (adds 48 B overhead),
  `box_seal_open(ciphertext, pk, sk) -> (str, error)` (rejects tampered or
  short input and wrong keypairs).
- Detached signatures (Ed25519): `sign_keypair() -> (str, str, error)` (32 B
  pk, 64 B sk), `sign_detached(msg, sk) -> (str, error)` (64 B sig),
  `sign_verify_detached(sig, msg, pk) -> error`.
- Hashing & helpers: `sha256(data) -> (str, error)` (32 B digest),
  `generichash(data, key, out_len) -> (str, error)` (BLAKE2b; `out_len` 16..64,
  `key` 16..64 raw bytes or `""` for unkeyed), `random_bytes(n) -> (str, error)`,
  `ct_equal(a, b) -> bool` (`sodium_memcmp`), `hex_encode(data) -> str`,
  `hex_decode(s) -> (str, error)`.

See `examples/sodium.simp`.

## bytes.simp

Safe binary reader, UTF-16LE decoder, environment lookup, and temp-directory
helper. No extra `--link` flags needed (uses libc only on macOS and Linux).

Simple's built-in `read_file` and `write_file` already open files in binary
mode (`"rb"` / `"wb"`) and preserve exact byte lengths including NULs, so no
separate `read_file_bytes` / `write_file_bytes` functions are needed.

- `BytesReader` (`bytes_reader(data)`, `bytes_remaining`, `bytes_eof`,
  `bytes_seek`, `bytes_skip`): every read is bounds-checked and returns an
  `error` instead of trapping.
- Reads: `read_u8`, `read_u16_le` / `read_u16_be`, `read_u32_le` /
  `read_u32_be`, `read_u64_le` / `read_u64_be`, `read_i32_le` / `read_i32_be`,
  `read_i64_le` / `read_i64_be`, `read_f64_le` / `read_f64_be`, `read_slice`,
  `read_lp_u16_le`, `read_lp_u32_le`.
- Text: `utf8_encode_cp(cp)`, `utf16le_to_str(data) -> (str, error)` (handles
  surrogate pairs; rejects odd lengths; replaces lone surrogates with U+FFFD).
- OS helpers: `env(name) -> (str, bool)`, `env_list() -> list str` (the whole environment as
`NAME=value`, for handing it to a child, since nothing is inherited implicitly), `cwd() -> (str, error)`, and
  `make_temp_dir(prefix) -> (str, error)` (mode 0700 via `mkdtemp` under
  `$TMPDIR`, `/tmp`, or `build/`).

Bounds failures are error values, never traps: `tests/safety/bytes/oob_reads.simp`
(part of `tests/safety/run_safety.sh`) checks every read width on empty, short,
and malformed input, negative/out-of-range seeks and skips, oversized
length-prefixes, and odd-length UTF-16.

See `examples/bytes.simp`.
