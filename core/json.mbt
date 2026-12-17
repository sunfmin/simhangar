// tide-cli skeleton 35, c2e1ad66369aef17: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
pub impl ToJson for Finding with fn to_json(self) {
  { "finding": ToJson::to_json(self.finding), "fix": ToJson::to_json(self.fix) }
}

///|
pub impl @json.FromJson for Finding with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("finding") is Some(String(finding)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a finding is `{\"finding\", \"fix\"}`")
  }
  { finding, fix, }
}

///|
pub impl ToJson for Refusal with fn to_json(self) {
  Json::string(@help.Table::code(self))
}

///|
pub impl @json.FromJson for Refusal with fn from_json(json, path) {
  guard json is String(code) else { raise path.error("a code is a string") }
  match
    Refusal::all().search_by(refusal => @help.Table::code(refusal) == code) {
    Some(i) => Refusal::all()[i]
    None => raise path.error("no refusal `\{code}`")
  }
}

///|
pub impl ToJson for Fault with fn to_json(self) {
  {
    "code": ToJson::to_json(self.code),
    "message": ToJson::to_json(self.message),
    "fix": ToJson::to_json(self.fix),
  }
}

///|
pub impl @json.FromJson for Fault with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("code") is Some(code) &&
    object.get("message") is Some(String(message)) &&
    object.get("fix") is Some(String(fix)) else {
    raise path.error("a fault is `{\"code\", \"message\", \"fix\"}`")
  }
  { code: @json.from_json(code, path~), message, fix, }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Doctor(findings~) => { "findings": ToJson::to_json(findings) }
    Refused(error~, faults~) =>
      { "error": ToJson::to_json(error), "faults": ToJson::to_json(faults) }
  }
}

///|
/// Reads the first variant whose fields fit.
pub impl @json.FromJson for Answer with fn from_json(json, path) {
  guard json is Object(object) else {
    raise path.error("an answer is an object")
  }
  if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else {
    raise path.error("no answer has these fields")
  }
}

///|
/// An optional field read back from `@help.nullable`: its value, or `None`
/// for `null` or no field at all. `json` is the object's field, as `get`
/// answers it.
pub fn[T : @json.FromJson] optional_from(
  json : Json?,
  path : @json.JsonPath,
) -> T? raise @json.JsonDecodeError {
  match json {
    None | Some(Null) => None
    Some(json) => Some(@json.from_json(json, path~))
  }
}
