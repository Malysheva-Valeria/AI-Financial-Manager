# App Store Connect — App Privacy Questionnaire Answers

Reference for filling out **App Store Connect → App Privacy** when submitting AI Financial Manager. Based on the actual data flows implemented in the backend as of 2026-10-21 (see [PRIVACY_POLICY.md](./PRIVACY_POLICY.md) for the user-facing version). Re-check this if the backend's data handling changes before submission.

Apple's questionnaire asks, per data type: is it collected, is it linked to the user's identity, and is it used to track the user across apps/websites. **Nothing in this app is used for tracking** (no ad networks, no cross-app identifiers), so every row below answers "Used for Tracking: No".

## Data Types Collected

| Apple category | Specific data | Linked to identity? | Purpose(s) |
|---|---|---|---|
| Contact Info → Email Address | Login email | Yes | App Functionality |
| Financial Info → Other Financial Info | Transaction amount, category, description, date; budget/income figures | Yes | App Functionality |
| Financial Info → Other Financial Info | Monobank API token (encrypted at rest) | Yes | App Functionality |
| Financial Info → Other Financial Info | Obligations (name, amount), savings goals (name, target, deadline, saved), payment method (card/cash/ATM withdrawal) | Yes | App Functionality |
| User Content → Other User Content | AI Advisor questions/answers | Yes | App Functionality |
| Identifiers → Device ID | APNs push token + UI language, only if the user allows notifications | Yes | App Functionality (push notifications) |
| Identifiers → User ID | Internal account ID | Yes | App Functionality |

## Data Types Collected — Conditionally (declare only if enabled at submission time)

| Apple category | Specific data | Linked to identity? | Purpose(s) | Condition |
|---|---|---|---|---|
| Diagnostics → Crash Data / Performance Data | Error messages, stack traces | No (not tied to email/account in Sentry) | App Functionality | Only if operator sets `SENTRY_DSN` in production |

## Data Types NOT Collected

Explicitly answer "No" for all of these in the questionnaire — none of the following exist anywhere in the codebase:

- Location (precise or coarse)
- Contacts
- Photos or videos
- Browsing history
- Search history
- Health & Fitness
- Purchases (App Store purchase history — this app has no IAP)
- Physical address, phone number, name
- Biometric identifiers (Face ID/Touch ID is local-only via `LAContext`; the app never receives or stores biometric data — see `BiometricAuthManager.swift`)
- Advertising Data
- Any cross-app/cross-site tracking identifier (IDFA is not used)

## Third Parties Data Is Shared With

Declare these as data recipients where App Store Connect asks "third parties who receive this data":

1. **Monobank** — receives the user's API token; this is the user's own bank, acting as the data source, not a service provider we're sending data to for our own purposes.
2. **Google (Gemini API)** — receives transaction description/amount, advisor messages, and a plan summary (income, obligation/goal names and amounts, spending averages, largest expense descriptions), for AI processing. Declare as a service provider (data processed on our behalf, not used by Google for its own purposes per the API's terms).
3. **Apple (APNs)** — push token and notification text, only to deliver notifications the user opted into (Apple's own service; confirm in App Store Connect whether a push token needs declaring — declaring it as Device ID is the conservative choice).
4. **Sentry** — only if `SENTRY_DSN` is configured; receives error diagnostics only.

## Notes for Whoever Fills Out the Form

- If Monobank auto-sync is a feature you plan to keep for launch, "Financial Info" must be declared even for users who only ever use Manual mode, because the *app* is capable of collecting it — Apple's questionnaire is about the app's capabilities, not a specific user's choices.
- If Sentry is left disabled for the initial submission (matches the "everything must be free right now" constraint noted in this project), the Diagnostics row can be omitted entirely and added later if Sentry is turned on.
- The Home Screen widget only reads a snapshot stored locally in an App Group on the device; it adds no new collection.
- Re-verify this table before every submission that changes what data is collected — this file only reflects the code as of 2026-09-08.
