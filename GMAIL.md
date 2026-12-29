# Connect Gmail to Jarvis

Gmail is optional. The release is in **Google OAuth testing**. Only accounts on the project's test list can connect. Installing an APK does not add an account to that list.

## Link your account

1. Install the signed [Jarvis APK](https://github.com/projecthellhound/JARVIS-Mobile/releases/latest/download/jarvis.apk) on a phone with Google Play services. Configure your chat provider first.
2. Open **Settings → Gmail → Link Gmail** and select your test account.
3. Review the Google consent screen. Proceed only if you recognize the app and agree to read-only Gmail access.
4. Ask “Summarize my unread email.” Review the in-app confirmation before sharing previews.

Jarvis reads up to five recent or unread inbox previews on request. It sends sender, subject and snippet to the model you configured. With speech enabled, the selected voice provider receives the summary. Jarvis does not send mail, change read status, or download attachments.

To disconnect, choose **Settings → Gmail → Manage Google access** and remove Jarvis. Reauthorize if your grant expires. If Google blocks sign-in, check that the selected account is a test user and the APK has the registered signature.

## Configure your own build

1. Create a [Google Cloud project](https://console.cloud.google.com/projectcreate) and enable the [Gmail API](https://console.cloud.google.com/apis/library/gmail.googleapis.com).
2. In Google Auth Platform, set the app name and support contact. Set the audience to Testing and add the accounts you control under Test users.
3. Under Data Access, declare only `https://www.googleapis.com/auth/gmail.readonly`.
4. Create an [Android OAuth client](https://developer.android.com/identity/authorization) with your application ID and signing certificate SHA-1. Obtain it using `apksigner verify --print-certs app-release.apk`. Register each signing identity separately. Never share your keystore or tokens.
5. Test the signed build. Review [Google's restricted scope requirements](https://developers.google.com/workspace/gmail/api/auth/scopes) before offering public Gmail access.

## Optional job application alerts

Open **Settings → Reminders → Job application updates**. Review the background check and speech choices, then enable checks. You can stop them from the same screen.

With your approval, Android periodically asks Gmail for new inbox message IDs matching English subject phrases such as “application update”, “interview” or “job offer”. The search starts when enabled. Android schedules checks roughly every four hours when a connection is available. Battery restrictions, network conditions or expired sign-in can delay checks. A possible match triggers a generic notice. The watch does not classify whether you passed, forward email contents, or mark mail read. It can miss matches and include unrelated mail.

[Back to Jarvis](README.md)
