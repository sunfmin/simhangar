// Logs the text it is given, for scripts/log.sh, as XCTest logs each text it
// types: in the simulator's log, public.
import os

let log = Logger(subsystem: "com.example.typist", category: "Default")
let text = CommandLine.arguments[1]
log.log("Typing '\(text, privacy: .public)'")
log.error("Typing '\(text, privacy: .public)'")
