# App Store Connect — listing, review notes, checklist

Draft copy for **AI Financial Manager** (EN + UK). Character limits are Apple's; the counts below were checked.
Replace every `[FILL IN]`. Facts in the copy match what the app does as of 2026-10-21 — re-read before each submission.

## Metadata

| Field | English (en-US) | Ukrainian (uk) |
|---|---|---|
| Name (≤30) | AI Financial Manager | AI Financial Manager |
| Subtitle (≤30) | Budget coach with AI | ШІ-радник для бюджету |
| Promotional text (≤170) | Tell the AI about rent, goals and cash. It plans your money, tells you what you can spend today and when you'll reach your goal. | Розкажіть ШІ про оренду, цілі та готівку. Він складе план, підкаже скільки можна витратити сьогодні і коли ви досягнете цілі. |
| Keywords (≤100, comma-separated, no spaces) | budget,savings,goals,expense,tracker,monobank,money,finance,cash,planner,coach | бюджет,заощадження,цілі,витрати,монобанк,гроші,фінанси,готівка,планувальник,радник |
| Primary category | Finance | Finance |
| Support URL | [FILL IN] | [FILL IN] |
| Privacy Policy URL | [FILL IN — host `PRIVACY_POLICY.md`] | same |
| Copyright | [FILL IN: © year name] | |

## Description — English

Stop guessing how much you can spend. AI Financial Manager works out your daily allowance from what you actually earn, owe and want to save for.

**Talk to your budget**
Tell the advisor "rent is 12,000, internet 300" or "I want 30,000 for a vacation by June" and it records them. Obligations are set aside first; goals get the monthly amount they need; whatever is left is yours to spend — and the app shows it as a daily number.

**Know when you'll get there**
For each goal you see a forecast based on how much you really save (from your own transactions), and whether that meets your deadline. Not realistic? The advisor says so and suggests a date.

**Should I buy it?**
Type a price and see instantly whether it fits your budget, and how it changes your daily limit.

**Works with Monobank and cash**
Connect Monobank to import transactions automatically (optional). Cash withdrawals are tracked as a cash wallet, and you can log cash purchases in a tap or just tell the advisor.

**Stay on track**
Statistics by month, a widget with today's allowance, and notifications when you're close to your monthly limit or hit a goal milestone (optional).

**Private by design**
Face ID lock, no ads, no tracking. Delete your account and all data in the app at any time.

*Financial information in the app is for budgeting only and is not financial advice.*

## Description — Українська

Досить гадати, скільки можна витратити. AI Financial Manager рахує ваш денний ліміт із того, що ви справді заробляєте, маєте сплатити і хочете накопичити.

**Говоріть зі своїм бюджетом**
Напишіть радникові «оренда 12 000, інтернет 300» або «хочу 30 000 на відпустку до червня» — і він усе запише. Спершу відкладаються обов'язкові платежі, цілі отримують потрібну щомісячну суму, а решта — ваша, і застосунок показує її як суму на день.

**Дізнайтеся, коли досягнете цілі**
Для кожної цілі є прогноз за вашим реальним темпом накопичень (за вашими транзакціями) і чи вкладається він у дедлайн. Нереалістично? Радник скаже про це і запропонує дату.

**Чи варто це купувати?**
Введіть ціну — і одразу побачите, чи вкладається покупка у бюджет та як зміниться денний ліміт.

**Monobank і готівка**
Підключіть Monobank, щоб транзакції імпортувалися автоматично (за бажанням). Зняття готівки рахується як гаманець із готівкою, а витрати готівкою можна записати одним дотиком або просто розповісти радникові.

**Тримайте курс**
Статистика по місяцях, віджет із сьогоднішнім лімітом і сповіщення, коли ви близько до місячної межі чи досягли етапу цілі (за бажанням).

**Приватність**
Блокування Face ID, без реклами і відстеження. Видалити акаунт і всі дані можна в застосунку будь-коли.

*Фінансова інформація в застосунку призначена лише для ведення бюджету і не є фінансовою порадою.*

## What's New (first release)

EN: First release: AI budget coach, goals with forecasts, "Can I afford it?", Monobank sync, cash tracking, statistics, widget.
UK: Перший реліз: ШІ-радник бюджету, цілі з прогнозами, «Чи можу я це дозволити?», синхронізація Monobank, облік готівки, статистика, віджет.

## App Review notes (paste into "Notes")

- **Demo account:** `[FILL IN email]` / `[FILL IN password]` — pre-filled with a budget, obligations, a goal and sample transactions (create it with `scripts/e2e/smoke.py`-style calls against production, or manually, and *do not delete it*).
- **Sign in is required** (financial data is per-user). Account creation is in-app; **account deletion is in Settings → Delete Account** (Guideline 5.1.1(v)).
- **Monobank** is an optional integration: the user pastes their own personal API token from api.monobank.ua. Reviewers don't need it — Manual mode covers every feature.
- **AI features** run on an open model hosted on our own server; no data goes to a third-party AI provider. Financial information is for budgeting only, not advice; all amounts are computed by our server, the AI only edits obligations/goals the user states and writes the explanation.
- **Notifications** are optional and requested after sign-in; **Face ID** lock is optional (Settings).
- No in-app purchases, no ads, no third-party analytics, no tracking.

## Age rating questionnaire

All "None": no violence, sexual content, profanity, horror, gambling, alcohol/drug references, no unrestricted web access, no user-generated content shared with others. Expected rating **4+**. (Financial content is not a rating category, but keep the "not financial advice" disclaimer.)

## App Privacy

See [APP_PRIVACY_NUTRITION_LABEL.md](./APP_PRIVACY_NUTRITION_LABEL.md) and [PRIVACY_POLICY.md](./PRIVACY_POLICY.md).

## Screenshots (6.9" and 6.5" iPhone are required; add 13" iPad only if you ship iPad)

Capture in both languages with the demo account, in this order:
1. Dashboard — "Safe to spend today… Based on your plan".
2. Advisor chat — a Ukrainian/English reply with an applied change + allowance strip.
3. My plan — obligations, goal progress bar and forecast line.
4. "Can I afford it?" result card.
5. Statistics — donut + daily bars.
6. Home Screen widget (small + medium) on a wallpaper.
Tip: overlay one short benefit line on each ("Know what you can spend today", "Know when you'll reach your goal").

## Pre-submission checklist

- [ ] Backend deployed on HTTPS; `Production.xcconfig` `API_BASE_URL` points to it; migrations applied (`alembic upgrade head`).
- [ ] `SECRET_KEY`, `ENCRYPTION_KEY` set from a secret store (never the dev values); `ENVIRONMENT=production`, `DEBUG=false`, real `CORS_ORIGINS`.
- [ ] APNs key configured (`APNS_*`, `APNS_USE_SANDBOX=false` for production) + Push Notifications capability in Xcode.
- [ ] App Groups capability on both bundle ids; widget verified on a real device.
- [ ] Monobank webhook registration for production URL.
- [ ] App icon 1024×1024 added (`Assets.xcassets/AppIcon.appiconset/AppIcon.png`).
- [ ] Privacy Policy hosted + URL and contact email filled in; Support URL live.
- [ ] Demo account created; review notes filled.
- [ ] `xcodebuild archive` with distribution signing; TestFlight smoke test (login, budget, chat, delete account).
