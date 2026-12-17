// tide-cli skeleton 35, f9b834c549679144: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// The binary built for native: the path of its executable.
async fn binary() -> String {
  let built = @process.run(
    "moon",
    ["build", "--target", "native", "cmd/main"],
    stdout=Collect,
    stderr=Collect,
  )
  let path = built
    .stdout_text()
    .split("\n")
    .filter_map(line => {
      let line = line.trim()
      if line.has_suffix("main.exe") {
        line.split(" ").to_array().last().map(path => path.to_owned())
      } else {
        None
      }
    })
  guard path.next() is Some(path) else {
    fail("`moon build` named no main.exe: \{built.stdout_text()}")
  }
  path
}

///|
/// What the real binary answers `args`: its exit code, stdout and stderr.
/// `exe` is the binary already built, when a test has it.
async fn run(args : Array[String], exe? : String) -> (Int32, String, String) {
  let exe = match exe {
    Some(exe) => exe
    None => binary()
  }
  let ran = @process.run(
    exe,
    args,
    stdin=Empty,
    stdout=Collect,
    stderr=Collect,
    accepted_exit_code=_ => true,
  )
  (ran.exit_code, ran.stdout_text(), ran.stderr_text())
}

///|
async test "doctor answers its findings, exit 0" {
  let (code, out, err) = run(["doctor"])
  assert_eq((code, err), (0, ""))
  assert_eq(@json.parse(out), { "findings": [] })
}

///|
async test "--version names the binary and its stamped version" {
  let (code, out, err) = run(["--version"])
  assert_eq((code, err), (0, ""))
  assert_true(out.has_prefix("\{@core.binary} 0.1.0"), msg=out)
}

///|
async test "--help answers the manual's index" {
  let (code, out, err) = run(["--help"])
  assert_eq((code, err), (0, ""))
  assert_eq(out, manual().index())
}

///|
async test "a command there is not is refused: usage, exit 2" {
  let (code, out, err) = run(["nosuch"])
  assert_eq((code, err), (2, ""))
  let answer : @core.Answer = @json.from_json(@json.parse(out))
  guard answer is Refused(faults~, ..) && faults.length() == 1 else {
    fail("not one fault: \{out}")
  }
  assert_eq(faults[0].code, Usage)
  assert_eq(
    faults[0].fix,
    "run `\{@core.binary} --help`, then the command with what it takes",
  )
}

///|
test "the manual is whole" {
  @help.check(manual())
}

///|
/// The core's `Request`, as committed: generated from the manual, whose one
/// writer is the test below.
let request_path : String = "core/request.mbt"

///|
/// The command that writes `core/request.mbt` again from the manual.
let rewrite : String = "SIMHANGAR_REQUEST=write moon test --target native -p simhangar/cmd/main"

///|
async test "core/request.mbt is what the manual generates" {
  let generated = manual().request_source(rewrite~)
  if @env.get_env_var("SIMHANGAR_REQUEST") == Some("write") {
    @fs.write_text(request_path, generated)
  }
  // The skeleton's header, while it heads the file, is the skeleton's own
  // line, not the manual's.
  let committed = @fs.read_text(request_path)
  let committed = match committed.split_once("\n\n") {
    Some((first, rest)) if first.has_prefix("// tide-cli skeleton ") &&
      !first.contains("\n") => rest.to_owned()
    _ => committed
  }
  assert_true(
    committed == generated,
    msg="\{request_path} is not what the manual generates: run `\{rewrite}`",
  )
}
