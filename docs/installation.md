# Keep permissions across updates

The quick install uses ad hoc signing. macOS identifies each ad hoc build separately, so it may ask for Accessibility or Screen Recording access again after an update. To reuse the same signing identity, configure it once.

## Save a signing identity

Use an **Apple Development** certificate from **Xcode → Settings → Accounts → Manage Certificates**, or a **Developer ID Application** identity if you already have one.

For local builds you can also create your own identity in Keychain Access: choose **Certificate Assistant → Create a Certificate**, select **Self Signed Root** and **Code Signing**, and save it in the **login** keychain. If `security find-identity -p codesigning` reports `CSSMERR_TP_NOT_TRUSTED` for the certificate you just created, open that certificate and set its **Code Signing** trust setting to **Always Trust**. Leave its other trust settings unchanged.

List your valid identities and copy the 40-character fingerprint of the one you want to use:

```sh
security find-identity -v -p codesigning
./build.sh --set-signing-identity YOUR_FINGERPRINT
```

Quit FloatTranslator and run `./build.sh` without the ad hoc override. Regrant permissions once after switching identities. To update later, quit the app, run `git pull` and `./build.sh`, then reopen FloatTranslator.

## If access is on but still shows as needed

Quit FloatTranslator. In the affected privacy pane in System Settings, remove FloatTranslator's old entry. Then open `/Applications/FloatTranslator.app` and grant access to the installed copy. You can also clear only FloatTranslator's old entry in Terminal by running the command for the affected permission:

```sh
tccutil reset ScreenCapture com.floattranslator.app
tccutil reset Accessibility com.floattranslator.app
```
