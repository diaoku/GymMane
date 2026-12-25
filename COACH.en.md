# AI Coach (English)

> فارسی: [COACH.md](COACH.md)

This fork of [GymMane](https://github.com/InlitX/GymMane) adds a personal AI coach to the web app and the self-hosted server. It keeps the original license (GPLv3); the app shows "Based on GymMane by InlitX". Changes in every version are in [CHANGELOG-COACH.md](CHANGELOG-COACH.md), in Persian and English.

## What it does

| Area | |
|---|---|
| **First-run questionnaire** | Basics, goals and weekly weight change, experience and lifts, health and injuries, schedule (days, one or two sessions a day), training places, cardio, nutrition, lifestyle, smoking, coaching style. The first week plan and meal plan follow. |
| **Today** | Daily check-in: weight, photos, sleep, energy, stress, soreness, pain, resting HR, HRV, steps and the gym of the day. A readiness score (0-100) and an adjusted session for the morning and/or evening, including a short-on-time mode. |
| **Week** | 7-day plan of strength, cardio and corrective work, with every set, load (from estimated 1RM and RPE), rest and swaps for missing equipment. 4-12 week blocks with deload and test week, plateau detection and per-muscle training load. One tap adds it to the app's routines. |
| **Between sets** | Instant next-set advice from the RPE, and voice logging ("100 kg 8 reps RPE 8", also in Persian). |
| **Nutrition** | 7-day Iranian meal plans with grams, macros, recipes and a personal shopping list. Log food from a photo or from text. Calories adjust automatically when the weight trend drifts from the goal. |
| **Habits** | Water in glasses and liters, caffeine, sweets, fast food. Quitting smoking with six methods (cold turkey, gradual reduction, scheduled smoking, removing situations, nicotine replacement with a doctor, reduction only), a day-by-day plan, today's limit, craving help with breathing, money saved and health milestones, and a dedicated quit-smoking consultation. |
| **Consultations** | Separate conversations per topic. Each one knows the whole memory, all your data and the other conversations; long ones are summarized without losing anything. |
| **Body analysis** | Photos from any number of angles at original quality (iPhone HEIC becomes full-size JPEG). Body fat, muscle balance, symmetry, posture, progress against the first and last analysis, training focus and corrective exercises. Not a medical diagnosis. |
| **Health** | History, medication, allergies, blood tests (typed or photo) with trends, periodic reminders, a printable health record for a doctor. |
| **Reports** | Weekly report, printable monthly report (save as PDF), fitness tests every 6 weeks. |
| **Group** | Unlimited people: anyone can ask to join from the start page; the admin approves. Friendly leaderboard and group challenges. Everyone keeps their own data, password, coach and shopping list. |
| **Notifications** | Web Push even when the app is closed: check-in, morning and evening sessions, meals, water, supplements, smoking, bedtime, weekly report, blood tests, fitness tests, calorie changes. On iPhone add the app to the Home Screen first. |
| **Memory** | Everything the coach knows, visible and editable, with pins. |

Photos are sent to the AI service only after you tap "send" each time. API keys stay on the server.

## AI providers

- **Jarvis** (default, console.jarvis.you): one key for GPT 6.3 Astra, Claude, Gemini… billed in toman. Defaults: GPT 6.3 Astra for plans, meals, photos and chat; Gemini 4 Neon reviews every plan.
- **Claude**, **OpenAI** and **Gemini** directly.
- Pick a model per task and a monthly budget in the app (Coach › More › Coach settings).

## Run it on a server

Requirements: a Linux server with Docker (2 GB RAM is enough because the image is built on GitHub), and a domain pointing to it.

```sh
git clone https://github.com/diaoku/Morabitam.git
cd Morabitam/deploy
cp .env.example .env
nano .env                  # domain, admin name and password, API key, backup password
docker compose pull
docker compose up -d
```

- Open `https://your-domain/`. The admin signs in; others tap "درخواست عضویت" (ask to join) and wait for approval in Coach › More › People.
- **Update:** `docker compose pull && docker compose up -d`.
- **Images:** `ghcr.io/diaoku/gymmane-coach:latest` (every change) or `:1.0.0` (a release).

## Language and font

- The whole app is **Persian and right-to-left by default**, from the sign-in page to every screen. Each person can change the language in Settings.
- The default font is **Vazirmatn** (free, OFL), bundled with the app.
- **Your own font on your server:** put `.ttf` or `.otf` files in a `fonts` folder inside the server's data folder (`deploy/data/fonts/`). The app loads them at start and uses them for all text.
  - Each file's weight comes from its name: Regular, Medium, SemiBold, Bold, ExtraBold, Black.
- Keep commercial fonts out of the public repository; install them only on your own server, as their license allows.

## Backups

With `GYMMANE_BACKUP_PASSWORD` the server keeps an encrypted copy of all data every day in `data/backups` (last 14). The admin can download the latest from the app.

- **Restore:** `cd server && dart run bin/backup_tool.dart <file> <password> <output folder>`
- **Copy to Google Drive:** run `rclone copy deploy/data/backups gdrive:gymmane-backups` from cron.

## Development

```sh
flutter build web --wasm --release --no-web-resources-cdn --pwa-strategy=none
cd server && dart pub get && dart test
GYMMANE_WEB=../build/web GYMMANE_DATA=./data GYMMANE_PEOPLE="Admin:pass1234" dart run bin/server.dart
```

On Windows, Flutter's build can fail when the user folder has a space in its name; keep the Flutter SDK and the project in folders without spaces.

The code is in `server/lib/src/coach/` (coach service), `server/lib/src/people.dart`, `challenges.dart`, `backup.dart`, and `lib/screens/coach/`, `lib/state/coach_state.dart`, `lib/services/coach_*.dart` (app).
