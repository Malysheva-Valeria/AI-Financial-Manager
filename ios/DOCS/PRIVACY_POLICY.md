# Privacy Policy — AI Financial Manager

**Effective date:** [FILL IN BEFORE PUBLISHING]
**Last updated:** 2026-09-08

This Privacy Policy explains what information AI Financial Manager ("the app", "we") collects, how it is used, and who it is shared with. It is based directly on the app's and backend's current implementation — not a generic template — so it should be kept in sync if the data collected ever changes.

> **Before submitting to the App Store:** this document must be hosted at a publicly reachable URL (e.g. your own website, or a static page on GitHub Pages) — App Store Connect requires a live Privacy Policy URL. This file is not published anywhere by itself.

## 1. Information We Collect

### Account information
- **Email address** — used as your login identifier.
- **Password** — stored only as a bcrypt hash; we never store or can recover your plaintext password.

### Financial information
- **Transactions** you add manually or that sync automatically from Monobank: amount, currency, category (needs/wants/savings), a free-text description you write (which may include merchant names), transaction date, and whether it's income or an expense.
- **Budget data**: your stated monthly income and the 50/30/20 allocation calculated from it.
- We do **not** store your bank account number or a running account balance — only the individual transaction amounts you add or that Monobank reports.

### Monobank integration (optional)
If you enable automatic tracking, you provide a Monobank API token. It is encrypted at rest (AES via Fernet) before being stored, and is only ever used server-side to call Monobank's own API on your behalf. Monobank then reports your transactions to us via webhook, and we store them as described above.

### AI Advisor
When you ask the AI Advisor a question, or when a transaction is auto-categorized, we send the following to Google's Gemini API:
- For categorization: the transaction's description and amount.
- For advice: your question, plus aggregated numbers (e.g. safe-to-spend today, remaining budget) — never your raw transaction list, email, or name.

Gemini responses are cached temporarily (up to 30 days) to avoid redundant requests.

### Biometric authentication (optional)
If you enable Face ID / Touch ID app-lock, biometric verification happens entirely on your device via Apple's LocalAuthentication framework. We never receive, see, or store any biometric data — only a yes/no "unlocked" result stays on your device.

### Diagnostic data (optional, currently inactive)
The backend can optionally report crashes/errors to Sentry if a Sentry DSN is configured by the operator. As shipped, no DSN is configured, so no diagnostic data is sent anywhere. If this is enabled in the future, it would include error messages/stack traces, not your financial data.

## 2. What We Do Not Collect

- No advertising identifiers, no analytics SDKs, no cross-app or cross-site tracking.
- No name, phone number, or physical address.
- No location data.
- No contacts, photos, or camera access.

## 3. How We Use Your Information

- To operate your account (authentication, showing your transactions and budget).
- To categorize transactions and answer your questions via the AI Advisor.
- To sync transactions automatically if you connect Monobank.

We do not sell your data, and we do not use it for advertising.

## 4. Who We Share Data With

| Recipient | What they receive | Why |
|---|---|---|
| Monobank | Your API token (to call their API on your behalf) | To fetch your transactions, if you enable auto-sync |
| Google (Gemini API) | Transaction description/amount, your advisor questions, aggregated budget numbers | To categorize transactions and generate financial advice |
| Sentry (if enabled by the operator) | Error/crash diagnostics only | To fix bugs |

We do not share data with advertisers or data brokers.

## 5. Data Retention and Deletion

- Deleting a transaction removes it from your transaction list immediately.
- You can permanently delete your account at any time from **Settings → Delete Account**. This immediately and permanently removes your account, all your transactions, and all your budgets from our database. This action cannot be undone.

## 6. Security

- Passwords are hashed with bcrypt; they are never stored in plaintext.
- Your Monobank token is encrypted at rest.
- All API traffic is encrypted in transit (HTTPS).

## 7. Children's Privacy

This app is not directed at children under 13, and we do not knowingly collect data from children under 13.

## 8. Changes to This Policy

If what we collect changes, this document will be updated and the "Last updated" date above will change accordingly.

## 9. Contact

[FILL IN: a contact email for privacy questions]
