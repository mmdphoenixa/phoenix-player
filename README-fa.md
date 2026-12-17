<p align="center">
  <img src="assets/phoenix-pic/phoenix-player-logo.png" alt="لوگوی Phoenix Player" width="150">
</p>

<h1 align="center">Phoenix Player</h1>

<p align="center">
  <a href="README.md">English</a> | <strong>فارسی</strong>
</p>

<p align="center">
  <strong>موسیقی تو، به سبک تو.</strong><br>
  یک پخش‌کننده موسیقی سریع و خصوصی برای ویندوز — کتابخانه‌ات هیچ‌وقت از کامپیوترت خارج نمی‌شود.
</p>

<p align="center">
  <a href="https://github.com/mmdphoenixa/phoenix-player/releases/latest"><img src="https://img.shields.io/github/v/release/mmdphoenixa/phoenix-player?style=for-the-badge&color=7C3AED" alt="آخرین نسخه"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-blue?style=for-the-badge" alt="مجوز MIT"></a>
  <img src="https://img.shields.io/badge/Flutter-3.47-02569B?style=for-the-badge&logo=flutter" alt="Flutter">
  <img src="https://img.shields.io/badge/Platform-Windows%2010%2F11-0078D6?style=for-the-badge&logo=windows" alt="ویندوز ۱۰/۱۱">
  <a href="https://github.com/mmdphoenixa/phoenix-player/actions/workflows/flutter.yml"><img src="https://img.shields.io/github/actions/workflow/status/mmdphoenixa/phoenix-player/flutter.yml?style=for-the-badge&label=CI" alt="وضعیت CI"></a>
</p>

<p align="center">
  <a href="#-دانلود">دانلود</a> ·
  <a href="#-اسکرین‌شات‌ها">اسکرین‌شات‌ها</a> ·
  <a href="#-ویژگی‌ها">ویژگی‌ها</a> ·
  <a href="#-میانبرهای-صفحه-کلید">میانبرها</a> ·
  <a href="#-ساخت-از-سورس">ساخت از سورس</a> ·
  <a href="#-ساختار-پروژه">ساختار پروژه</a>
</p>

---

## 📸 اسکرین‌شات‌ها

<table>
  <tr>
    <td width="50%"><img src="docs/screenshots/home.png" alt="صفحه اصلی با Daily Mix"></td>
    <td width="50%"><img src="docs/screenshots/music.png" alt="کتابخانه موسیقی"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>خانه</b> — میکس روزانه، اخیراً پخش‌شده‌ها و تازه اضافه‌شده‌ها</sub></td>
    <td align="center"><sub><b>موسیقی</b> — آهنگ‌ها / آلبوم‌ها / هنرمندان / پوشه‌ها با لیست‌های مجازی و تنبل</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/screenshots/settings.png" alt="تنظیمات"></td>
    <td width="50%"><img src="docs/screenshots/mini-mode.png" alt="حالت مینی"></td>
  </tr>
  <tr>
    <td align="center"><sub><b>تنظیمات</b> — تم، پس‌زمینه پلیر، موتور Switch Player و تایمر خواب</sub></td>
    <td align="center"><sub><b>حالت مینی</b> — پلیر جمع‌وجور همیشه‌روی‌صفحه</sub></td>
  </tr>
</table>

---

## ⬇️ دانلود

**[⬇️ دانلود Phoenix Player 1.0.0 از بخش Releases](https://github.com/mmdphoenixa/phoenix-player/releases/latest)**

| فایل | توضیح |
|---|---|
| `PhoenixPlayer-Setup-1.0.0.exe` | **اینستالر** — در پروفایل کاربر نصب می‌شود، میانبر منوی استارت و (اختیاری) دسکتاپ دارد و Uninstaller استاندارد دارد. برای بیشتر کاربران همین پیشنهاد می‌شود. |
| `PhoenixPlayer-Portable.zip` | **نسخه پرتابل** — هرجا unzip کن و `PhoenixPlayer.exe` را اجرا کن. بدون نصب؛ بیرون از پوشه خودش چیزی نمی‌نویسد (به‌جز تنظیمات). |

> نیازمند ویندوز 10/11 نسخه 64 بیت. بدون حساب کاربری، بدون شبکه، بدون تله‌متری.
> چون اپ هنوز امضای دیجیتال ندارد، ممکن است SmartScreen ویندوز هشدار «ناشر ناشناخته» بدهد — روی **More info → Run anyway** بزن.

---

## ✨ ویژگی‌ها

### 🎵 کتابخانه — مال تو، روی کامپیوتر تو
- پوشه‌های خودت را اسکن کن (MP3، FLAC، WAV، OGG، M4A، AAC، Opus و…)؛ تگ‌ها، مدت و کاور آهنگ‌ها **محلی** خوانده می‌شوند و هیچ‌چیز آپلود نمی‌شود.
- ری‌اسکن‌ها افزایشی‌اند (مسیر + حجم + زمان ویرایش) و یک کش متادیتا روی دیسک داریم، پس استارت و رفرش خودکار پوشه‌ها سریع است. پارس تگ‌ها در ایزوله‌ی پس‌زمینه انجام می‌شود و UI را بلاک نمی‌کند.
- آلبوم، آرتیست و پوشه با کلیک باز می‌شوند و نمای جزئیاتشان را نشان می‌دهند (پخش همه / شافل / لیست آهنگ‌ها)؛ دکمه پخش روی کارت همچنان مستقیم پخش می‌کند.

### ▶️ پخش
- پخش/توقف، بعدی/قبلی (در حالت شافل همیشه به همان ترتیبی که شنیدی برمی‌گردد)، تکرار خاموش/همه/یکی، سییک و ولوم + بی‌صدا.
- **موتور Switch Player** (تنظیمات ← Switch player):
  - **Legacy** — پلیر تکی، رفتار کلاسیک.
  - **Gapless** — آهنگ بعدی در پلیر دوم از پیش لود می‌شود و بدون فاصله پخش می‌شود.
  - **Crossfade** — آهنگ‌ها با فید ۱ تا ۱۲ ثانیه‌ای به هم وصل می‌شوند.
- **کلیدهای مدیای سیستم** — `Fn+F7` پخش/توقف، `Fn+F8` بعدی، `Fn+F9` قبلی (و کلیدهای اختصاصی مدیا) وقتی پنجره در فوکوس است.
- **لیریک همگام**: فایل‌های `.lrc` کنار فایل‌های صوتی، با هایلایت نرم و اسکرول خودکار؛ با کلیک روی خط به همان‌جا می‌پری. ویرایشگر داخلی از پیست‌کردن، ایمپورت فایل `.lrc`، درج تایم‌استمپ در موقعیت فعلی پخش و حذف لیریک پشتیبانی می‌کند.
- **تایمر خواب**: توقف بعد از ۵ تا ۶۰ دقیقه (با فید-out ولوم در ۵ ثانیه پایانی) یا در پایان آهنگ جاری.

### 📋 پلی‌لیست‌ها
- میکس‌های هوشمند که خودشان ساخته می‌شوند: **Daily Mix** (هر روز یک شافل تازه و قطعی)، اخیراً پخش‌شده‌ها، پرتکرارترین‌ها و علاقه‌مندی‌ها.
- پلی‌لیست‌های خودت: بساز، از منوی «Add to playlist» هر آهنگ یا از انتخاب‌گر Add songs آهنگ اضافه کن، با ✕ کنار هر ردیف حذف کن — **همه روی همین دستگاه ذخیره می‌شوند** و با ری‌استارت باقی می‌مانند.

### 🔍 جستجو
- جستجوی زنده با دیبونس روی آهنگ‌ها، آلبوم‌ها، آرتیست‌ها و پلی‌لیست‌ها با ایندکس کش‌شده؛ جستجوهای اخیر نگه داشته می‌شوند و قابل پاک‌کردن‌اند.

### 🎨 ظاهر
- تم روشن/تیره با پنج پالت رنگی.
- **پس‌زمینه پلیر**: گرادیان محیطی از روی کاور، گرادیان آماده، یا رنگ تخت.
- **حالت مینی**: پلیر جمع‌وجور همیشه‌روی‌صفحه (با `Esc` خارج می‌شوی) — از دکمه نوار عنوان بالای صفحه، نوار پایین یا `Esc` فعال می‌شود.

### ⚡ کارایی
- لیست‌های مجازی و تنبل (فقط ردیف‌های قابل‌مشاهده ساخته می‌شوند)، دیکود کش‌شده کاورها، بدون هزینه انیمیشن/ریپل در لیست‌ها، و صفحات غیرفعال اصلاً ساخته نمی‌شوند.
- اسکرول نرم ویل موس/تاچ‌پد در همه‌جا با [silky_scroll](https://pub.dev/packages/silky_scroll).
- بستن اپ تمیز و سریع (~۰.۵ ثانیه)؛ کرش‌ها در `%TEMP%\phoenix_player\crash.log` ثبت می‌شوند (اپ هیچ‌وقت خودش را ری‌استارت نمی‌کند و پروسه کمکی هم اجرا نمی‌کند).

### 🎛️ اکولایزر — نکته صادقانه
شش باند، بیس، پریست‌ها، Bass Boost و Virtualiser کاملاً قابل ویرایش و ذخیره‌شونده‌اند. موتور صوتی ویندوز در Flutter (`just_audio`) هنوز پردازش EQ را اعمال نمی‌کند، پس تنظیمات برای وقتی ذخیره می‌شوند که پشتیبانی انجین برسد — UI هم همین را شفاف می‌گوید.

---

## ⌨️ میانبرهای صفحه‌کلید

| کلید | کار |
|---|---|
| `Fn+F7` / Media Play-Pause | پخش / توقف |
| `Fn+F8` / Media Next | آهنگ بعدی |
| `Fn+F9` / Media Previous | آهنگ قبلی |
| `Space` | پخش / توقف |
| `Ctrl+F` | جستجو |
| `Ctrl+1…4` | رفتن به خانه / موسیقی / پلی‌لیست‌ها / تنظیمات |
| `←` / `→` | سییک ‏۵ ثانیه عقب/جلو |
| `↑` / `↓` | ولوم |
| `M` | بی‌صدا |
| `L` | لایک آهنگ جاری |
| `S` | روشن/خاموش شافل |
| `R` | چرخه حالت تکرار |
| `T` | روشن/تیره |
| `E` | اکولایزر |
| `P` / `Q` | باز کردن پلیر (تب لیریک / صف) |
| `Esc` | بستن جستجو/پلیر · خروج از حالت مینی |

---

## 🔨 ساخت از سورس

پیش‌نیاز: [Flutter](https://docs.flutter.dev/get-started/install) (کانال پایدار) و ویندوز 10/11 با workloads ‏C++ ‏Visual Studio 2022/2026.

```powershell
git clone https://github.com/mmdphoenixa/phoenix-player.git
cd phoenix-player
flutter pub get
flutter analyze
flutter test
flutter build windows --release
```

خروجی در `build\windows\x64\runner\Release\` ساخته می‌شود (`PhoenixPlayer.exe` + DLLها + پوشه `data\`).

**اینستالر:** با [Inno Setup 6](https://jrsoftware.org/isdl.php) اسکریپت `installer\PhoenixPlayer.iss` را کامپایل کن:

```powershell
& "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" installer\PhoenixPlayer.iss
# -> dist\PhoenixPlayer-Setup-1.0.0.exe
```

CI (در `.github/workflows/flutter.yml`) روی هر پوش و پول‌ریکوئست، `flutter analyze` و `flutter test` را اجرا می‌کند.

---

## 🗂️ ساختار پروژه

```
lib/
├── data/          مدل‌های Song/Album/Artist/Playlist و پالت‌های کاور تولیدی
├── platform/      اتصال window_manager (ویندوز / استاب)
├── screens/       خانه · موسیقی · پلی‌لیست‌ها · تنظیمات · پلیر کامل · جستجو
├── services/      موتور صوت · اسکنر کتابخانه · لیریک · تنظیمات · لاگ کرش
├── state/         کنترلر — کتابخانه، صف، پخش، EQ و تایمر خواب
├── theme/         پالت‌ها، تم‌های رنگی و پریست‌های گرادیان پس‌زمینه
└── widgets/       کش و نقاشی کاور · پلیرهای مینی/جمع‌وجور · ردیف‌های آهنگ
test/              تست‌های ویجت، لی‌اوت، لیریک، کرش‌هندلر، کلیدهای مدیا و بنچمارک کارایی
installer/         اسکریپت Inno Setup برای اینستالر رسمی
assets/phoenix-pic/ آیکون اپ و لوگوی برند
```

## 🧪 تست و کارایی

```powershell
flutter test            # کل سوئیت (واحد + ویجت + لی‌اوت + بنچمارک کارایی)
```

بنچمارک کارایی (`test/perf_benchmark_test.dart`) هزینه فریم اول و اسکرول را روی کتابخانه مصنوعی ۴۰۰۰ آهنگی اندازه می‌گیرد تا رگرسیون‌ها در CI دیده شوند، نه در ریویو.

## 📜 مجوز

MIT — فایل [LICENSE](LICENSE) را ببین. لوگوی Phoenix در `assets/phoenix-pic/` بخشی از همین پروژه است.

---

<p align="center"><sub>ساخته‌شده با Flutter · موسیقی تو روی همین کامپیوتر می‌ماند · Phoenix Player © 2026</sub></p>
