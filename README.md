# Retrogram for iPhone (offline test build)

This builds a real iPhone app (`Retrogram.ipa`) that runs Retrogram **fully offline in demo mode**:
no Supabase, no internet. Posts, likes, comments and follows are saved on the phone only.
Log in with `sunny.days@demo.local` / `demo`, or sign up with any made-up email.

You don't need a Mac. GitHub builds the app on one of its Macs for free.

## 1. Build the .ipa on GitHub (about 5 minutes)

1. On github.com (signed in as **retrogramapp**), click **+ → New repository**.
   Name it `retrogram-ios`, set it to **Public** (free Mac build time), and click **Create repository**.
2. Click **uploading an existing file**. Unzip `Retrogram-iOS.zip` on your computer, open the
   `retrogram-ios` folder, select **everything inside it** (including the `.github` folder) and drag it in.
   Click **Commit changes**.
3. Open the repository's **Actions** tab. The **Build Retrogram IPA** job starts by itself
   (if not, choose it and click **Run workflow**). It takes 2–4 minutes.
4. When it shows a green check, open it. Under **Artifacts**, download **Retrogram-ipa**.
   Unzip it to get **Retrogram.ipa**.

## 2. Put it on your iPhone with Sideloadly (Windows)

1. Install **Sideloadly** from sideloadly.io, and follow its setup notes for Windows
   (it needs Apple's iTunes / Apple Devices drivers so it can see your phone).
2. Plug your iPhone into the laptop with a cable, unlock it, and tap **Trust** if asked.
3. Open Sideloadly, drag **Retrogram.ipa** into it, type your Apple ID in Sideloadly's box,
   and click **Start**. Enter your Apple ID password and any code **in Sideloadly only**.
4. On the iPhone, turn on **Settings → Privacy & Security → Developer Mode** (the phone restarts).
5. Then go to **Settings → General → VPN & Device Management**, tap your Apple ID, and tap **Trust**.
6. Open Retrogram from your home screen.

## Good to know

- With a free Apple ID, sideloaded apps **stop opening after 7 days**. Re-run Sideloadly with the
  same .ipa to refresh it (your demo posts stay).
- A free Apple ID can have up to 3 sideloaded apps on the phone at once.
- To change the app: edit files in `web/` (the app itself) or `ios/` (the iPhone shell),
  commit, and a new .ipa is built automatically.

## What's inside

- `web/`: the Retrogram app, set to offline demo mode.
- `ios/App.swift`: the small iPhone shell that shows the app full screen and serves its files.
- `ios/Info.plist`: the app's name, icon, and photo-library permission text.
- `ios/icons/`: the home-screen icon.
- `.github/workflows/build-ipa.yml`: the script GitHub's Mac runs to build the .ipa.
