# TomoScan Flutter App

## User guide

### Getting started

On first launch the app shows the landing screen. Tap **Sign In** if you already have an account or **Create Account** to register. Registration requires a full name, a valid email, and a password with at least 8 characters, one uppercase letter, and one number.

If you want to try the scanner without an account, tap **Scan as guest**. This opens the app directly on the Scan tab. Guest scans are saved locally on the device under a "Guest" profile and are never synced to any account. The Profile tab shows "Guest mode · saved on this device" instead of an email address, and account-management actions are hidden. To leave guest mode, tap **Exit guest mode** on the Profile tab — this returns you to the landing screen.

### Navigation

The app has five tabs at the bottom:

- **Home** — a dashboard showing your name, quick scan shortcuts, and your three most recent scans.
- **Scan** — the main feature for classifying a tomato.
- **Statistics** — charts and summary numbers across 7, 30, or 90-day windows.
- **History** — full list of past scans.
- **Profile** — account info, sign-out, and (for admins) the admin panel.

### Scanning a tomato

1. Go to the **Scan** tab or use the camera/gallery shortcuts on the Home tab.
2. Tap **Camera** to take a photo or **Gallery** to pick one from your device.
3. Tap **Analyze tomato**. The app runs two AI models (Random Forest and Decision Tree) and shows the result in seconds.
4. The result shows the maturity stage (**Unripe**, **Ripe**, or **Overripe**), the confidence percentage, a probability breakdown for all three stages, and harvest guidance.
5. Results above 80% confidence are treated as reliable. Below that threshold the app shows a low-confidence warning — try a clearer photo in good lighting.
6. Scans are automatically saved to your history. If you were offline, a banner appears noting the result has not synced yet.
7. Tap **Scan another tomato** to start over or **View scan history** to go to the History tab.

### Model accuracy report

Every user can access a model accuracy report from the **Statistics** tab by tapping **Model accuracy & metrics**. Admins can also open it from the Admin panel under "Model evaluation".

The screen works by letting you attach a ground-truth label to each of your past scans — you pick the actual maturity stage for each one (Unripe, Ripe, or Overripe). The app then computes the following metrics against the model's predictions:

- **Accuracy** — percentage of scans where the model was correct overall.
- **Macro recall** — average recall across all three classes (how well the model finds each stage, averaged equally regardless of class frequency).
- **Macro F1** — harmonic mean of precision and recall, averaged across classes.
- **Per-class precision, recall, and F1** — broken down individually for Unripe, Ripe, and Overripe.

Labels are stored locally on your device. The more scans you label, the more reliable the numbers. Tapping a label chip a second time removes it so you can correct a mistake. The "Clear all labels" button (trash icon in the top bar) resets everything.

This feature is available to all users, not just admins.

---

The Statistics tab aggregates your scan history and shows the total tomatoes scanned, average confidence, and a maturity breakdown chart. Use the day-range filter (7 / 30 / 90 days) to narrow the view.

### Tomato maturity guide

Open the **Profile** tab and tap **Tomato maturity guide** for a reference on what each maturity stage looks like and what to do with the tomato at each stage.

### Offline behavior

Scan results made without a signed-in session are stored locally on the device using SharedPreferences. The next time you sign in with a network connection, local history is merged with your cloud history automatically (duplicates are deduplicated by scan ID). The app does not require a connection to classify a tomato — only syncing and admin operations need connectivity.

---

## Role-based access control (RBAC)

TomoScan has three access tiers: **guest**, **user**, and **admin**.

### How roles are assigned

Roles are stored as Firebase Authentication custom claims (`admin: true` in the ID token). The first admin must be bootstrapped manually using the `set-admin` script (see the Firebase setup section below). All subsequent users are created and promoted through the in-app admin panel, which calls backend Cloud Functions.

Self-registered users always receive the `user` role. Role changes take effect on the next ID token refresh — the affected user must sign out and sign back in.

Guests have no Firebase account. They access the app by tapping **Scan as guest** on the landing screen and are dropped directly into the Scan tab. Guest scans are saved only on the device and are never synced.

### What each role can do

| Capability | Guest | User | Admin |
|---|---|---|---|
| Scan tomatoes | ✓ | ✓ | ✓ |
| Scan history (device-local) | ✓ | ✓ | ✓ |
| View own statistics | — | ✓ | ✓ |
| Access tomato maturity guide | ✓ | ✓ | ✓ |
| Sync history to cloud | — | ✓ | ✓ |
| Sign out / exit guest mode | ✓ | ✓ | ✓ |
| View admin panel | — | — | ✓ |
| List all users | — | — | ✓ |
| Create new users (any role) | — | — | ✓ |
| Toggle a user's role | — | — | ✓ |
| Delete a user | — | — | ✓ |
| Read all users' scan records (DB rules) | — | — | ✓ ¹ |

¹ The Realtime Database rules grant admins read access to all scan records (bypassing the `user_id` filter), but the current in-app admin panel has no UI to browse other users' scans. The permission exists at the database layer only.

### Where access is enforced

Access is enforced at three independent layers so that bypassing the UI does not grant extra privileges:

1. **Firebase Authentication ID token** — the `admin` custom claim is set and verified server-side by Google's infrastructure.
2. **Realtime Database rules** (`database.rules.json`) — ordinary users can only read and write their own records (queried by `user_id`). Admins with the signed claim can read all scans.
3. **Cloud Functions** — each admin-only callable function (`adminListUsers`, `adminCreateUser`, `adminDeleteUser`, `adminSetUserRole`) independently verifies the `admin` claim before executing. A client that calls these functions without the claim receives `permission-denied`.

The admin panel in the UI is hidden from non-admin accounts, but this is a convenience only — the backend layers above enforce access regardless of what the UI shows.

---

The app uses Firebase Authentication, Firebase Realtime Database, and callable Cloud Functions. Its checked-in Android Firebase options point to project `tomoscan-3ce6e`.

## Firebase setup

1. In Firebase Console, open project `tomoscan-3ce6e` and enable **Authentication > Sign-in method > Email/Password**.
2. Confirm the Realtime Database exists in the `asia-southeast1` region. Its URL should be `https://tomoscan-3ce6e-default-rtdb.asia-southeast1.firebasedatabase.app`.
3. Confirm the registered Android app uses package name `co.tomatoscan_app`. If Firebase options change, regenerate them for the same project and platform.
4. Publish the rules from `database.rules.json` in **Realtime Database > Rules**. These rules require authentication, index scans by `user_id`, restrict ordinary users to their own scan records, and permit admins with a signed custom claim to read scans.
5. Run `flutter pub get`, then `flutter run`.

The app writes the legacy `prediction`, `confidence`, and `timestamp` fields alongside model-specific fields. If another app shares `/tomato_scans`, it must use the same Firebase project and authenticated Firebase UID to share history. Existing anonymous records need an explicit, trusted migration to the matching account UID; they are not automatically reassigned. The legacy confidence field is stored as a percentage.

Ordinary-user reads must query `tomato_scans` by `user_id` and the signed-in UID. Admin reads are granted by the signed custom claim. Do not replace these rules with public read access.

## Offline and authentication behavior

Firebase Auth keeps an existing signed-in account on the device, so a previously authenticated user can reopen the app without Wi-Fi. Firebase cannot securely verify a new email/password login or registration while offline. Offline scanning and device-local scan history remain available; sync and admin operations require connectivity. The app does not store account passwords locally or grant an authenticated account from offline mode.

## Role-based access control

Roles are enforced using Firebase Authentication custom claims. Admin-only callable functions perform user listing, creation, role changes, and deletion; the Realtime Database rules allow administrators to read scans while restricting ordinary users to their own records. Hiding the admin panel in the UI is only a convenience—the callable functions and database rules independently verify the signed admin claim.

To deploy the backend:

1. Confirm `firebase.json`, the Android Firebase options, and the Firebase CLI target the same project. The currently checked-in Android options use project `tomoscan-3ce6e`; do not deploy to a different project accidentally.
2. To use Firebase Auth and Realtime Database without deploying server code, deploy only the database rules from the project root with `firebase deploy --only database`. This does not deploy Cloud Functions.
3. The Functions code is optional until you need secure in-app user administration. Deploying it requires Cloud Functions to be enabled and a billing account (Blaze); charges depend on usage and the current Firebase/Google Cloud pricing. From `functions`, run `npm install` and `npm run build`, then from the project root deploy it separately with `firebase deploy --only functions`.
4. Create or identify the first admin in Firebase Authentication and copy its UID. Authenticate the Firebase Admin SDK using trusted Application Default Credentials, then from `functions` run `npm run set-admin -- <uid>`. This bootstrap script runs locally and does not deploy a function. Never ship a service-account key or admin credentials in the app.
5. Sign the admin out and back in (or refresh the ID token) for the new claim to appear. Admin-created users receive their `admin` or `user` claim from the deployed backend.

Do not run `firebase deploy` without a target if you want to avoid deploying Functions; use the explicit `--only database` or `--only functions` commands above.

Role changes affect newly issued ID tokens. Deleted Firebase Auth accounts will not have their existing scan records automatically removed.
