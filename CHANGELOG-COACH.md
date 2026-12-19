# تغییرات مربی هوشمند / AI Coach changelog

هر نسخه یک تگ `coach-vX.Y.Z` دارد. GitHub با هر تگ، ایمیج `ghcr.io/diaoku/gymmane-coach:X.Y.Z` و یک Release با همین متن می‌سازد.
Every version has a `coach-vX.Y.Z` tag; GitHub builds `ghcr.io/diaoku/gymmane-coach:X.Y.Z` and a release with these notes.

## 1.0.0

### فارسی

اولین نسخه‌ی مربی هوشمند روی GymMane (نسخه‌ی وب و سرور شخصی):

- **مربی هوش مصنوعی با حافظه‌ی دائمی:** آسیب‌ها، هدف‌ها، باشگاه‌ها، غذاها، ترجیحات و خلاصه‌ی هر هفته را به خاطر می‌سپارد. حافظه قابل دیدن و ویرایش است.
- **پرسشنامه‌ی کامل اولیه:** برای هر نفر در اولین ورود؛ بعد اولین برنامه‌ی تمرین و منو ساخته می‌شود.
- **چک‌این روزانه:**
  - وزن، عکس، خواب، انرژی، استرس، کوفتگی، درد، ضربان استراحت، HRV و قدم.
  - امتیاز **آمادگی ۰ تا ۱۰۰** با دلیل‌ها.
- **برنامه‌ی تمرین:**
  - برنامه‌ی هفتگی و تنظیم روزانه، با یک یا دو جلسه در روز.
  - قدرتی، هوازی و اصلاحی.
  - وزنه‌ی هر ست از ۱RM تخمینی و RPE.
  - حالت کم‌وقت (۲۰، ۳۰ یا ۴۵ دقیقه).
  - بلوک ۴ تا ۱۲ هفته‌ای با دیلود و هفته‌ی تست.
  - تشخیص توقف پیشرفت و بار تمرینی هر عضله.
- **بازبینی با مدل دوم:** برنامه‌ی هفته، منو و بلوک قبل از ذخیره با یک مدل دیگر چک و در صورت نیاز اصلاح می‌شوند.
- **جاهای تمرین:** چند باشگاه، خانه و سفر، هر کدام با تجهیزات خودش.
- **تغذیه:**
  - منوی ۷ روزه‌ی ایرانی با گرم و ماکرو.
  - لیست خرید شخصی.
  - ثبت غذا با عکس یا متن.
  - مرجع ماکروی غذاهای ایرانی.
  - تنظیم خودکار کالری با روند وزن.
- **عادت‌ها:**
  - آب (لیوانی و لیتری)، کافئین، شیرینی، فست‌فود.
  - **ترک سیگار با شش روش**، کمک لحظه‌ی هوس و مشاوره‌ی جداگانه.
- **مشاوره‌ی شخصی:** گفتگوهای جدا برای هر موضوع که هیچ‌کدام از صفر شروع نمی‌شوند و خلاصه‌ی خودکار دارند.
- **تحلیل بدن از عکس‌های چندزاویه با کیفیت اصلی** (HEIC آیفون پشتیبانی می‌شود): چربی، تقارن، پوسچر، درصد پیشرفت و حرکات اصلاحی.
- **سلامت:**
  - آزمایش خون (متن یا عکس) با نمودار روند.
  - پرونده‌ی سلامت قابل چاپ برای پزشک.
  - گزارش هفتگی و ماهانه (PDF).
  - تست‌های دوره‌ای.
- **گروه:**
  - افراد نامحدود با ثبت‌نام و تایید مدیر.
  - جدول دوستانه و چالش‌های گروهی (بدون خرید گروهی).
- **بین ست‌ها:** پیشنهاد فوری ست بعد و **ثبت صوتی** («صد کیلو هشت تا آرپی‌ای هشت»).
- **نوتیف واقعی (Web Push):** چک‌این، تمرین صبح و عصر، وعده‌ها، آب، مکمل، سیگار، خواب، آزمایش و تست.
- **ارائه‌دهنده‌ها و هزینه:**
  - جارویس (GPT 6.3 Astra، Claude، Gemini)، Claude، OpenAI و Gemini.
  - مدل جدا برای هر کار.
  - سقف هزینه به تومان یا دلار.
- **پشتیبان رمزدار روزانه** و ابزار بازگردانی.

### English

First release of the AI coach on GymMane (web app and self-hosted server):

- **AI coach with lasting memory:** injuries, goals, gyms, food, preferences and weekly summaries. You can view and edit the memory.
- **Full first-run questionnaire** for each person; the first training plan and meal plan follow.
- **Daily check-in:**
  - Weight, photos, sleep, energy, stress, soreness, pain, resting HR, HRV and steps.
  - **Readiness score 0-100** with reasons.
- **Training:**
  - Weekly plan and daily adjustment, one or two sessions a day.
  - Strength, cardio and corrective work.
  - Loads from estimated 1RM and RPE.
  - Short-on-time mode (20, 30 or 45 minutes).
  - 4-12 week blocks with deload and test week.
  - Plateau detection and per-muscle training load.
- **Second-model review:** week plans, meals and blocks are checked by another model and fixed when needed.
- **Training places:** several gyms, home and travel, each with its own equipment.
- **Nutrition:**
  - 7-day Iranian meal plans with grams and macros.
  - Personal shopping list.
  - Food logging from photos or text.
  - Iranian food reference.
  - Automatic calorie adjustment from the weight trend.
- **Habits:**
  - Water (glasses and liters), caffeine, sweets, fast food.
  - **Quitting smoking with six methods**, craving help and a dedicated consultation.
- **Personal consultations:** separate threads that never start from zero, with automatic summaries.
- **Body analysis from multi-angle photos at original quality** (iPhone HEIC supported): body fat, symmetry, posture, progress % and corrective work.
- **Health:**
  - Blood tests (typed or photo) with trends.
  - Printable health record for a doctor.
  - Weekly and monthly reports (PDF).
  - Periodic fitness tests.
- **Groups:**
  - Unlimited people with sign-up and admin approval.
  - Friendly leaderboard and group challenges (no group shopping).
- **Between sets:** instant next-set advice and **voice logging**.
- **Real notifications (Web Push):** check-in, morning and evening sessions, meals, water, supplements, smoking, sleep, blood tests and fitness tests.
- **Providers and cost:**
  - Jarvis (GPT 6.3 Astra, Claude, Gemini), Claude, OpenAI and Gemini.
  - A model per task.
  - Monthly budget in toman or USD.
- **Daily encrypted backup** and a restore tool.
