# 13. Talking to the Outside

*(New in v0.85.)* Until now every Simple program was a sealed box: it
computed, it printed, it ended. This chapter opens the box — program
arguments, standard input, files, and exit codes. It's a short chapter,
because the API is small on purpose: seven builtins, and you already
know the error handling that powers them.

This milestone was *deliberately sequenced after errors*. Opening a file
that isn't there is the textbook failure-as-data case, and we refused to
ship file IO with a guessy "empty string means something went wrong"
convention. Now `read_file` can tell you what happened, because
[chapter 12](12-errors-as-values.md) gave it the words.

## Arguments: `argc()` and `arg(i)`

C convention, the one every shell and OS speaks: `arg(0)` is the
program's own path, real arguments start at `arg(1)`, and `argc()`
counts them all.

```simp
// ./greet Ada Grace
fn main() {
    for (i in 1..argc()) {
        print("hello " + arg(i));    // hello Ada, hello Grace
    }
}
```

`arg(i)` is bounds-checked like everything else in Simple: asking for
an argument that isn't there stops the program with the same clear
runtime error as an array overrun — never garbage, never undefined
behavior.

## Standard input: `input()` and `read_all()`

```simp
let name = input();       // one line, newline stripped
print("hi " + name);

let rest = read_all();    // everything remaining, until EOF
```

At end-of-input both return `""`. That makes the classic filter loop
three lines:

```simp
while (true) {
    let line = input();
    if (len(line) == 0) { break; }
    print(line);
}
```

(Yes, that also stops at a blank line — if your input has meaningful
blank lines, slurp with `read_all()` and split yourself. If real
programs hit this often, a richer read API can earn its place later.)

## Files: `read_file` and `write_file`

Whole-file operations — the 90% case — with real errors:

```simp
let (cfg, e) = read_file("app.conf");
if (e != ok) {
    print("cannot start: " + e.msg);   // cannot open app.conf
    exit(1);
}

let e2 = write_file("out.txt", result);
if (e2 != ok) { print(e2.msg); }
```

`read_file` returns `(str, error)` — you *must* receive both, so a
missing file can never be silently mistaken for an empty one.
`write_file` returns the `error` alone. The messages carry the path,
because future-you debugging at midnight deserves to know *which* file.

Streaming, appending, and binary interfaces can come later without
touching these two.

## Exit codes: `return` from `main`, or `exit(n)`

A program's status is how scripts and build systems read its verdict.
Two ways to set it:

```simp
fn main() -> int {
    if (argc() < 2) {
        print("usage: tool <file>");
        exit(2);                 // immediate, from anywhere
    }
    // ... work ...
    return 0;                    // the normal way out
}
```

`main` may return `int` (or nothing, which means 0). `exit(n)` ends the
program immediately from any depth — and it still releases everything
on the way out, so even the exit path is leak-clean. Not that the OS
would care — but *we* care, because the leak checker runs on every
example and zero means zero.

## A complete tool in twenty lines

Everything in this chapter, one program — count lines in a file:

```simp
fn main() -> int {
    if (argc() < 2) {
        print("usage: lc <file>");
        return 2;
    }
    let (txt, e) = read_file(arg(1));
    if (e != ok) {
        print(e.msg);
        return 1;
    }
    let mut lines = 0;
    for (i in 0..len(txt)) {
        if (txt[i] == '\n') { lines = lines + 1; }
    }
    print(lines);
    return 0;
}
```

That's a real Unix citizen: arguments, file, error to report, status
code. And it's the doorway to the long-term dream — a compiler reads
source files and writes object files, and as of this chapter, a Simple
program can do both.

## Clocks and sleeping

For timing and backoff without `unsafe`, Simple provides a monotonic clock
(it never jumps backward when the wall clock changes) and a millisecond
sleep:

```simp
let t0 = now_ms();       // monotonic milliseconds (now_ns() for nanoseconds)
sleep_ms(20);            // resumes if interrupted by a signal; n < 0 stops the program
let elapsed = now_ms() - t0;
print(elapsed >= 20);
```

## TCP networking

Simple also includes safe TCP built-ins returning `(T, error)` or `error`
(no `unsafe` needed):

```simp
let (lfd, le) = tcp_listen("127.0.0.1", 0);   // SO_REUSEADDR, backlog 64
let (port, pe) = tcp_port(lfd);               // assigned port via getsockname
let (cfd, ce) = tcp_connect("127.0.0.1", port);
let (sfd, ae) = tcp_accept(lfd);
let _ = net_send(cfd, "ping");
let (msg, re) = net_recv(sfd, 64);            // "" with ok at EOF
let _ = net_close(cfd);
let _ = net_close(sfd);
let _ = net_close(lfd);
```

`tcp_connect` and `tcp_listen` resolve hostnames, IPv4, and IPv6 addresses
with `getaddrinfo`. `net_send` loops until the entire string is sent (retrying
on `EINTR`) and avoids `SIGPIPE` (`SO_NOSIGPIPE` on macOS, `MSG_NOSIGNAL` on
Linux), so writing to a closed peer returns an `error` value instead of
terminating the process.

## Appending and listing directories

Two more safe built-ins round out basic file work:

```simp
let ae = append_file("log.txt", "another line\n");  // creates if missing, O_APPEND
let (names, le) = list_dir(".");                    // no "." or "..", sorted bytewise
```

`list_dir` excludes `.` and `..` and sorts names bytewise, so the order is
identical on macOS and Linux.

## HTTP with `lib/http.simp`

For HTTP and HTTPS requests without shell calls or temp files, import
`lib/http.simp` and compile with `--link curl`:

```simp
import "../lib/http.simp";

fn main() {
    let _ = http_init();  // call once at startup
    let opts = http_opts_default(); // https_only, no redirects, 4 MiB cap
    let hdrs = list str;
    let (resp, err) = http_get("https://example.com/", hdrs, opts);
    if (err == ok) {
        print(resp.status);
        print(resp.body);
    }
}
```

Response bodies and headers stay in memory via `open_memstream` and are read
only after `fflush()`. Header names in `resp.headers` are lower-case. See
`examples/http.simp` and `lib/README.md`.

## SQLite with `lib/sqlite.simp`

For embedded SQLite databases without `unsafe` pointer code in the caller and
without `sqlite3_exec` callbacks, import `lib/sqlite.simp` and compile with
`--link sqlite3`:

```simp
import "../lib/sqlite.simp";

fn main() {
    let (db, err) = db_open(":memory:");
    if (err != ok) { return; }
    let _ = db_exec(db, "CREATE TABLE notes(id INTEGER PRIMARY KEY, body TEXT);");
    let (st, _) = db_prepare(db, "INSERT INTO notes(id, body) VALUES (?, ?);");
    let _ = bind_int(st, 1, 1);
    let _ = bind_text(st, 2, "a" + chr(0) + "b");
    let (_, _) = step(st);
    let _ = finalize(st);
    let _ = db_close(db);
}
```

Text and blob columns are bound with their explicit length and read back via
`sqlite3_column_bytes()`, so embedded NUL bytes survive. Use `db_tx`,
`db_tx_commit`, and `db_tx_rollback` for transactions. See
`examples/sqlite.simp` and `lib/README.md`.

## Cryptography with `lib/sodium.simp`

For sealed boxes, Ed25519 detached signatures, SHA-256, keyed or unkeyed
generic hashing (`generichash`), random bytes, and constant-time equality
without `unsafe` pointer code in the caller, import
`lib/sodium.simp` and compile with `--link sodium` (plus `--libdir
"$(brew --prefix libsodium)/lib"` on macOS with Homebrew):

```simp
import "../lib/sodium.simp";

fn main() {
    let (pk, sk, _) = box_keypair();
    let (ct, _) = box_seal("secret message", pk);
    let (plain, err) = box_seal_open(ct, pk, sk);
    if (err == ok) { print(plain); }
}
```

Keys, digests, signatures, and ciphertexts are raw byte `str` values with
exact length checks; use `hex_encode` and `hex_decode` when serializing as
text. See `examples/sodium.simp` and `lib/README.md`.

## Binary data, env vars, cwd, and temp dirs with `lib/bytes.simp`

`read_file` and `write_file` already handle binary bytes including NULs. To
parse binary formats safely without pointer arithmetic, import `lib/bytes.simp`
(no extra `--link` flags needed):

```simp
import "../lib/bytes.simp";

fn main() {
    let (data, e) = read_file("header.bin");
    if (e != ok) { return; }
    let r0 = bytes_reader(data);
    let (r1, magic, e1) = read_u32_be(r0);
    let (r2, count, e2) = read_u16_le(r1);
    if (e1 == ok && e2 == ok) {
        print(count);
    }
    let (home, has_home) = env("HOME");
    let (here, e_here) = cwd();
    let (tmp, et) = make_temp_dir("app-");
}
```

Every `BytesReader` read is bounds-checked and returns an error on short input
instead of trapping. See `examples/bytes.simp` and `lib/README.md`.

## Several children at once with `lib/poll.simp`

`fd_read` waits until its one fd has data. When a program runs a few child
processes, it needs to read whichever one has something, and check which have
finished without waiting on the rest:

```simp
import "../lib/process.simp";
import "../lib/poll.simp";

fn main() {
    let mut fds = list int;   // the children's stdout pipes
    // ... proc_spawn a few children and push(fds, p.stdout) ...
    let (rev, e) = poll_fds(fds, 1000);
    if (e != ok) { return; }
    for (i in 0..len(fds)) {
        if (poll_ready(rev[i])) {
            let (chunk, re) = fd_read(fds[i], 4096);
            // "" means that child closed its end
        }
    }
    let (done, code, we) = proc_try_wait(pid); // never blocks
}
```

Any bit in a revents value means "read now": at end of file Linux sets only
POLLHUP, not POLLIN. See `examples/poll.simp` and `lib/README.md`.

## Stopping cleanly with `lib/signal.simp`

A program that runs for a long time should finish what it's doing when it's
told to stop, not die halfway. Hold the stop signals, then check for them in
the main loop:

```simp
import "../lib/signal.simp";

fn main() -> int {
    let mut stops = list int;
    push(stops, signal_term());
    push(stops, signal_int());
    let _e = signal_hold(stops);
    while (true) {
        // ... a round of work, or a poll_fds with a timeout ...
        let (sig, _te) = signal_take(stops);
        if (sig != 0) { break; }
    }
    // clean up, then
    return 0;
}
```

There is no signal handler: the signal waits until the loop asks for it.
Children started with `proc_spawn` don't inherit the held signals. See
`examples/signal.simp`.

## Tools for AI models with `lib/mcp.simp`

MCP is how tools like Claude Code call programs: JSON messages, one per line,
over the program's stdin and stdout. `lib/mcp.simp` speaks the protocol, and
your program only answers the tool calls:

```simp
import "../lib/mcp.simp";

fn main() -> int {
    let mut tools = list McpTool;
    push(tools, mcp_tool("echo", "Return the text it was given.",
        "{\"type\":\"object\",\"properties\":{\"text\":{\"type\":\"string\"}}}"));
    let mut srv = mcp_server("demo", "1.0.0", tools);
    while (true) {
        let (s2, call, more) = mcp_next(srv);
        srv = s2;
        if (!more) { break; }
        let _e = mcp_reply(call, call.args, false);
    }
    return 0;
}
```

Point an MCP config's `command` at the compiled program and Claude Code lists
its tools and calls them. See `examples/mcp.simp`.

---

**Next:** [Maps →](14-maps.md)
