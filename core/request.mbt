// Generated from the manual by `SIMHANGAR_REQUEST=write moon test --target native -p simhangar/cmd/main`: never edit it by hand.

///|
/// A command, as data: what the binary parsed, one variant per command of
/// the manual, each field declared by an argument of the command.
#derive(Eq, Debug)
pub(all) enum Request {
  /// `lease`, as `--help` says.
  Lease(device~ : String, runtime~ : String?, needs~ : Array[String], holder~ : Int32?, boot_within~ : Int32)
  /// `release`, as `--help` says.
  Release(udid~ : String, keep_app~ : Array[String], idle~ : Int32)
  /// `status`, as `--help` says.
  Status
  /// `limit`, as `--help` says.
  Limit(count~ : Int32?, dry_run~ : Bool)
  /// `doctor`, as `--help` says.
  Doctor
  /// `reap`, as `--help` says.
  Reap(after~ : Int32)
}

///|
/// The request as JSON: its command under `command`, its verb under `verb`,
/// its fields beside them, an optional field `null` when `None`.
pub impl ToJson for Request with fn to_json(self) {
  match self {
    Lease(device~, runtime~, needs~, holder~, boot_within~) =>
      @help.tagged("lease", [("device", ToJson::to_json(device)), ("runtime", @help.nullable(runtime)), ("needs", ToJson::to_json(needs)), ("holder", @help.nullable(holder)), ("boot_within", ToJson::to_json(boot_within))])
    Release(udid~, keep_app~, idle~) =>
      @help.tagged("release", [("udid", ToJson::to_json(udid)), ("keep_app", ToJson::to_json(keep_app)), ("idle", ToJson::to_json(idle))])
    Status => @help.tagged("status", [])
    Limit(count~, dry_run~) =>
      @help.tagged("limit", [("count", @help.nullable(count)), ("dry_run", ToJson::to_json(dry_run))])
    Doctor => @help.tagged("doctor", [])
    Reap(after~) => @help.tagged("reap", [("after", ToJson::to_json(after))])
  }
}

///|
/// The request `json` holds, every key known: what [ToJson] writes, an
/// optional field or a flag also left out.
pub impl @json.FromJson for Request with fn from_json(json, path) {
  let fields = @help.Fields::new(json, path)
  let request : Request = match (fields.command(), fields.verb()) {
    ("lease", None) =>
      Lease(device=fields.or("device", "iPhone"), runtime=fields.optional("runtime"), needs=fields.need("needs"), holder=fields.optional("holder"), boot_within=fields.or("boot_within", 300))
    ("release", None) =>
      Release(udid=fields.need("udid"), keep_app=fields.need("keep_app"), idle=fields.or("idle", 600))
    ("status", None) => Status
    ("limit", None) =>
      Limit(count=fields.optional("count"), dry_run=fields.or("dry_run", false))
    ("doctor", None) => Doctor
    ("reap", None) => Reap(after=fields.or("after", 0))
    (command, verb) => raise fields.unknown(command, verb)
  }
  fields.end()
  request
}
