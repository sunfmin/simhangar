///|
/// `value` written as JSON, then read back.
fn[T : ToJson + @json.FromJson] round_trip(value : T) -> T raise {
  @json.from_json(@json.parse(ToJson::to_json(value).stringify()))
}

///|
test "a request is its command under `command`" {
  let doctor = @core.Request::Doctor
  assert_eq(ToJson::to_json(doctor).stringify(), "{\"command\":\"doctor\"}")
  assert_eq(round_trip(doctor), doctor)
}

///|
test "an answer is its fields alone, and reads back" {
  let found = @core.Answer::Doctor(findings=[{ finding: "f", fix: "x", }])
  assert_eq(
    ToJson::to_json(found).stringify(),
    "{\"findings\":[{\"finding\":\"f\",\"fix\":\"x\"}]}",
  )
  assert_eq(round_trip(found), found)
  let refused = @core.Answer::usage("no command `x`")
  assert_eq(
    ToJson::to_json(refused).stringify(),
    "{\"error\":\"no command `x`\",\"faults\":[{\"code\":\"usage\",\"message\":\"no command `x`\",\"fix\":\"run `simhangar --help`, then the command with what it takes\"}]}",
  )
  assert_eq(round_trip(refused), refused)
}

///|
test "a refusal exits with its code, an answer 0" {
  assert_eq(@core.Answer::usage("x").exit_code().get(), 2)
  assert_eq(@core.Answer::Doctor(findings=[]).exit_code().get(), 0)
}

///|
/// A variant with an optional field, its JSON written as `Request` and
/// `Answer` write theirs: by `@help.nullable` and
/// `@core.optional_from`.
#derive(Eq, Debug)
enum Shape {
  Add(text~ : String, id~ : Int32?)
}

///|
impl ToJson for Shape with fn to_json(self) {
  match self {
    Add(text~, id~) =>
      { "text": ToJson::to_json(text), "id": @help.nullable(id) }
  }
}

///|
impl @json.FromJson for Shape with fn from_json(json, path) {
  guard json is Object(object) && object.get("text") is Some(String(text)) else {
    raise path.error("an add is `{\"text\", \"id\"}`")
  }
  Add(text~, id=@core.optional_from(object.get("id"), path))
}

///|
test "an optional field is its value or null, never MoonBit's array" {
  let set = Shape::Add(text="t", id=Some(4))
  assert_eq(ToJson::to_json(set).stringify(), "{\"text\":\"t\",\"id\":4}")
  assert_eq(round_trip(set), set)
  let unset = Shape::Add(text="t", id=None)
  assert_eq(ToJson::to_json(unset).stringify(), "{\"text\":\"t\",\"id\":null}")
  assert_eq(round_trip(unset), unset)
}

///|
test "each command's answer is its fields, and reads back as that answer" {
  let leased = @core.Answer::Leased(
    udid="U",
    name="n",
    device_type="t",
    runtime="r",
    from=WasReset,
    needs=[{ feature: "photos", off: ["p"], }, { feature: "push", off: [], }],
    turned_on=["s"],
    untrimmed=["u"],
    pasteboard_left=true,
    ms=7,
  )
  assert_eq(
    ToJson::to_json(leased).stringify(),
    "{\"udid\":\"U\",\"name\":\"n\",\"device_type\":\"t\",\"runtime\":\"r\",\"from\":\"reset\",\"needs\":[{\"feature\":\"photos\",\"on\":false,\"off\":[\"p\"]},{\"feature\":\"push\",\"on\":true,\"off\":[]}],\"turned_on\":[\"s\"],\"untrimmed\":[\"u\"],\"pasteboard_left\":true,\"ms\":7}",
  )
  assert_eq(round_trip(leased), leased)
  let released = @core.Answer::Released(
    released="U",
    uninstalled=["a"],
    kept=["k"],
    turned_off=["s"],
    ms=3,
  )
  assert_eq(
    ToJson::to_json(released).stringify(),
    "{\"released\":\"U\",\"uninstalled\":[\"a\"],\"kept\":[\"k\"],\"turned_off\":[\"s\"],\"ms\":3}",
  )
  assert_eq(round_trip(released), released)
  let reaped = @core.Answer::Reaped(shut_down=["a"], deleted=["b"])
  assert_eq(
    ToJson::to_json(reaped).stringify(),
    "{\"shut_down\":[\"a\"],\"deleted\":[\"b\"]}",
  )
  assert_eq(round_trip(reaped), reaped)
}

///|
test "a limit answers whether it changed and its undo only when it was set" {
  let read = @core.Answer::Limited(limit=4, changed=None, undo=None)
  assert_eq(ToJson::to_json(read).stringify(), "{\"limit\":4}")
  assert_eq(round_trip(read), read)
  let set = @core.Answer::Limited(
    limit=2,
    changed=Some(true),
    undo=Some("simhangar limit 4"),
  )
  assert_eq(
    ToJson::to_json(set).stringify(),
    "{\"limit\":2,\"changed\":true,\"undo\":[\"simhangar limit 4\"]}",
  )
  assert_eq(round_trip(set), set)
}

///|
test "each refusal exits with its own code; a refusal naming no fault with 1" {
  let codes = @core.Refusal::all().map(code => {
    @core.Answer::refuse(code, "m", "f").exit_code().get()
  })
  assert_eq(codes, [2, 3, 4, 5, 6, 7, 8, 9])
  assert_eq(@core.Answer::Refused(error="e", faults=[]).exit_code().get(), 1)
}

///|
/// The request `text` holds, or why it is refused.
fn request_of(text : String) -> Result[@core.Request, String] {
  let read : @core.Request = @json.from_json(@json.parse(text)) catch {
    @json.JsonDecodeError((_, why)) => return Err(why)
    e => return Err("\{e}")
  }
  Ok(read)
}

///|
test "a request's optional field is None when null or left out, its value when given" {
  assert_eq(
    request_of("{\"command\":\"limit\",\"count\":null}"),
    Ok(Limit(count=None, dry_run=false)),
  )
  assert_eq(
    request_of("{\"command\":\"limit\"}"),
    Ok(Limit(count=None, dry_run=false)),
  )
  assert_eq(
    request_of("{\"command\":\"limit\",\"count\":3,\"dry_run\":true}"),
    Ok(Limit(count=Some(3), dry_run=true)),
  )
}

///|
test "a request naming no such command, or a verb it lacks, is refused naming it" {
  assert_eq(request_of("{\"command\":\"nosuch\"}"), Err("no command `nosuch`"))
  assert_eq(
    request_of("{\"command\":\"status\",\"verb\":\"all\"}"),
    Err("no command `status all`"),
  )
}

///|
test "a request whose verb is no string, or that lacks a field it needs, is refused" {
  assert_eq(
    request_of("{\"command\":\"status\",\"verb\":1}"),
    Err("a request's `verb` is a string"),
  )
  assert_eq(
    request_of("{\"command\":\"release\",\"keep_app\":[]}"),
    Err("the request names no `udid`"),
  )
  assert_eq(
    request_of("{\"command\":\"release\",\"udid\":\"U\",\"keep_app\":[]}"),
    Ok(Release(udid="U", keep_app=[], idle=600)),
  )
}

///|
test "a request's JSON names each field as its option does, and reads back" {
  let lease = @core.Request::Lease(
    device="iPad",
    runtime=Some("26.1"),
    needs=["push"],
    holder=None,
    boot_within=90,
  )
  assert_eq(ToJson::to_json(lease), {
    "command": "lease",
    "device": "iPad",
    "runtime": "26.1",
    "needs": ["push"],
    "holder": null,
    "boot_within": 90,
  })
  assert_eq(round_trip(lease), lease)
  let release = @core.Request::Release(udid="U", keep_app=["a"], idle=5)
  assert_eq(ToJson::to_json(release), {
    "command": "release",
    "udid": "U",
    "keep_app": ["a"],
    "idle": 5,
  })
  assert_eq(round_trip(release), release)
  let limit = @core.Request::Limit(count=Some(3), dry_run=true)
  assert_eq(ToJson::to_json(limit), {
    "command": "limit",
    "count": 3,
    "dry_run": true,
  })
  assert_eq(round_trip(limit), limit)
}

///|
test "how a lease was had is one word, read back; another word is refused" {
  let words : Array[(@core.Origin, String)] = [
    (WasIdle, "idle"),
    (WasReset, "reset"),
    (WasOff, "off"),
    (Created, "new"),
  ]
  for pair in words {
    let (origin, word) = pair
    assert_eq(ToJson::to_json(origin), Json::string(word))
    assert_eq(round_trip(origin), origin)
  }
  let read : Result[@core.Origin, String] = Ok(@json.from_json("borrowed")) catch {
    @json.JsonDecodeError((_, why)) => Err(why)
  }
  assert_eq(read, Err("`from` is `idle`, `reset`, `off` or `new`"))
}
