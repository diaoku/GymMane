<div align="center">

<img src="docs/brand/icon.png" width="128" alt="Morabitam" />

# مربیتم · Morabitam

**مربی شخصی هوش مصنوعی شما، روی سرور خودتان**<br/>
Your personal AI coach, on your own server

[![License: GPLv3](https://img.shields.io/badge/license-GPLv3-0A84FF?style=flat)](LICENSE)
[![Release](https://img.shields.io/github/v/release/diaoku/Morabitam?style=flat&color=0A84FF)](https://github.com/diaoku/Morabitam/releases)
![Flutter Web](https://img.shields.io/badge/Flutter-Web-0A84FF?style=flat&logo=flutter&logoColor=white)

**[فارسی](#فارسی)** · **[English](#english)**

</div>

---

<div dir="rtl">

## فارسی

مربیتم یک وب‌اپ فارسی و راست‌به‌چپ است که تمرین، غذا، خواب، عادت‌ها و سلامت را کنار هم می‌گذارد و یک مربی هوش مصنوعی روی همه‌ی آن‌ها برنامه می‌دهد. روی سرور خودتان اجرا می‌شود و به صفحه‌ی اصلی گوشی اضافه می‌شود.

### امکانات

| بخش | توضیح |
|---|---|
| **شروع** | پرسشنامه‌ی کامل: هدف، سابقه، سلامت، زمان‌بندی، جای تمرین، تغذیه و سبک زندگی |
| **چک‌این روزانه** | وزن، خواب، انرژی، استرس، درد و باشگاه امروز؛ برنامه‌ی همان روز با حال شما تنظیم می‌شود |
| **تمرین** | برنامه‌ی هفته با قدرتی، هوازی و اصلاحی، یک یا دو جلسه در روز، ثبت ست‌به‌ست و پیشنهاد وزنه‌ی بعدی |
| **غذا** | منوی هفتگی ایرانی با گرم و ماکرو، لیست خرید، ثبت غذا با عکس یا متن |
| **بدن** | تحلیل عکس از چند زاویه و مقایسه با قبل (تشخیص پزشکی نیست) |
| **عادت‌ها** | آب به لیوان و لیتر، کافئین، و ترک یا کم کردن سیگار با شش روش |
| **مشاوره** | گفتگوهای جدا برای هر موضوع، با حافظه‌ی بلندمدت که می‌توانید ببینید و ویرایش کنید |
| **گروه** | هر تعداد نفر، با تأیید مدیر؛ هر کس داده، رمز و مربی خودش را دارد |
| **نوتیف** | یادآور تمرین، وعده، آب، مکمل و خواب، حتی وقتی اپ بسته است |

### راه‌اندازی

یک سرور لینوکسی با Docker و یک دامنه لازم دارید.

</div>

```sh
git clone https://github.com/diaoku/Morabitam.git
cd Morabitam/deploy
cp .env.example .env
nano .env
docker compose pull
docker compose up -d
```

<div dir="rtl">

راهنمای کامل: **[COACH.md](COACH.md)** · تغییرات هر نسخه: [CHANGELOG-COACH.md](CHANGELOG-COACH.md)

### هوش مصنوعی و حریم خصوصی

- از جارویس، Claude، OpenAI یا Gemini با کلید خودتان استفاده می‌کند. هزینه‌ی مصرف با خود شماست.
- داده‌ها و عکس‌ها روی سرور شما ذخیره می‌شوند. برای پاسخ گرفتن، اطلاعات لازم به سرویس هوش مصنوعی‌ای که انتخاب کرده‌اید فرستاده می‌شود.
- عکس فقط با تأیید شما در هر بار فرستاده می‌شود. کلید API روی سرور می‌ماند.

### وضعیت پروژه

نسخه‌ی منتشرشده ۱٫۰٫۰ است و هنوز نام GymMane را نشان می‌دهد. نسخه‌ی بعدی با نام مربیتم، ظاهر تازه، کار بدون اینترنت و مربی‌ای که بتواند همه‌ی بخش‌ها را ویرایش کند در دست ساخت است. تصویر صفحه‌ها همراه همان نسخه اضافه می‌شود.

مربیتم جای پزشک را نمی‌گیرد. برای درد شدید، بیماری یا دارو با پزشک مشورت کنید.

</div>

---

## English

Morabitam ("I am your coach") is a Persian, right-to-left web app that brings training, food, sleep, habits and health together, with an AI coach that plans across all of them. It runs on your own server and installs to the phone's home screen.

### Features

| Area | What it does |
|---|---|
| **Start** | Full questionnaire: goals, history, health, schedule, training places, food and lifestyle |
| **Daily check-in** | Weight, sleep, energy, stress, pain and today's gym; that day's plan adjusts to how you are |
| **Training** | Weekly plan of strength, cardio and corrective work, one or two sessions a day, set-by-set logging and next-set advice |
| **Food** | Weekly Iranian menu with grams and macros, shopping list, logging by photo or text |
| **Body** | Photo analysis from several angles, compared with earlier ones (not a medical diagnosis) |
| **Habits** | Water in glasses and liters, caffeine, and quitting or reducing smoking with six methods |
| **Consultation** | Separate conversations per topic, with a long-term memory you can read and edit |
| **Group** | Any number of people, approved by the admin; everyone has their own data, password and coach |
| **Notifications** | Training, meals, water, supplements and bedtime, even when the app is closed |

### Run it

You need a Linux server with Docker and a domain. Use the commands above, then follow **[COACH.en.md](COACH.en.md)**. Changes in every version: [CHANGELOG-COACH.md](CHANGELOG-COACH.md).

### AI and privacy

- Works with Jarvis, Claude, OpenAI or Gemini through your own key. You pay for what you use.
- Data and photos are stored on your server. To get an answer, the information it needs is sent to the AI service you chose.
- Photos are sent only after you confirm, every time. The API key stays on the server.

### Project status

The released version is 1.0.0 and still shows the name GymMane. The next version is being built: the Morabitam name, a new look, offline use and a coach that can edit every section. Screenshots will be added with it.

Morabitam does not replace a doctor. For strong pain, illness or medication, ask one.

---

<div align="center">

**Based on GymMane by InlitX** · [InlitX/GymMane](https://github.com/InlitX/GymMane)

[GPL-3.0](LICENSE) · [Additional terms](ADDITIONAL_TERMS.md) · [Credits](CREDITS.md) · Exercise art: [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)

</div>
