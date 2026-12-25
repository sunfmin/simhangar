///|
/// The commands of a tool made for these tests: one of every kind of
/// argument and field.
enum Cmd {
  Launch
  Fetch
}

///|
impl @help.Command for Cmd with fn help(self) {
  match self {
    Launch =>
      @help.CommandHelp::new(
        "launch",
        group="Run by the agent",
        text="Launches one thing.",
        args=[
          @help.Arg::positional("id", help="The thing.", field=Whole),
          @help.Arg::option(
            "mode",
            help="How fast.",
            values=[("fast", "Fast."), ("slow", "Slow.")],
            default="fast",
            field=Text,
          ),
          @help.Arg::option(
            "tag",
            help="A tag.",
            repeatable=true,
            field=List(Text),
          ),
          @help.Arg::option(
            "token",
            help="The token.",
            env="T_TOKEN",
            field=Optional(Text),
          ),
          @help.Arg::flag("dry-run", help="Changes nothing.", field=Switch),
        ],
      )
    Fetch =>
      @help.CommandHelp::new(
        "fetch",
        group="Run by the agent",
        text="Fetches things.",
        args=[
          @help.Arg::positional("verb", help="What to fetch.", values=[
            ("one", "One thing."),
            ("all", "Every thing."),
          ]),
          @help.Arg::option("key", help="Which one.", field=Text, verbs=["one"]),
        ],
      )
  }
}

///|
/// The manual of the tool `t`.
fn manual() -> @help.Help[Cmd] {
  @help.Help::new("t", text="Does things.", commands=[Launch, Fetch])
}

///|
/// What `argv` runs: the command's arguments, or a failure naming what
/// it parsed instead.
fn ran(
  argv : Array[String],
  env~ : Map[String, String] = {},
) -> @argparse.Matches raise {
  match manual().parse(argv, env~) {
    Run(Launch, matches) | Run(Fetch, matches) => matches
    Answer(text) => fail("answered: \{text}")
    Refused(why) => fail("refused: \{why}")
  }
}

///|
/// Why `argv` is refused, or a failure when it is not.
fn refused(argv : Array[String]) -> String raise {
  match manual().parse(argv) {
    Refused(why) => why
    Answer(text) => fail("answered: \{text}")
    Run(_, _) => fail("ran `\{argv.join(" ")}`")
  }
}

///|
test "parse reads each kind of argument, from argv, env and defaults" {
  let given = ran([
    "launch", "7", "--mode", "slow", "--tag", "a", "--tag", "b", "--dry-run",
  ])
  assert_eq(given.values.get("id"), Some(["7"]))
  assert_eq(given.values.get("mode"), Some(["slow"]))
  assert_eq(given.values.get("tag"), Some(["a", "b"]))
  assert_eq(given.flags.get("dry-run"), Some(true))
  let defaulted = ran(["launch", "7"], env={ "T_TOKEN": "s" })
  assert_eq(defaulted.values.get("mode"), Some(["fast"]))
  assert_eq(defaulted.values.get("token"), Some(["s"]))
  guard manual().parse(["fetch", "all"]) is Run(Fetch, _) else {
    fail("`fetch all` does not run fetch")
  }
}

///|
test "parse refuses a value an argument does not list" {
  assert_eq(
    refused(["launch", "7", "--mode", "warp"]),
    "`--mode` takes `fast`, `slow`, not `warp`; run `t launch --help`",
  )
  assert_eq(
    refused(["fetch", "some"]),
    "`<verb>` takes `one`, `all`, not `some`; run `t fetch --help`",
  )
}

///|
test "parse refuses what argparse cannot read, pointing at the help of the command named" {
  for
    case in [
      ([], "--help"),
      (["nosuch"], "--help"),
      (["launch"], "launch --help"),
      (["launch", "7", "--mode"], "launch --help"),
    ] {
    let (argv, help) = case
    let why = refused(argv)
    assert_true(why.has_suffix("; run `t \{help}`"), msg=why)
    assert_false(why.has_prefix("error: "), msg=why)
  }
}

///|
test "--help anywhere answers the page of the command it follows" {
  let m = manual()
  guard m.parse(["launch", "7", "--help"]) is Answer(page) else {
    fail("launch --help did not answer")
  }
  assert_eq(page, m.command_help("launch"))
  guard m.parse(["-h"]) is Answer(index) else { fail("-h did not answer") }
  assert_eq(index, m.index())
  // After `--`, `--help` is a value, not a request for help.
  assert_true(m.parse(["fetch", "--", "--help"]) is Refused(_))
}

///|
test "request reads each field as its argument declares it" {
  let m = manual()
  assert_eq(
    m.request(Launch, ran(["launch", "7", "--tag", "a", "--tag", "b"])),
    Ok({
      "command": "launch",
      "id": 7,
      "mode": "fast",
      "tag": ["a", "b"],
      "token": null,
      "dry_run": false,
    }),
  )
  assert_eq(
    m.request(
      Launch,
      ran(["launch", "7", "--mode", "slow", "--token", "s", "--dry-run"]),
    ),
    Ok({
      "command": "launch",
      "id": 7,
      "mode": "slow",
      "tag": [],
      "token": "s",
      "dry_run": true,
    }),
  )
  assert_eq(
    m.request(Launch, ran(["launch", "x"])),
    Err("`<id>` is a whole number, not `x`"),
  )
}

///|
test "request takes a verb's own fields, and refuses one it lacks" {
  let m = manual()
  assert_eq(
    m.request(Fetch, ran(["fetch", "one", "--key", "k"])),
    Ok({ "command": "fetch", "verb": "one", "key": "k" }),
  )
  assert_eq(
    m.request(Fetch, ran(["fetch", "all"])),
    Ok({ "command": "fetch", "verb": "all" }),
  )
  assert_eq(
    m.request(Fetch, ran(["fetch", "one"])),
    Err("`t fetch one` takes `--key <key>`"),
  )
}

///|
/// The faults `answer` raises, or a failure when it answers.
fn faults(answer : () -> String raise @help.Faults) -> Array[String] raise {
  try answer() catch {
    Faults(faults) => faults
  } noraise {
    page => fail("answered: \{page}")
  }
}

///|
test "a page that does not exist is a fault naming those that do" {
  let m = manual().topic(@help.Topic::new("auth", "Signing in."))
  assert_eq(faults(() => m.command_help("nosuch")), [
    "no command `nosuch`; commands are `launch`, `fetch`",
  ])
  assert_eq(faults(() => m.topic_help("nosuch")), [
    "no topic `nosuch`; topics are `auth`",
  ])
  assert_eq(faults(() => manual().topic_help("nosuch")), [
    "no topic `nosuch`; topics are none",
  ])
}

///|
test "help answers a command's page, a topic's, or with `all` the manual" {
  let m = manual().topic(@help.Topic::new("auth", "Signing in. Then more."))
  assert_eq(m.topic_help("all"), m.manual())
  let auth = m.topic_help("auth")
  assert_true(auth.has_prefix("# `t help auth`\n"), msg=auth)
  assert_true(auth.contains("Signing in. Then more."), msg=auth)
  let launch = m.command_help("launch")
  assert_true(launch.contains("Launches one thing."), msg=launch)
  assert_false(launch.contains("Fetches things."), msg=launch)
}

///|
test "paths: one per command served, one per verb of a command with verbs" {
  let paths = manual().paths(served=_ => true)
  assert_eq(paths.map(p => (p.1, p.2)), [
    ("/launch", "Launches one thing."),
    ("/fetch/one", "Fetches things."),
    ("/fetch/all", "Fetches things."),
  ])
  let launched = manual().paths(served=c => c is Launch)
  assert_eq(launched.map(p => p.1), ["/launch"])
}

///|
test "a topic's line in the index is its first sentence" {
  for
    case in [
      ("Signing in. Then more.", "Signing in."),
      ("Run `a.b. c` first! Then.", "Run `a.b. c` first!"),
      ("Is v1.2 out?", "Is v1.2 out?"),
    ] {
    let index = manual().topic(@help.Topic::new("auth", case.0)).index()
    assert_true(index.contains("- `t help auth`: \{case.1}\n"), msg=index)
  }
}

///|
test "a topic that does not open with a sentence is a fault" {
  for
    markdown in [
      "", " Indented.", "> Quoted.", "| A | table. |", "- An item.", "* An item.",
      "## A section.", "```\nA fence.\n```", "No end", "Ends in code `a. b`",
    ] {
    let m = manual().topic(@help.Topic::new("auth", markdown))
    assert_eq(
      faults(() => {
        @help.check(m)
        ""
      }),
      ["topic `auth` does not open with a sentence"],
    )
  }
  @help.check(manual().topic(@help.Topic::new("auth", "Signing in.")))
}

///|
/// A command with verbs, a field of its own on one and one beside both:
/// what [@help.Help::request_source] writes as a verb enum.
enum Note {
  Note
}

///|
impl @help.Command for Note with fn help(_) {
  @help.CommandHelp::new("note", group="Run by the agent", text="Notes.", args=[
    @help.Arg::positional("verb", help="What to do.", values=[
      (
        "add", "Adds one note to the notebook the tool keeps, at its end, after every note it already holds.",
      ),
      ("list", "Lists them."),
    ]),
    @help.Arg::option("text", help="The note.", field=Text, verbs=["add"]),
    @help.Arg::option("book", help="Which one.", field=Optional(Text)),
  ])
}

///|
test "request_source writes a command's verbs as an enum of their own" {
  let m = @help.Help::new("t", text="Does things.", commands=[Note::Note])
  inspect(
    m.request_source(rewrite="w"),
    content=(
      #|// Generated from the manual by `w`: never edit it by hand.
      #|
      #|///|
      #|/// A command, as data: what the binary parsed, one variant per command of
      #|/// the manual, each field declared by an argument of the command.
      #|#derive(Eq, Debug)
      #|pub(all) enum Request {
      #|  /// `note`, as `--help` says.
      #|  Note(NoteVerb, book~ : String?)
      #|}
      #|
      #|///|
      #|/// The verbs of `note`.
      #|#derive(Eq, Debug)
      #|pub(all) enum NoteVerb {
      #|  /// `note add`: Adds one note to the notebook the tool keeps, at its end,
      #|  /// after every note it already holds.
      #|  Add(text~ : String)
      #|  /// `note list`: Lists them.
      #|  List
      #|}
      #|
      #|///|
      #|/// The request as JSON: its command under `command`, its verb under `verb`,
      #|/// its fields beside them, an optional field `null` when `None`.
      #|pub impl ToJson for Request with fn to_json(self) {
      #|  match self {
      #|    Note(Add(text~), book~) =>
      #|      @help.tagged("note", [("text", ToJson::to_json(text)), ("book", @help.nullable(book))], verb="add")
      #|    Note(List, book~) =>
      #|      @help.tagged("note", [("book", @help.nullable(book))], verb="list")
      #|  }
      #|}
      #|
      #|///|
      #|/// The request `json` holds, every key known: what [ToJson] writes, an
      #|/// optional field or a flag also left out.
      #|pub impl @json.FromJson for Request with fn from_json(json, path) {
      #|  let fields = @help.Fields::new(json, path)
      #|  let request : Request = match (fields.command(), fields.verb()) {
      #|    ("note", Some("add")) =>
      #|      Note(Add(text=fields.need("text")), book=fields.optional("book"))
      #|    ("note", Some("list")) => Note(List, book=fields.optional("book"))
      #|    (command, verb) => raise fields.unknown(command, verb)
      #|  }
      #|  fields.end()
      #|  request
      #|}
      #|
    ),
  )
}

///|
test "a topic's `#` heading, or one nested past `######`, is a fault; one fenced is text" {
  let titled = manual().topic(
    @help.Topic::new("auth", "Signing in.\n\n# Title"),
  )
  assert_eq(faults(() => titled.topic_help("auth")), [
    "topic `auth`: a `#` heading; the manual writes the title, start sections at `##`",
  ])
  let deep = manual().topic(
    @help.Topic::new("auth", "Signing in.\n\n###### Deep"),
  )
  assert_eq(faults(() => deep.manual()), [
    "topic `auth`: the heading `###### Deep` would sit past `######` in the manual",
  ])
  let fenced = manual().topic(
    @help.Topic::new("auth", "Signing in.\n\n```\n# Not a heading\n```"),
  )
  assert_true(fenced.topic_help("auth").contains("\n# Not a heading\n"))
}

///|
/// A command that is its help alone, for the faults [@help.check] finds in
/// its arguments' fields.
struct Made(@help.CommandHelp)

///|
impl @help.Command for Made with fn help(self) {
  self.0
}

///|
/// The faults of a tool `t` whose one command, `make`, takes `args`.
fn made_faults(
  args : Array[@help.Arg],
  request~ : Bool = true,
) -> Array[String] {
  let made = Made(
    @help.CommandHelp::new(
      "make",
      group="Run by the agent",
      text="Makes one.",
      args~,
      request~,
    ),
  )
  try
    @help.check(@help.Help::new("t", text="Does things.", commands=[made]))
  catch {
    Faults(faults) => faults
  } noraise {
    _ => []
  }
}

///|
test "a field its argument cannot fill, or whose key is the request's tag, is a fault" {
  assert_eq(
    made_faults([
      @help.Arg::flag("dry", help="Dry.", field=Text),
      @help.Arg::option("tag", help="A tag.", field=List(Text)),
      @help.Arg::option("do", help="What.", field=Text, key="command"),
    ]),
    [
      "`--dry` of `t make`: a flag's field, and only a flag's, is `Switch`", "`--tag <tag>` of `t make`: a `List` field is a repeatable option's",
      "`--do <do>` of `t make`: its key `command` is the request's tag",
    ],
  )
  assert_eq(
    made_faults(
      [@help.Arg::option("name", help="A name.", field=Text)],
      request=false,
    ),
    [
      "`--name <name>` of `t make` declares a field, and the command is no request",
    ],
  )
}

///|
test "two fields of one key are a fault only where one verb takes both" {
  let twice = (first : Array[String], second : Array[String]) => {
    [
      @help.Arg::positional("verb", help="What to do.", values=[
        ("add", "Adds."),
        ("list", "Lists."),
      ]),
      @help.Arg::option("text", help="One.", field=Text, verbs=first),
      @help.Arg::option(
        "note",
        help="Two.",
        field=Text,
        key="text",
        verbs=second,
      ),
    ]
  }
  let second = ["`--note <note>` of `t make`: a second field `text`"]
  assert_eq(made_faults(twice(["add"], ["add", "list"])), second)
  assert_eq(made_faults(twice([], ["add"])), second)
  assert_eq(made_faults(twice(["add"], [])), second)
  // One verb's field apart from the other's: the manual is whole.
  assert_eq(made_faults(twice(["add"], ["list"])), [])
}

///|
/// A tool `t` of three commands: `feed` streams, `export` answers a
/// program, `make` answers a person unless `--json` is given.
fn answering() -> @help.Help[Made] {
  let made = (name : String, stream : Bool, json : Bool) => {
    Made(
      @help.CommandHelp::new(
        name,
        group="Run by the agent",
        text="Makes one.",
        stream~,
        json~,
      ),
    )
  }
  @help.Help::new("t", text="Does things.", commands=[
    made("feed", true, false),
    made("export", false, true),
    made("make", false, false),
  ])
}

///|
test "json: asked with `--json`, or of a command that answers a program anyway, refused or not" {
  for
    case in [
      (["make"], false),
      (["make", "--json"], true),
      (["feed"], true),
      (["export"], true),
      (["make", "--nosuch"], false),
      (["make", "--nosuch", "--json"], true),
      (["feed", "--nosuch"], true),
    ] {
    let (argv, json) = case
    assert_eq(answering().json(argv), json, msg=argv.join(" "))
  }
}

///|
test "`--json` names the commands that answer JSON without it" {
  let index = answering().index()
  assert_true(
    index.contains("These answer JSON with or without it: `feed`, `export`."),
    msg=index,
  )
}

///|
test "a `--json` declared by hand is a fault" {
  assert_eq(made_faults([@help.Arg::flag("json", help="JSON.")]), [
    "`--json` of `t` is declared by hand: it is the help library's shared flag, so remove the declaration and read it with `Help::json`",
  ])
}

///|
test "words: a text's empty line stays empty under its key" {
  assert_eq(@help.words({ "log": "one\n\ntwo" }), "log:\n  one\n\n  two")
}
