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

Pull requests run an unsigned Release build. Every push to `main` archives and
signs the app, verifies the Bluetooth configuration in the IPA, uploads the
next build number to App Store Connect, and distributes the processed build to
the Internal Testing TestFlight group.

Run the workflow manually on `main` to submit for App Store review (GitHub
Actions → *iOS CI and App Store release* → **Run workflow**, selecting the
`main` branch). A manual run does everything a push does and then attaches the
build to the matching editable version, validates the listing, and submits for
automatic release after Apple approves it. Use this once the listing and demo
video are ready.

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

**Repeat days** saves a wake time and selected weekdays on your iPhone.
**Skip next** skips one occurrence. Wrist Alarm programs one wake at a time
over Bluetooth and shows the time the strap confirmed. When a change needs
to sync, connect the strap and use **Sync strap** if prompted.

The strap can fire the armed wake on its own. Keep the phone within
Bluetooth range after a wake so Wrist Alarm can program the next one.
If the app or strap disconnects, reopen Wrist Alarm and reconnect to sync.
