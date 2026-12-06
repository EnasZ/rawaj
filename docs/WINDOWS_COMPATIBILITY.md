# دليل توافق RAWAJ مع ويندوز 7 و 8 و 8.1 و 10 و 11

تم تجهيز طبقة التشغيل الأصلية لنظام ويندوز (`windows/`) وإعدادات المشروع لدعم العمل على:
- **Windows 7 SP1 (x64)**
- **Windows 8 / 8.1 (x64)**
- **Windows 10 / Windows 11 (x64)**

## ما تم ضبطه تلقائياً داخل الكود
1. **ملف التوافق (`windows/runner/runner.exe.manifest`):**
   - تفعيل معرفات النظام (`supportedOS`) لإصدارات Windows 7 و 8 و 8.1 و 10 و 11.
   - إضافة `dpiAware` لإصدارات Windows 7/8 بجانب `PerMonitorV2` لويندوز 10/11.
2. **منع أخطاء المكتبات والواجهة (`windows/CMakeLists.txt` و `windows/runner/`):**
   - تطبيق `WINVER=0x0601` (`_WIN32_WINNT=0x0601`) و `NOMINMAX` على كافة أهداف البناء عبر `APPLY_STANDARD_SETTINGS` (التطبيق والإضافات والمغلف الأصلي) لضمان التوافق الكامل مع Windows 7 SP1.
   - التحميل الديناميكي لمكتبة `dwmapi.dll` بدل الربط الثابت لتجنب أخطاء الإقلاع على Windows 7 Basic/Embedded.
   - حماية تهيئة COM وإضافة رسالة تشخيص واضحة عند تعذر إنشاء النافذة أو نقص تحديثات Windows 7، مع فحص مؤشر الخطوط في `WM_FONTCHANGE`.
   - إضافة `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` لتفادي تعطل `std::mutex` عند البناء بأحدث إصدارات Visual Studio 2022 على Windows 7.
   - تجميع مكتبات MSVC Runtime و Universal CRT تلقائياً مع نسخة `Release` عبر `InstallRequiredSystemLibraries`.
   - ضبط أبعاد النافذة المبدئية داخل حدود مساحة العمل الفعلية للشاشات الصغيرة (`1024x768` / `1366x768`).
3. **الاعتماديات والمسارات (`pubspec.yaml` و `AppDatabase`):**
   - إزالة الإضافات غير المستخدمة التي تعتمد على واجهات Windows 10 الحديثة (`flutter_secure_storage`, `printing`).
   - توفير مسارات بديلة آمنة لقاعدة البيانات والنسخ الاحتياطي والصور عبر `LOCALAPPDATA` / `APPDATA` مع تفعيل وضع SQLite المتوافق مع أنظمة الملفات القديمة (WAL Fallback).

## ملاحظة مهمة جداً عند استخراج ملف التشغيل (EXE) لويندوز 7
لأن محرك Flutter الرسمي أوقف دعم Windows 7 في الإصدارات الأحدث من `3.27` وما بعدها، **لبناء نسخة `.exe` تشتغل على Windows 7 SP1 بالإضافة إلى Windows 8/10/11**:
1. استخدم **Flutter 3.24.5** (آخر إصدار مستقر من سلسلة `3.24.x` / `Dart 3.5.x` يدعم Windows 7 SP1 بدون استدعاءات حصرية لويندوز 10).
2. نفّذ أمر البناء:
   ```powershell
   flutter clean
   flutter pub get
   flutter build windows --release
   ```
3. انقل كامل مجلد `build\windows\x64\runner\Release` (أو `build\windows\runner\Release`) إلى جهاز العميل (وليس ملف `.exe` وحده).
4. على جهاز **Windows 7**: تأكد فقط من أن النظام محدث إلى **Service Pack 1 (SP1)** وأن تحديث **Universal CRT (KB2999226)** وتحديث الرسوميات (**KB2670838**) مثبتان إذا لم تكن تحديثات النظام مفعلة.
