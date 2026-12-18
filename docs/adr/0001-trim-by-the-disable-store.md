# 0001: Trim by launchd's disable store, each service labelled with what it serves

A simulator of the pool runs with 204 system services disabled: tide-xcode's list of services nothing it tests or draws needs, with the few it keeps on for a reason (`kept` in `trim/trim.mbt`). Each service is labelled with the feature it serves, by simslim's names (`trim/services.mbt`); a service no simslim feature or category holds is labelled by a name of simhangar's own (`simhangar help needs` lists them all).

## How it is trimmed

Before a simulator's first boot of the pool, simhangar writes its disable store, `com.apple.CoreSimulator.SimDevice.<udid>/disabled.plist` under `/private/var/tmp`, with every trimmed service disabled, as simslim's disabled_store.go does. launchd_sim reads it as it boots, so the simulator never starts them: no reboot, no first boot untrimmed. A trimmed service found running after a boot is turned off live (`launchctl disable`, then `bootout`) and named in the lease's `untrimmed`.

## What a lease needs is named at the lease

`simhangar lease --needs <feature>` turns the feature's services on live (`launchctl enable`, then `bootstrap` from the runtime's plist), and checks them as simslim's `doctor` does: a feature is on when none of its services is disabled. A need still off refuses the lease (`needs_off`). The release turns every service of the trim off again, so the next lease starts trimmed.

`photos` is on only once the photo library takes an import: the first import asked of a started `assetsd` fails (PHPhotosErrorDomain 3301, launchd_sim's code 133) as it opens the library, and the next waits while the library migrates. So the lease starts it (`launchctl kickstart`) and asks `simctl addmedia` for a missing file until the answer is the missing file (3302), not 3301, and answers, or refuses `needs_off`; no `launchctl print` field tells the two apart. Measured on iOS 27.3: 7 to 17 s a lease.

simslim's `auto`, a library injected into each daemon to start a service when an app asks, is not taken: it held the most memory of all the ways measured, and a test that names what it needs fails at the lease, not later in a silent service.

## Why

The trimmed simulators draw the same captures as stock ones, with a tenth of their footprint and their log. Measurements: ADR 0003.
