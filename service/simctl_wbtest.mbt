///|
async test "a wait goes on while there is time, and ends at its bound" {
  let mut asked = 0
  until("not yet", 30, () => {
    asked += 1
    asked == 3
  })
  assert_eq(asked, 3)
  // Its bound passed, it raises; one that never ends is stopped here.
  let said = @async.with_timeout_opt(5000, () => {
    try {
      until("too late", 0, () => false)
      "ready"
    } catch {
      Failed(why) => why
      error => raise error
    }
  })
  assert_eq(said, Some("too late"))
}
