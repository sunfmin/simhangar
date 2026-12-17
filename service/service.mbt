// tide-cli skeleton 35, be0bc87f1062664b: tide-cli upgrade rewrites this file while the hash matches the rest of it; delete this line to keep your edits.

///|
/// Answers every command: the one function the binary carries a `Request` to.
/// It reads nothing yet, so it is not `async`; it becomes so with the first
/// command that reads the world, and its callers stay as they are.
pub fn handle(request : @core.Request) -> @core.Answer {
  match request {
    Doctor => Doctor(findings=[])
  }
}
