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

///|
pub impl ToJson for Origin with fn to_json(self) {
  Json::string(
    match self {
      WasIdle => "idle"
      WasReset => "reset"
      WasOff => "off"
      Created => "new"
    },
  )
}

///|
pub impl @json.FromJson for Origin with fn from_json(json, path) {
  match json {
    String("idle") => WasIdle
    String("reset") => WasReset
    String("off") => WasOff
    String("new") => Created
    _ => raise path.error("`from` is `idle`, `reset`, `off` or `new`")
  }
}

///|
/// A need is on when none of its services is still off.
pub impl ToJson for Need with fn to_json(self) {
  {
    "feature": ToJson::to_json(self.feature),
    "on": ToJson::to_json(self.off.length() == 0),
    "off": ToJson::to_json(self.off),
  }
}

///|
pub impl @json.FromJson for Need with fn from_json(json, path) {
  guard json is Object(object) &&
    object.get("feature") is Some(String(feature)) &&
    object.get("off") is Some(off) else {
    raise path.error("a need is `{\"feature\", \"on\", \"off\"}`")
  }
  { feature, off: @json.from_json(off, path~), }
}

///|
/// An answer prints its fields alone, with no tag naming it.
pub impl ToJson for Answer with fn to_json(self) {
  match self {
    Leased(
      udid~,
      name~,
      device_type~,
      runtime~,
      from~,
      needs~,
      turned_on~,
      untrimmed~,
      pasteboard_left~,
      ms~,
    ) =>
      {
        "udid": ToJson::to_json(udid),
        "name": ToJson::to_json(name),
        "device_type": ToJson::to_json(device_type),
        "runtime": ToJson::to_json(runtime),
        "from": ToJson::to_json(from),
        "needs": ToJson::to_json(needs),
        "turned_on": ToJson::to_json(turned_on),
        "untrimmed": ToJson::to_json(untrimmed),
        "pasteboard_left": ToJson::to_json(pasteboard_left),
        "ms": ToJson::to_json(ms),
      }
    Released(released~, uninstalled~, kept~, turned_off~, ms~) =>
      {
        "released": ToJson::to_json(released),
        "uninstalled": ToJson::to_json(uninstalled),
        "kept": ToJson::to_json(kept),
        "turned_off": ToJson::to_json(turned_off),
        "ms": ToJson::to_json(ms),
      }
    Status(pool) => ToJson::to_json(pool)
    Limited(limit~, changed~, undo~) => {
      let object : Map[String, Json] = { "limit": ToJson::to_json(limit) }
      if changed is Some(changed) {
        object["changed"] = ToJson::to_json(changed)
      }
      if undo is Some(undo) {
        object["undo"] = ToJson::to_json([undo])
      }
      Json::object(object)
    }
    Reaped(shut_down~, deleted~) =>
      {
        "shut_down": ToJson::to_json(shut_down),
        "deleted": ToJson::to_json(deleted),
      }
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
  let text = fn(key) raise @json.JsonDecodeError {
    guard object.get(key) is Some(String(text)) else {
      raise path.error("`\{key}` is text")
    }
    text
  }
  if object.get("udid") is Some(_) && object.get("from") is Some(from) {
    Leased(
      udid=text("udid"),
      name=text("name"),
      device_type=text("device_type"),
      runtime=text("runtime"),
      from=@json.from_json(from, path~),
      needs=@json.from_json(object.get("needs").unwrap_or([]), path~),
      turned_on=@json.from_json(object.get("turned_on").unwrap_or([]), path~),
      untrimmed=@json.from_json(object.get("untrimmed").unwrap_or([]), path~),
      pasteboard_left=object.get("pasteboard_left") is Some(True),
      ms=@json.from_json(object.get("ms").unwrap_or(0), path~),
    )
  } else if object.get("released") is Some(String(released)) {
    Released(
      released~,
      uninstalled=@json.from_json(
        object.get("uninstalled").unwrap_or([]),
        path~,
      ),
      kept=@json.from_json(object.get("kept").unwrap_or([]), path~),
      turned_off=@json.from_json(object.get("turned_off").unwrap_or([]), path~),
      ms=@json.from_json(object.get("ms").unwrap_or(0), path~),
    )
  } else if object.get("devices") is Some(_) {
    Status(@json.from_json(json, path~))
  } else if object.get("limit") is Some(limit) {
    Limited(
      limit=@json.from_json(limit, path~),
      changed=optional_from(object.get("changed"), path),
      undo=match object.get("undo") {
        Some(Array([String(undo), ..])) => Some(undo)
        _ => None
      },
    )
  } else if object.get("shut_down") is Some(shut_down) {
    Reaped(
      shut_down=@json.from_json(shut_down, path~),
      deleted=@json.from_json(object.get("deleted").unwrap_or([]), path~),
    )
  } else if object.get("findings") is Some(findings) {
    Doctor(findings=@json.from_json(findings, path~))
  } else if object.get("error") is Some(String(error)) &&
    object.get("faults") is Some(faults) {
    Refused(error~, faults=@json.from_json(faults, path~))
  } else {
    raise path.error("no answer has these fields")
  }
}
