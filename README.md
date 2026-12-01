# Wrist Alarm

Wrist Alarm manages the haptic alarm on a WHOOP 5.0 or MG strap. WhoopBLE
programs and reads the strap’s next wake time, clears it, stops an active
vibration, and reports live alarm and tap events when the event channel
is available. [WhoopBLE](https://github.com/Asherlc/whoop-ble-swift)

## Run

Open `WristAlarm.local.xcworkspace` in this checkout and select the
`WristAlarm` scheme. The workspace uses the local WhoopBLE build from
[Dofek PR #3568](https://github.com/Asherlc/dofek/pull/3568). Once the
alarm-enabled package is released, `WristAlarm.xcodeproj` can resolve it
directly.

The app targets iOS 17 or later. Select your signing team to run on a
physical iPhone. Pair the strap in the WHOOP app first, then connect in
Wrist Alarm and grant Bluetooth access. The simulator can run the
interface. Testing the haptic alarm requires a physical strap.

## Repeat days and skipping a wake

Sign in to Dofek with the account that has your WHOOP connected.
**Edit schedule** sets the fixed wake time and repeat days. **Sync strap**
programs the next wake time when the strap and Dofek differ. The next
alarm card shows the time the strap reported back.

**Skip today** or **Skip next** targets the matching upcoming wake. Dofek
applies a temporary override and Wrist Alarm programs the following wake
on the strap at the scheduled time.
If Bluetooth drops after Dofek accepts the skip, reconnect and tap
**Sync strap**. The phone must be able to reach the strap to load later
occurrences. This flow depends on the Dofek alarm API being deployed.
[WHOOP alarm protocol notes](https://github.com/Asherlc/dofek/blob/5c00ca2c6f3f9ca2e68ed8596666548416a37bd3/docs/whoop-ble-protocol.md#haptic-alarms)
