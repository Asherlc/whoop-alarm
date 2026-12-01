# Wrist Alarm

Wrist Alarm manages the haptic alarm on a WHOOP 5.0 or MG strap. WhoopBLE
programs and reads the strap’s next wake time, clears it, stops an active
vibration, and reports live alarm and tap events when the event channel
is available. [WhoopBLE](https://github.com/Asherlc/whoop-ble-swift)

## Run

Open `WristAlarm.xcodeproj` and select the `WristAlarm` scheme. Xcode
resolves the alarm-enabled WhoopBLE package from GitHub.

The app targets iOS 17 or later. Select your signing team to run on a
physical iPhone. Pair the strap in the WHOOP app first, then connect in
Wrist Alarm and grant Bluetooth access. The simulator can run the
interface. Testing the haptic alarm requires a physical strap.

## Support

For help with Wrist Alarm, email [Asher Cohen](mailto:asherlc@asherlc.com).
Read the [Wrist Alarm privacy policy](PRIVACY.md) for information about app data.

## App Store releases

Pull requests run an unsigned Release build. Pushes to `main` archive and
sign the app, verify the Bluetooth configuration in the IPA, and upload the
next build number to App Store Connect. Once processing finishes, the latest
commit on `main` attaches its build to the matching editable version,
validates the listing, and submits for automatic release after Apple approves it.

Create or prepare the matching iOS version in App Store Connect before
releasing. The version comes from the Xcode target's `MARKETING_VERSION`.
When that version is already in review or available on the store, the workflow
still uploads the new build. Increment the marketing version and prepare its
listing to submit the next update. If listing validation fails, fill in the
reported fields in App Store Connect and rerun the release.

The workflow uses the `app-store-connect` GitHub environment, restricted to
`main`. Its secrets are `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_PRIVATE_KEY`
for App Store Connect, plus `APPSTORE_CERTIFICATES_FILE_BASE64`,
`APPSTORE_CERTIFICATES_PASSWORD`, and `APPSTORE_PROVISIONING_PROFILE_BASE64`
for signing. The certificate and profile must match the Wrist Alarm bundle
identifier and Apple Developer team.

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
