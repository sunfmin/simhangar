// tide-cli skeleton 35, 9a6e4a6ecae9e195: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

// Generated from the manual by `SIMHANGAR_REQUEST=write moon test --target native -p simhangar/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `doctor`, as `--help` says.
  Doctor
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Doctor => @help.tagged("doctor", [])
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("doctor", None) => Doctor
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
