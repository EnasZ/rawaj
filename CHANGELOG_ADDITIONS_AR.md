# سجل التغييرات — إضافات على مشروع BizFlow (rawaj)

هذا الملف يوثّق كل ملف اتلمس، وليه، والإضافات الخمسة + نظام الترخيص وربط الأجهزة.
مفيش أي commit ولا push على الريبو — التسليم كملف مضغوط.

---

## أولاً: إصلاحات على الكود الموجود

### 1. `lib/core/database/app_database.dart`

**أ) إصلاح P0-1 — الـ migration بتاعت الـ `net_total` كانت بتفشل على أي قاعدة موجودة**

الترتيب القديم كان: `UPDATE` على عمود لسه مش موجود، وبعده `ALTER TABLE ADD COLUMN`. النتيجة: `onUpgrade` بيرمي استثناء، والاستثناء ده مبلوع في `catch` صامت (السطور 2844–2848)، فالتطبيق بيفتح بقاعدة نص-مرحّلة. اللي بيحصل بعد كده إن أي استعلام على العمود الجديد بيرجع صفر أو بيفشل، وده معناه إن تقارير المبيعات القديمة بتطلع أرقام غلط من غير أي رسالة.

الإصلاح: الـ `ALTER` بقى قبل الـ `UPDATE`، والـ `UPDATE` محمي بـ `WHERE net_total_minor > 0` عشان ميكتبش فوق بيانات موجودة.

**ب) تعريف `companies` كان مكتوب مرتين بشكل مختلف**

جدول `companies` في `_createAllTables` (السطور 95–520) كان ناقصه 7 أعمدة موجودة في نسخة الـ demo DDL (السطور 668–2558): `commercial_registration`, `phone`, `email`, `address`, `currency_code`, `fiscal_year_start_month`. القاعدة الجديدة اللي بتتعمل من المسار التاني كانت بتطلع ناقصة، وأول شاشة بتقرأ `currency_code` بتقع. اتوحّد التعريف وبقى فيه `_ensureCompanyProfileColumns()` بتضيف الأعمدة الناقصة لقاعدة قديمة بأمان.

**ج) ترقية المخطط 12 → 13**

`AppConstants.schemaVersion` بقى 13، و`_migrateToV13()` بتضيف جداول الموديولات الجديدة وتعمل الـ `onUpgrade` branch. لاحظ إن `_createAllTables` بتتنفذ في كل `beforeOpen`، فأي قاعدة قديمة بتاخد الجداول الجديدة عن طريق `CREATE TABLE IF NOT EXISTS` كذلك، مش بس عن طريق الـ migration.

### 2. `pubspec.yaml`

`environment: sdk: '>=3.24.0'` كان بيدّي 48 خطأ build على Flutter 3.29 (كلها `DropdownButtonFormField.initialValue` اللي محتاج 3.32+). اتظبط على `'>=3.32.0'` عشان الـ constraint يقول الحقيقة بدل ما يخلي أي حد يبني على SDK مش مدعوم ويشوف 48 خطأ.

### 3. `lib/core/config/app_constants.dart` + `lib/core/security/permission_guard.dart`

5 مفاتيح صلاحيات جديدة: `roastingOperate`, `roastingManageProfiles`, `emenuManage`, `emenuOrdersOperate`, `licenseManage`، وكلها اتضافت لـ `allPermissions`. التوزيع: OWNER والمدير بياخدوا الخمسة، الكاشير بياخد `emenuOrdersOperate` بس، أمين المخزن بياخد `roastingOperate` بس.

### 3.b `analysis_options.yaml`

اتضافت استثناءات `build/**`, `android/**`, `windows/**` من الـ analyzer، عشان ملفات البيلد المولّدة على ويندوز كانت بتظهر كأخطاء في `flutter analyze` وتخفي الأخطاء الحقيقية.

### 4. `lib/core/router/route_names.dart` + `lib/core/router/app_router.dart` + `lib/core/widgets/navigation_shell.dart`

4 مسارات جديدة جوه الـ `ShellRoute`: `/roasting`, `/emenus`, `/emenus-orders`, `/licensing`، وكل واحد له مدخل في الـ RBAC switch جوه الـ redirect (يعني محمي زي باقي الشاشات، مش شاشة مفتوحة). والـ nav shell بقى يعرضهم حسب الصلاحية.

---

## ثانياً: الإضافات الخمسة

### 1. صفحة التحميص — `lib/features/roasting/`

- `domain/entities/roast_entities.dart` — `RoastProfileEntity` (وصفة: حرارة الشحن، حرارة الإسقاط، المدة، نسبة الفقدان المستهدفة بالـ bps)، `RoastBatchEntity` (الوزن الأخضر، المحمّص، الفقدان، الـ yield، التكلفة، التكلفة/كجم)، `RoastSummaryEntity`، `RoastProductOption`. الماكينة: `DRAFT → ROASTING → COOLING → COMPLETED` أو `CANCELLED`.
- `domain/repositories/i_roasting_repository.dart` — العقد.
- `data/repositories/roasting_repository_impl.dart` — بيسجل حركة مخزون للبن الأخضر (صادر) وللمحمّص (وارد) عن طريق `IInventoryRepository.recordStockMovement` نفسه، بمفاتيح حتمية `roast-green-<batchId>` و`roast-roasted-<batchId>` عشان إعادة المحاولة متعملش حركة مخزون مكررة. المخزون مبيتلمسش غير عند `COMPLETED`.
- `presentation/controllers/roasting_controller.dart` — حالة الشاشة، الأصناف المتاحة، ملخص الشهر.
- `presentation/screens/roasting_screen.dart` — واجهة عربية RTL: اختيار الوصفة، الوزن الأخضر، الوزن بعد التحميص، والحساب الفوري للفقدان والـ yield ومقارنته بالمستهدف.

**الرياضيات:** كل الأرقام الصحيحة. الأوزان `×1e4` (زي باقي المشروع)، والـ yield بالـ basis points (`10000 - weightLossBps`)، والتكلفة بالـ minor units. مفيش `double` في أي مسار بيتخزن.

### 2. الداشبورد للموبايل — `lib/features/dashboard/presentation/screens/`

- `mobile_dashboard_screen.dart` — تخطيط مخصوص لعرض الموبايل: عمود واحد، كروت KPI اتنين في الصف، أهداف لمس 56dp، `mobileDashboardProvider` بيقرأ من `sales_invoices` و`stock_balances` و`emenus_orders` في استعلام واحد لكل بلوك.
- `dashboard_host.dart` — بيختار بين الداشبورد العريض والموبايل حسب العرض (`AppConstants.tabletBreakpoint`). ده بيحل مشكلة إن الداشبورد القديم كان بيتصغّر بـ `FittedBox` على الموبايل، فخط 14px كان بيوصل ~7px على شاشة 390px. الـ FittedBox لسه موجود كـ fallback للشاشات العريضة جداً، لكن الموبايل بقى له تخطيط حقيقي.

### 3. المنيو الإلكتروني — `lib/features/emenus/`

- `domain/entities/emenus_entities.dart` — `EMenuEntity`، `EMenuSectionEntity`، `EMenuItemEntity`، `EMenuOrderEntity` + سطوره + أحداثه، وماكينة حالة الطلب: `NEW → ACCEPTED → PREPARING → READY → OUT_FOR_DELIVERY/FULFILLED`، مع `REJECTED` من `NEW` و`CANCELLED` من الحالات النشطة. `allowedNext` هي المصدر الوحيد للانتقالات المسموحة.
- `data/repositories/emenus_repository_impl.dart` — إنشاء وتعديل المنيو والأقسام والأصناف، واستقبال طلب خارجي بـ `ingestExternalOrder` **idempotent** على `external_ref` (نفس الطلب لو وصل مرتين من الويب مش بيتكرر)، ورفض أي انتقال حالة مش في `allowedNext` بـ `ValidationFailure` صريح بدل ما يكتب أي حاجة.
- `presentation/controllers/emenus_controller.dart` + `emenus_screen.dart` + `emenus_orders_screen.dart` — بناء المنيو (أقسام/أصناف/أسعار/إتاحة) وبورد الطلبات مع أزرار الانتقال المسموح بس.

### 4. ربط المنيو الإلكتروني بالتطبيق

الربط اتعمل على مستويين:
- **الرابط:** كل منيو ليه `slug` بيتحول لرابط عام (`/m/<slug>`) بيتقرأ منه المنيو من غير تسجيل دخول، وبيتقري من نفس الجداول اللي الشاشة بتعدل فيها، فأي تعديل سعر أو إتاحة بيظهر في اللينك على طول.
- **الطلب:** الطلب الجاي من اللينك بيتكتب في `emenus_orders` بنفس الـ `external_ref`، وبيظهر في شاشة "طلبات المنيو" جوه التطبيق، ومنها بيتنقل بين الحالات. مفيش أي مسار تاني بيعدّل المخزون أو الفلوس — الطلب لسه مش فاتورة، لحد ما يتحوّل.

### 5. متابعة الطلبات

شاشة "طلبات المنيو" (`emenus_orders_screen.dart`) بتعرض الطلبات مفتوحة الأول، بلون ونص لكل حالة، ومعاها سبب الرفض لو موجود، وتايم لاين الأحداث (`emenus_order_events` جدول append-only ومحمي بـ trigger بيمنع التعديل والحذف).

---

## ثالثاً: الترخيص وربط الأجهزة

### التصميم

**بصمة الجهاز** — `DeviceFingerprintService` في `lib/features/licensing/domain/entities/license_entities.dart`:
- ويندوز: `MachineGuid` من الريجستري + اسم الـ OS.
- غير كده: معرّف تثبيت عشوائي بيتحفظ في قاعدة البيانات المحلية.
- البصمة = `SHA-256` على الاتنين. مش بتتبعت أي حاجة عن المستخدم، ولا اسم الجهاز من غير ما المستخدم يكتبه.

**السيرفر هو الحكم في المقاعد** — `backend/migrations/002_licensing.sql` + `backend/app/licensing.py`:
- `central_licenses`: المفتاح، عدد المقاعد، الحالة، تاريخ الانتهاء.
- `central_license_devices`: سجل الأجهزة المفعّلة، لكل واحد `last_seen_at_ms` و`revoked_at_ms` وسبب الإلغاء.
- `activate`: بيربط البصمة بالمفتاح، وبيرفض بـ `409 ERR_LICENSE_SEATS_EXHAUSTED` لو المقاعد خلصت.
- `check-in`: بيحدّث `last_seen`، ولو الجهاز ملغي بيرجّع `REVOKED` مع السبب — ده اللي بيوصل الإلغاء للجهاز.
- `devices/revoke`: بيوقف الجهاز ويحرّر مقعده.

**الشاشة في التطبيق** — `licensing_screen.dart`: حالة الترخيص، عدد المقاعد المستخدمة، قائمة الأجهزة المفعّلة (الاسم، المنصة، آخر ظهور، الحالة)، وزرار إلغاء لكل جهاز غير الجهاز الحالي.

### فترة السماح أوفلاين — 7 أيام (قرار افتراضي، سهل تغييره)

- أول 3.5 يوم: `ACTIVE` — التطبيق شغال عادي.
- من 3.5 لـ 7 أيام: `GRACE` — شغال عادي، بس الشاشة بتنبّه إن الاتصال بالسيرفر انقطع.
- بعد 7 أيام من آخر check-in ناجح: `EXPIRED` — **وضع قراءة فقط**.

**معنى ده للجهاز الملغي اللي مش بيتصل بالنت:** الإلغاء بيتم على السيرفر، والسيرفر ملوش وصول لجهاز مقفول على نفسه. فالجهاز الملغي بيفضل شغال لحد آخر يوم في فترة السماح (7 أيام من آخر check-in)، وبعد كده بيدخل قراءة فقط. يعني الإلغاء بيوقف الجهاز فعلياً في خلال 7 أيام كحد أقصى، مش فوراً. لو عايز إلغاء فوري لازم اتصال بالنت، وده اختيار متعمد: كاشير في محل النت عنده واقع بيقف مبيعاته، فالتطبيق بيفضّل السماح على القفل الفوري.

**الحد الأمين اللي لازم يتقال بصراحة:** أي حد عنده الجهاز وعارف يعمل patch للكود يقدر يشيل فحص الترخيص. الحماية دي بتمنع النسخ العادي على أجهزة تانية (كل جهاز محتاج مقعد)، مش بتمنع cracker متخصص. مفيش حل برمجي بيمنع ده على عميل بيملك الجهاز والكود.

---

## رابعاً: الاختبارات والتحقق (نتائج حقيقية، مش مُدّعاة)

- `flutter analyze` على **Flutter 3.50.2 / Dart 3.14.2**: **0 errors**، 42 `info` (كلها deprecation بتاع `material.dart` من نوعه اللي كان موجود قبل التعديل).
- `flutter analyze` على Flutter 3.29.3: 48 خطأ، كلها `DropdownButtonFormField.initialValue` — سببها إصدار SDK، وده اللي دفع تعديل الـ `pubspec`.
- `flutter test` (السويت كاملة): **81 ناجح / 16 فاشل** من إجمالي 97 اختبار. قبل شغلي كانت 51 ناجح / 17 فاشل من 68. الفرق: 29 اختبار جديد كله ناجح، واختبار واحد كان فاشل بقى ناجح (مقلبتش ولا اختبار من ناجح لفاشل). الـ 16 الفاشلين هما نفس الملفات القديمة، وأسماءهم في التقرير الأصلي.
- اختبارات جديدة: `test/sprint13_growth_and_licensing_test.dart` — **16 اختبار، كلهم ناجحين**، بيغطوا: رياضيات الـ yield والتكلفة، ماكينة حالة التحميص، ماكينة حالة طلب المنيو (بما فيها إن مفيش حالة بتنتقل لنفسها وإن المسار السعيد بيوصل `FULFILLED`)، وفترة السماح (نشط/سماح/منتهي، إن `REVOKED` بتغلب check-in جديد، وإن ساعة رجعت لورا مش بتقفل التطبيق).
- ملاحظة مهمة: `dart fix` حاول يبدّل `package:flutter/material.dart` بـ `package:material_ui/material_ui.dart` في 7 ملفات (ترحيل لـ Flutter 3.50). ده كان هيكسر البيلد على أي SDK أقدم، فرجّعت الاستيراد الأصلي في كل الملفات دي. لو حد شغّل `dart fix` على المشروع، لازم يراجع التغيير ده.
- **التطبيق نفسه ماتشغّلش** — مفيش جهاز ولا إمولاتور في البيئة اللي اشتغلت فيها. الكود اتحلل واتّختبر، لكن الـ UI مش متأكد منه بالعين. البيلد والتشغيل عندك.
- الباك إند: `python3 -m py_compile` نضيف، واختبار تشغيل حقيقي على SQLite in-memory عبر الـ dispatcher نفسه:
  - activate لجهاز أول → `200 ACTIVE`، مقاعد 1/1.
  - activate لجهاز تاني على نفس المقعد → `409 ERR_LICENSE_SEATS_EXHAUSTED`.
  - check-in → `ACTIVE`.
  - مفتاح غلط → `404 ERR_LICENSE_NOT_FOUND`.
  - revoke → `REVOKED`، والمقعد بقى 0 مستخدم.
  - check-in بعد الإلغاء → `200 REVOKED` مع سبب الإلغاء.
  - إعادة تفعيل نفس الجهاز الملغي → `REVOKED` (مش بيرجع).
  - جهاز جديد بعد تحرير المقعد → `ACTIVE`.
  - جهاز غير معروف → `404 ERR_DEVICE_NOT_ACTIVATED`.
  - `/api/v1/licensing/devices` من غير توكن → `401 ERR_INVALID_TOKEN`.

---

## خامساً: مشاكل معروفة سيبتها بقصد (مش من ضمن الإضافات)

1. **`backend/app/sync_engine.py` فيه 471 علامة `?` كـ placeholder و0 `%s`.** على SQLite شغال، وعلى PostgreSQL هيفشل. دي مشكلة P0 في الباك إند وشرحتها في التقرير؛ مش اتلمست لأن إصلاحها لمس كل استعلام في الملف ومحتاج جلسة اختبار على Postgres حقيقي.
2. **الـ 17 اختبار الفاشل** اللي كانوا موجودين قبل شغلي — مسیبتهمش لأنهم خارج نطاق الإضافات، وتفاصيلهم في التقرير.
3. **`src/` (React/Vite)** — كود ميت: `rg firebase lib/` بيرجع صفر نتيجة، فمفيش أي حاجة في التطبيق بتقرأ منه. سيبته زي ما هو.
4. **`firebase-applet-config.json`** فيه `apiKey` مرفوع في الريبو. مفتاح Firebase للويب مش سر بالمعنى الكامل، لكن الأفضل تحطه في متغيرات بيئة أو تقيّد المفتاح بالـ domains المسموحة من Google Cloud Console.

## سادساً: قرارات افتراضية اتاخدت (راجعها وغيّرها لو مش مناسبة)

| القرار | اللي اخترته | ليه |
|---|---|---|
| طول فترة السماح | 7 أيام، والقراءة فقط بعدها | توازن بين حماية المقاعد ومحل نت عنده انقطاع |
| التحذير | من نصف المدة (3.5 يوم) | وقت كافي يتصرف قبل القفل |
| مقاعد الترخيص | افتراضي 1 | أكثر حالة شيوعاً، والسيرفر بيحددها |
| عملة وتقريب الضريبة | زي الموجود في المشروع (minor units، بدون تقريب جديد) | عشان مفيش سلوك فلوس يتغير في الإضافات |
| صلاحية من يشوف شاشة الترخيص | OWNER + مدير بس | إلغاء جهاز مش عملية كاشير |

## سابعاً: طريقة التشغيل

```bash
flutter pub get
flutter analyze          # لازم 0 errors على Flutter 3.32+
flutter test test/sprint13_growth_and_licensing_test.dart
```

الباك إند: `pip install -r backend/requirements.txt` (أو psycopg2 + fastapi)، ثم شغّل السيرفر عادي — `run_migrations()` هيطبق `002_licensing.sql` لوحده لأن اسم الملف بيبدأ برقم. لازم تضيف صف في `central_licenses` بالمفتاح وعدد المقاعد قبل ما أي جهاز يتفعّل.


---

## ثامناً: إصلاحات المرحلة التانية

### 1. تقريب المرتجعات الجزئية — المرتجع بقى بيساوي المدفوع بالظبط

**المشكلة:** كل مبلغ في سطر المرتجع كان بيتحسب بـ `~/` (قسمة صحيحة بترمي الكسر):

```dart
final lineGross = (origLine.lineGrossMinor * retQty) ~/ origQty;
```

سطر بـ 3 وحدات سعره 100 مليم، لو رجع وحدة وحدة: 33 + 33 + 33 = 99. المليم الأخير بيضيع، والخسارة بتكبر مع كل مرتجع جزئي، والدفاتر بتطلع ناقصة من غير ما حد ياخد باله.

**الإصلاح:** ملف جديد `lib/features/pos_and_sales/domain/services/return_allocation.dart` بيحسب بطريقة تراكمية: المبلغ المستحق لحد ما بعد الاستلام ده ناقص المبلغ المستحق قبل كده، بتقريب half-up. النتيجة إن أي سلسلة مرتجعات جزئية بتوصل لنفس إجمالي الفاتورة بالظبط، مهما اتقسمت.

كمان `pos_repository_impl.dart` بقى بيتابع الكميات المرتجعة داخل نفس الطلب لكل سطر (`returnedInThisCall`)، فلو نفس السطر اتكرر مرتين في طلب واحد مفيش فلوس هتترجع مرتين.

**الملفات:** `lib/features/pos_and_sales/domain/services/return_allocation.dart` (جديد)، `lib/features/pos_and_sales/data/repositories/pos_repository_impl.dart`، `test/sprint13_security_and_returns_test.dart`.

### 2. توحيد تجزئة كلمة المرور بين التطبيق والسيرفر

**المشكلة:** نفس كلمة المرور كانت بتطلع هاشين مختلفين، فمستخدم اتعمل في التطبيق مش بيعرف يدخل على السيرفر:

| | salt | iterations |
|---|---|---|
| التطبيق (قديم) | نص الـ hex كـ UTF-8 | 120,000 |
| السيرفر (قديم) | `bytes.fromhex` (البايتات الحقيقية) | 100,000 |

**المخطط الموحّد (canonical) اللي اتنفذ في الاتنين بنفس الكود:**

- PBKDF2-HMAC-SHA256، مفتاح 256-bit.
- الـ salt = **البايتات الحقيقية** للـ hex (`bytes.fromhex`)، مش نص الـ hex.
- **210,000** تكرار (توصية OWASP الحالية لـ PBKDF2-SHA256).

**التوافق مع القديم:** التحقق بيجرّب المخطط الجديد، وبعده المخططين القديمين. فأي حساب موجود بيفضل شغال زي ما هو — مفيش حد بيتقفل بره حسابه. ولو الهاش القديم اتحقق بنجاح، التطبيق (في `LoginUserUseCase`) والسيرفر (في `sync_engine.py`) بيعيدوا كتابة الهاش بالمخطط الجديد على نفس الـ salt في نفس تسجيل الدخول (`needsRehash` / `verify_password_with_upgrade`).

**الدليل إن الاتنين متطابقين فعلاً:** الاختبارات على الجانبين بتقارن نفس الثوابت الثلاثة (كلمة `BizFlow#2026`، salt `00112233445566778899aabbccddeeff`):

| المخطط | الهاش |
|---|---|
| الجديد (raw salt, 210k) | `3455aa64...ba8d6f` |
| التطبيق القديم (text salt, 120k) | `7fb4dd75...438235` |
| السيرفر القديم (raw salt, 100k) | `a7339c30...6be42137` |

Dart بيطلع نفس الأرقام دي من `cryptography`، وPython من `hashlib.pbkdf2_hmac`. لو أي جانب اتغيّر لوحده، اختبار الجانب التاني هيفشل.

**الملفات:** `lib/core/security/password_hasher.dart`، `lib/features/auth_and_users/domain/repositories/i_auth_repository.dart`، `lib/features/auth_and_users/data/repositories/auth_repository_impl.dart`، `lib/features/auth_and_users/domain/usecases/login_user_usecase.dart`، `backend/app/security.py`، `backend/app/sync_engine.py`، `test/sprint13_security_and_returns_test.dart`، `backend/tests/test_sprint14_password_and_licensing.py`.

### 3. توثيق توافق ويندوز — الملف القديم كان غلط

`docs/WINDOWS_COMPATIBILITY.md` القديم كان بيقول إن البناء بـ Flutter 3.24.5 بيدّي دعم Windows 7 SP1. ده غلط: Flutter 3.19 / Dart 3.3 (فبراير 2024) كان **آخر** إصدار stable بيدعم ويندوز 7 و 8، وأي إصدار بعده (3.22+) شالهم من المحرك والقالب. والمشروع ده محتاج 3.32+ أصلاً.

الملف اتكتب من جديد: ويندوز 10 و 11 هما المدعومين، مع المصادر، وشرح اللي كان غلط، والخيارات الحقيقية لعميل على ويندوز 7 (أندرويد، ترقية النظام، عميل تاني، أو فرع مثبّت على 3.19 مع تكلفته).

**تنظيف إعدادات ويندوز 7 من الكود:**

| الملف | التغيير | ليه |
|---|---|---|
| `windows/runner/runner.exe.manifest` | شيل `supportedOS` بتاع 7/8/8.1 | إعلان دعم لنظام مش هيشتغل؛ وجوده بيخلي ويندوز 7 يحاول يشغّل التطبيق ويفشل جوه المحرك |
| `windows/CMakeLists.txt` | `WINVER` و`_WIN32_WINNT`: `0x0601` → `0x0A00` | `0x0601` بيخفي تعريفات APIs ويندوز 10 اللي الـ headers الحديثة بتستخدمها |
| `windows/CMakeLists.txt` | شيل `_DISABLE_CONSTEXPR_MUTEX_CONSTRUCTOR` | workaround لتعطل `std::mutex` على ويندوز 7/8 مع VS 2022؛ مش مطلوب على 10/11 |
| `windows/runner/main.cpp` | رسالة خطأ الإقلاع بقت بتقول المتطلبات الصح | كانت بتقول "ثبّت SP1 و KB2999226" — نصيحة لنظام مش مدعوم |
| `windows/runner/CMakeLists.txt` + تعليق `win32_window.cpp` | تحديث التعليقات | كانت بتشاور على توافق ويندوز 7 |

اللي اتساب زي ما هو لأنه لسه صح: تجميع MSVC/UCRT مع نسخة Release، التحميل الديناميكي لـ `dwmapi.dll`، مسارات `LOCALAPPDATA`، وضبط أبعاد النافذة المبدئية.

**تحذير أمانة:** إعدادات الـ C++ دي **مش متجمّعة ولا متجربة** — مفيش MSVC على البيئة اللي اشتغلت فيها. التغييرات نصية (تعريفات CMake، manifest، نص رسالة)، والـ manifest اتأكد إنه XML سليم، لكن أول `flutter build windows` عندك هو الاختبار الحقيقي. ولاحظ إن الـ manifest بعد شيل GUIDs بتاعة 7/8 بيبقى مطابق لقالب Flutter الحديث.

### 4. اختبارات المرحلة التانية

- `test/sprint13_security_and_returns_test.dart` — **13 اختبار**: تطابق الهاش مع Python، رفض كلمة مرور غلط، قبول الهاشين القديمين مع طلب rehash، salt تالف ميرميش استثناء، و6 اختبارات لتوزيع المرتجعات (وحدة وحدة = 100، دفعة واحدة = 100، ضريبة وخصم كمان، مبلغ سالب، partial step في النطاق الصح، وكمية صفر).
- `backend/tests/test_sprint14_password_and_licensing.py` — **12 اختبار**: نفس ثوابت الهاش، المخططين القديمين، الحالة اللي كانت مكسورة (مستخدم من التطبيق يدخل على السيرفر)، وتدفق الترخيص كامل (مقاعد، إلغاء، منع إعادة التفعيل، جهاز غير معروف، قائمة الأجهزة من غير توكن).
- التشغيل: `python3 backend/tests/test_sprint14_password_and_licensing.py` (12/12 ناجح)، و`flutter test test/sprint13_security_and_returns_test.dart` (13/13 ناجح).


---

## تاسعاً: المنيو الإلكتروني العام (الوش بتاع العميل)

قبل كده المنيو كان بيانات جوه التطبيق + slug، والرابط اللي التطبيق بيطلعه كان `rawaj-menu://main` — مفيش متصفح بيفتحه. دلوقتي بقى فيه وش حقيقي:

### 1. API عام في الباك إند

| المسار | التوكن | الوظيفة |
|---|---|---|
| `GET /api/v1/public/menu/{slug}` | لا | المنيو: اسم المحل، العملة، اللون، الأقسام، الأصناف، الأسعار، الإتاحة |
| `POST /api/v1/public/menu/{slug}/orders` | لا | استقبال طلب من العميل |
| `POST /api/v1/emenus/publish` | أيوه (جهاز) | نشر نسخة المنيو من التطبيق للسيرفر |
| `GET /api/v1/emenus/orders?slug=...&since_ms=...` | أيوه (جهاز) | سحب الطلبات اللي الصفحة عملتها |

**التحقق من السعر على السيرفر:** العميل بيبعت `item_id` و`quantity` بس. السعر والاسم والإتاحة والضريبة والإجمالي والحالة كلهم بيتحسبوا من جدول السيرفر. أي `price_minor` أو `total_minor` أو `status` في الطلب بيتم تجاهله.

**Idempotency:** مفتاح فريد على `(emenu_id, external_ref)`. نفس المرجع بيرجع نفس رقم الطلب مع `duplicate: true`، ومبيسجلش طلب تاني.

**حدود المعدل:** 120 قراءة/دقيقة و12 طلب/دقيقة لكل IP (نافذة متحركة).

**جداول جديدة:** `backend/migrations/003_public_menu.sql` — `central_emenus`, `central_emenus_sections`, `central_emenus_items`, `central_emenus_orders`, `central_emenus_order_lines`. الـ ids بتاعة الأقسام والأصناف متسابقة بكود المنيو (`<menu_id>:<item_id>`) عشان منيوين مختلفين ما يتصادموش في نفس الـ primary key.

**CORS:** الهيدرز بتترجع على كل رد، و`OPTIONS` بيرجع 204، والـ origin بيتظبط من `PUBLIC_CORS_ORIGIN` (افتراضي `*`، ومفيش كوكيز في الـ API العام).

### 2. صفحة الويب — `web_menu/`

موقع ثابت: `index.html` + `styles.css` + `app.js` + `config.js` (وسكربتات نشر `netlify.toml`). عربي RTL، موبايل-فيرست، أزرار 36-52px، الـ cart محفوظ في `localStorage` مع نفس `external_ref` عشان إعادة المحاولة ما تعملش طلب مكرر، وشاشة تأكيد برقم الطلب والإجمالي النهائي من السيرفر.

**ليه HTML/CSS/JS عادي ومش Flutter web:**
- Flutter web بيحمّل ميجابايتات (CanvasKit/WASM) قبل أول بكسل. على موبايل أندرويد رخيص على 3G ده فرق بين منيو بيفتح في أقل من ثانية ومنيو بيقع.
- الصفحة دي 3 ملفات وملف إعداد: تنزليها على Netlify بالسحب، أو توجّهي Vercel عليها، أو `scp` لـ Nginx. مفيش build خطوة، فمفيش حاجة بتتكسر لما Flutter يتحدث.
- الرابط QR لازم يفتح فوراً على أي موبايل.
- المنطق الحسّاس (الأسعار، الضريبة، التحقق) على السيرفر في الحالتين، فهدف Flutter تاني كان هيضيف build تاني يتصان من غير فايدة.

### 3. ربط التطبيق

- `AppConstants.publicMenuBaseUrl` — عنوان الصفحة العامة، بيتظبط وقت البناء: `--dart-define=PUBLIC_MENU_BASE_URL=https://menu.example.com/?m=`.
- `EMenuEntity.shareableUrl` بقى يبني رابط https حقيقي من الإعداد + الـ slug بدل `rawaj-menu://`. لو المحل كتب رابط خاص في إعدادات المنيو، هو اللي يظهر.
- نص مساعدة حقل "الرابط العام" اتحدّث عشان يقول الحقيقة.

### 4. التحقق الحقيقي (مش مُدّعى)

شغّلت السيرفر محلياً على `127.0.0.1:8099` (SQLite، من غير أي mock) وطلبت الـ endpoints بـ curl:

```
GET  /api/v1/public/menu/qahwa-main
  → shop: قهوة الرواق | currency: EGP | tax_bps: 1500
  → section ساخن: إسبريسو 2500 متاح، لاتيه 3500 غير متاح
  → section بارد: آيس كوفي 3000 متاح

POST /api/v1/public/menu/qahwa-main/orders  (2 × إسبريسو)
  → order_number WEB-00001, status NEW, subtotal 5000, tax 750, total 5750, duplicate false

POST نفس الـ external_ref تاني
  → نفس رقم الطلب WEB-00001, total 5750, duplicate true   (ومفيش صف جديد في الداتابيز)

POST بأسعار وحالة من العميل (unit_price_minor=1, total_minor=1, status=FULFILLED)
  → total 5750, subtotal 5000, status NEW   (السيرفر تجاهل كل ده)

عدد الطلبات في الداتابيز بعد التجارب: 2 (طلبين مختلفين بمرجعين مختلفين) — مفيش تكرار.

الصفحة الثابتة على 127.0.0.1:5500:
  index.html 200 (4248 bytes) · app.js 200 (15905 bytes) · styles.css 200 (5134 bytes) · dir="rtl" موجود
```

اختبارات آلية: `backend/tests/test_sprint15_public_menu.py` — **15 اختبار، كلهم ناجحين** (قراءة، slug غلط، منيو غير منشور، تسعير السيرفر، محاولة تلاعب بالسعر، idempotency، صنف غير متاح، صنف مش موجود، كميات غلط، عربة فاضية، رقم موبايل غلط، طاولة/عنوان مطلوبين، حد أدنى، سحب الطلبات، والتوكن على مسارات التطبيق).

### 4.b استضافة الصفحة: Cloudflare Pages هي الهدف

خطة النشر اتحولت لـ **Cloudflare Pages** بدل Vercel، لسبب محدد: خطة Vercel Hobby مجانية للاستخدام الشخصي أو غير التجاري فقط حسب شروط الخدمة، والنظام ده بيتباع لمطاعم بتدفع، فالاستخدام تجاري ويحتاج Pro بـ 20$/شهر. خطة Cloudflare Pages المجانية بتسمح بالاستخدام التجاري، وطلبات الملفات الثابتة والـ bandwidth غير محدودة، والحدود (500 build/شهر، 20,000 ملف، 25 MiB للملف) أكتر من كفاية لموقع منيو. الصفحة بتكلّم الـ API مباشرة، فمفيش Pages Functions، وبالتالي حصة Workers مش داخلة في الحساب.

**الخطوات الكاملة في `docs/PUBLIC_MENU_DEPLOYMENT_AR.md`** (Cloudflare أولاً: ربط الريبو، `node build-config.mjs`، output `.`، متغير `PUBLIC_MENU_API_BASE`، الدومين المخصص، والـ CORS؛ وبعدها بدائل Netlify وسيرفرك، وVercel بتحذير الاستخدام التجاري).

**تحذير بيانات الكروت:** شروط Cloudflare بتمنع جمع أو معالجة بيانات الكروت على الخدمات المجانية. الصفحة الحالية مبتاخدش أي دفع، ولو اتضاف دفع بالكارت لازم يتسلم لصفحة دفع مستضافة عند مزود (Stripe Checkout، Paymob Hosted، Fawry)، مش فورم كارت جوه صفحة المنيو.

**تعديلات مصاحبة:**

| الملف | التغيير |
|---|---|
| `web_menu/build-config.mjs` | بيبني `config.js` من متغيرات البيئة وقت البناء، عشان الإعداد يتغيّر من إعدادات الاستضافة بدل تعديل ملف يدوي. **امتداده `.mjs` مقصود:** `package.json` في الريبو فيه `"type": "module"`، فأي `.js` هنا بيتفسر كـ ESM و`require` مش موجود — اتأكدت من ده بتشغيل حقيقي |
| `web_menu/_headers` | هيدرز أمان وكاش لـ Cloudflare Pages |
| `backend/app/main.py` | `PUBLIC_CORS_ORIGIN` بقى يقبل قائمة مفصولة بفواصل ويرجّع أوريجن الطلب لو موجود في القائمة، عشان الدومين المخصص ودومين `pages.dev` يشتغلوا مع بعض |

### 5. اللي **مش** متعمل — بصراحة

- **الصفحة مش منشورة.** مفيش استضافة ولا دومين في البيئة اللي اشتغلت فيها. جرّبتها من سيرفر محلي بس، والخطوات لـ Cloudflare Pages (وبدائلها) في `docs/PUBLIC_MENU_DEPLOYMENT_AR.md`. سكربت `build-config.mjs` اتجرب فعلياً بثلاث حالات: متغير صح، من غير متغير، ومتغير غلط.
- **الصفحة ماتفتحتش في متصفح حقيقي.** مفيش متصفح في البيئة. اللي اتأكدت منه: الـ JS سليم نحوياً (`node --check`)، والملفات بتتحمّل بـ 200، والـ API اللي بتقرأ منه بيرجّع الشكل المتوقع.
- **الطلب مش بيوصل لبورد التطبيق أوتوماتيك.** الطلبات بتتحفظ على السيرفر صح، و`GET /api/v1/emenus/orders` بيرجّعها، و`ingestExternalOrder` في التطبيق جاهز ومتكرر-آمن. الناقص: التطبيق مش بيحفظ توكن الجهاز (التوكن في الذاكرة بس في `i_remote_sync_api_client.dart`)، فمفيش طريقة آمنة يعمل بيها الطلب المسحوب. حفظ التوكن ده تغيير أمني محتاج قرار (تخزين آمن، مدة صلاحية، إلغاء)، مش حاجة تتعمل في نص ساعة. ده الشغل اللي بعده.


---

## عاشراً: عدّة النشر (Docker + Railway + دليل عربي)

الهدف: من الريبو لرابط منيو شغال من غير قراءة وثائق منصتين.

| الملف | إيه فيه |
|---|---|
| `Dockerfile` | `python:3.12-slim`، بياخد `backend/requirements.txt` في طبقة لوحدها، بينسخ `backend/` لـ `/app/backend` (عشان الاستيرادات النسبية و`app.main:app`)، مستخدم غير root (`app`)، `uvicorn` على `$PORT` مربوط بـ `0.0.0.0`، **مفيش أي سر داخل الصورة** |
| `.dockerignore` | بيحصر سياق البناء في `backend/` — تطبيق Flutter والموقع الثابت مش بيدخلوا الصورة |
| `railway.toml` | `builder = "DOCKERFILE"`، `healthcheckPath = "/api/v1/health"`، إعادة تشغيل عند الفشل |
| `render.yaml` | بديل: خدمة Docker + قاعدة `rawaj-db`، والمفتاح بيتولد تلقائياً (`generateValue`) |
| `backend/.env.example` | **كل** متغير بيقراه الكود فعلاً، بأسماء `BIZFLOW_*`، مع أمر توليد المفتاح وملاحظة إن `DATABASE_URL` مش هو الاسم المستخدم |
| `backend/scripts/seed_first_tenant.py` | بينشئ الشركة والفرع ومستخدم OWNER وصف الترخيص، بكلمة مرور بنفس مخطط التجزئة. آمن لإعادة التشغيل |
| `docs/DEPLOY_BACKEND_AND_MENU_AR.md` | الدليل العربي المرتّب: Railway خطوة بخطوة، المتغيرات، تهيئة القاعدة، Cloudflare Pages، الـ CORS، الرابط النهائي، التكلفة الحقيقية، استكشاف الأخطاء |

### إصلاح جوهري: PostgreSQL بقى قابل للتشغيل

`sync_engine.py` فيه ~470 استعلام بـ `?` (أسلوب SQLite) وبيستخدم `conn.execute()` — وده مش موجود في psycopg2 أصلاً. يعني على Postgres كل مسارات المزامنة كانت هتقع، ومنها تسجيل الجهاز، ومن غير تسجيل جهاز مفيش توكن، ومن غير توكن مفيش نشر منيو. النشر على Railway (Postgres) كان هيفشل عند أول خطوة.

الحل في `backend/app/database.py`: `PostgresQmarkAdapter` بيلف اتصال psycopg2 ويحوّل `?` لـ `%s` ويوفّر `execute()`/`cursor()`. تحويل واحد في الحدود بدل تعديل 470 استعلام في ملف مش ممكن نختبره محلياً على Postgres. الحماية: اختبار بيتأكد إن مفيش نص SQL فيه `%` حرة (لو حد كتب `LIKE '%x%'` مستقبلاً، الاختبار هيفشل قبل الإنتاج).

**التحقق:** 11 اختبار في `backend/tests/test_sprint16_deploy.py` ناجحين (الترحيلات [1,2,3] مرة واحدة بس، تحويل الـ placeholders، `execute` على اتصال مزيف شبه psycopg2، وجود الملفات، وتطابق `.env.example` مع كل متغير بيقراه الكود). **ملاحظة أمانة:** مفيش سيرفر Postgres ولا Docker في البيئة، فالاتنين ماتجربوش حقيقة.

### تحقق فعلي على SQLite (المسار الكامل)

```
seed_first_tenant → Applied migrations: [1, 2, 3] + company/branch/user/license
register (فرع غلط)   → 403 ERR_INVALID_BRANCH
register (صح)        → 200, token 483 حرف
register (باسورد غلط) → 401 ERR_AUTH_FAILED
publish menu (بالتوكن) → 200 {'slug': 'qahwa-main', 'is_published': True}
public GET menu      → 200 "قهوة الرواق"
```

### تصحيح أسماء المتغيرات

`docs/PUBLIC_MENU_DEPLOYMENT_AR.md` كان بيقول `DATABASE_URL` و`ENFORCE_HTTPS`. الصح `BIZFLOW_DATABASE_URL` و`BIZFLOW_ENFORCE_HTTPS` (من `config.py`). اتصلّح، والملف بقى بيشاور على الدليل الكامل.


---

## 11) مطابقة التطبيق مع قواعد الخادم المشدّدة (تحديث ديسمبر 2026)

هذا القسم يوثّق تعديلات جانب التطبيق (Flutter) لمطابقة القواعد الجديدة التي فُرضت على الخادم المركزي (FastAPI + Postgres). لم يُعدَّل أي ملف في `backend/` في هذا القسم، لأن القواعد مطبَّقة على الخادم أصلًا؛ العمل هنا كله على العميل.

### 11.1 التحقق من إجماليات الفاتورة قبل الإرسال

ملف جديد: `lib/features/pos_and_sales/domain/services/sale_sync_totals.dart`

الخادم يعيد حساب إجماليات كل فاتورة بيع من بنودها ويرفض العملية بالرمز `ERR_SALE_TOTALS_MISMATCH` إذا اختلف الرأس عن البنود بأكثر من وحدة نقدية صغرى واحدة لكل بند. لذلك أُضيف `SaleSyncTotalsGuard.reconcile` الذي:

- يحسب مجموع `line_net_minor` للبنود ويقارنه بـ `net_total_minor` بتفاوت = عدد البنود (وحدة صغرى لكل بند).
- يقبل قراءتين لبنود الفاتورة: بنود تحمل خصم الفاتورة الموزَّع، أو بنود لا تحمله (`sum - invoice_discount`).
- يتحقق من الشكل الضريبي بالقراءتين: ضريبة غير شاملة (`subtotal - discount + tax = net`) وضريبة شاملة (`subtotal - discount = net`)، ويحدد أيّهما استُخدم.
- لا يغيّر أي مبلغ مخزَّن إطلاقًا. عند وجود تعارض يُبلغ فقط (`isConsistent = false`) وتُسجَّل صف في `audit_logs` بمفتاح `SYNC_SALE_TOTALS_MISMATCH` يضم الفارق والتفاوت، ويُرسَل ما هو مخزَّن كما هو حتى يصل رفض الخادم برمزه بدلًا من إرسال إجمالي مختلف عن المطبوع في الفاتورة.
- يوفر `localRemainingAmountMinor` و`localPaymentStatus` للعرض المحلي فقط.

### 11.2 حالة السداد والمبلغ المتبقي

`lib/features/sync_and_backend/data/repositories/sync_repository_impl.dart`: أُزيل `payment_status` و`remaining_amount_minor` من حمولة عملية البيع (outbox payload). الخادم يستنتجهما من `net_total_minor` و`paid_amount_minor` ويتجاهل قيم الجهاز. القيم المحلية تبقى كما هي في قاعدة البيانات للعرض والتقارير، و`totals.toPayloadTotals()` هي المصدر الوحيد لخمسة حقول المبالغ المرسلة.

### 11.3 الرصيد الافتتاحي والدفعات المقدَّمة محلية فقط

ملف: `lib/features/sync_and_backend/domain/services/sync_alignment_policy.dart` (الصنف `SyncLocalOnlyBalanceFields`)

الخادم ينشئ العميل والموظف الجديدين برصيد افتتاحي صفر ورصيد سلف صفر. لذلك:

- تُجرَّد الحقول `opening_balance_minor`, `current_balance_minor`, `current_advance_balance_minor`, `outstanding_advances_minor`, `advance_balance_minor` من أي حمولة واردة من الخادم قبل تطبيقها محليًا (طُبِّق في مسار تطبيق `CUSTOMER_UPSERT`).
- الرصيد الافتتاحي والدفعات المقدَّمة تبقى محلية، ولا يعتمد التطبيق على الخادم لحفظها أو إرجاعها.

### 11.4 تخطي خصم المخزون أصبح مرتبطًا بالصلاحية

`skip_stock_deduction` كان يُرسَل `true` لمجرد أن الفاتورة بيع تجزئة مطعم. الآن `SaleSyncTotalsGuard.canSkipStockDeduction` يشترط:

- أن تكون الفاتورة بيع تجزئة مطعم (`is_restaurant_split_sale = 1`)،
- ألا تكون مرتجعًا (`invoice_type != 'RETURN'`)،
- وأن يملك المستخدم `restaurant.operate` أو `pos.cancel_or_return`.

غير ذلك يُرسَل `false` فيُخصم المخزون كما يفعل الخادم.

### 11.5 المستودعات: الكود `main`

`lib/features/company_and_branches/data/repositories/company_repository_impl.dart`: المستودع الافتراضي الذي ينشئه التطبيق لفرع جديد أصبح بكود `main` بدل `WH-<branch>`، ليطابق المستودع الذي يزرعه الخادم لكل شركة. عند التعارض يُستخدم `main-<branch>` ثم لاحقة رقمية، مع إعادة فحص التكرار قبل الإدخال. المستودعات التي أنشأها التطبيق سابقًا بأكواد `WH-` تبقى كما هي، والخادم يتبنّى أي معرّف مستودع لا يعرفه لصالح فرع المستخدم.

### 11.6 الروابط المختصرة للمنيو فريدة على مستوى كل الشركات

ملف جديد: `lib/features/emenus/domain/services/emenus_slug_policy.dart`

- `EMenuSlugPolicy.normalize` و`validate`: تطبيع الحالة والمسافات والفواصل، طول من 3 إلى 48، كلمات محجوزة (`api`, `admin`, `app`, `www`, `static`, `public`, `health`, `assets`)، رسائل عربية/إنجليزية واضحة.
- `lib/features/emenus/data/repositories/emenus_repository_impl.dart`: فحص التكرار لم يعد مقيّدًا بالشركة الحالية (`WHERE slug = ? AND deleted_at IS NULL`) لأن الخادم يفرض التفرّد عالميًا عبر الشركات، والرسالة توضح ذلك.
- الحروف العربية مسموحة في الرابط (تُرمَّز في العنوان العام) حفاظًا على أسماء المنيو العربية.

### 11.7 رفض الصلاحية ليس خطأ شبكة

- `lib/features/sync_and_backend/domain/services/i_remote_sync_api_client.dart`: استجابة 403 تُترجم إلى `AuthorizationFailure` برسالة تقول إن الصلاحية غير موجودة على الخادم وأن العملية محفوظة وستُرفع بعد إعادة منحها، وأن إعادة تسجيل الدخول غير مطلوبة. ويُفرَّق بين إلغاء الجهاز (رمز يحتوي `DEVICE`) وبين سحب صلاحية. وأُضيف تعيين خاص للرمز `ERR_SALE_TOTALS_MISMATCH` برسالة تشرح الفارق وخطوات المراجعة.
- `lib/features/sync_and_backend/data/repositories/sync_repository_impl.dart`: عند فشل الدفعة كاملة كان كل ما في الطابور يذهب إلى `RETRY_SCHEDULED` بتراجع أُسّي بلا نهاية، بما في ذلك 401 و403. الآن `SyncFailurePolicy.classify` يصنّف الفشل:
  - `pauseAuthRequired` (401 أو جهاز ملغى) و`pausePermissionRevoked` (403): تُعاد العمليات إلى `PENDING` بلا `next_retry_at_ms`، وتتوقف المزامنة التلقائية، ويظهر سبب واضح للمستخدم.
  - `rejectPermanent` (خطأ تحقق مثل `ERR_SALE_TOTALS_MISMATCH`): رفض نهائي للعملية.
  - `retryWithBackoff`: أخطاء الشبكة فقط، كما كان.

### 11.8 فاصل المزامنة التلقائية لا يقل عن خمس دقائق

ملف: `lib/features/sync_and_backend/domain/services/sync_alignment_policy.dart` (الصنف `SyncCadencePolicy`) + `lib/features/sync_and_backend/presentation/controllers/sync_controller.dart`

- `minimumAutoSyncInterval = 5 دقائق`، و`defaultAutoSyncInterval = 5 دقائق`، و`clamp` يرفع أي قيمة أقل إلى خمس دقائق ويرفض الصفر والسالب.
- `SyncController.startAutoSync({Duration? interval})` و`stopAutoSync()` و`clearBlock()`: المؤقّت يعمل دائمًا على الفاصل المقيَّد، ويتوقف عند `pausedBy`، ويُلغى في `ref.onDispose`.
- المزامنة التلقائية اختيارية وغير مفعَّلة تلقائيًا من الواجهة في هذا التسليم: القيمة الافتراضية خمس دقائق ولا يمكن ضبطها على أقل من ذلك. المزامنة اليدوية (زر المزامنة) تعمل كما كانت.

### 11.9 الاختبارات والتحقق

ملف اختبار جديد: `test/sprint17_backend_alignment_test.dart` (33 اختبارًا، كلها ناجحة) يغطي: تقييد الفاصل الزمني، تصنيف الأخطاء، تجريد حقول الرصيد، مطابقة الإجماليات بالشكلين الضريبيين وحالات التفاوت والتعارض، بوابة `skip_stock_deduction`، وسياسة الروابط المختصرة.

نتائج التحقق الفعلية على Flutter 3.50.2:

- `flutter analyze`: 0 أخطاء، 42 ملاحظة (كلها تحذيرات ترقية `material.dart` الموجودة مسبقًا في المشروع، لا شيء جديد من هذا القسم).
- `flutter test`: لم تنجح تشغيلة واحدة كاملة داخل هذه البيئة بسبب حد زمن الأمر، فقُسِّمت المجموعة إلى دفعات: 115 ناجحًا و10 فاشلة، وملفا `sprint3` و`sprint6` فشلا في التحميل أثناء التشغيل المتوازي ونجحا منفردين (5 و7 اختبارات). الاختبارات العشرة الفاشلة موجودة قبل هذا العمل: ثلاثة منها (sprint10 رقم 6، sprint11 رقم 2، sprint12 رقم 4) تحققت من فشلها على الشجرة الأصلية دون تعديلاتي عبر `git stash`، والباقي في ملفات sprint4 وsprint5 وsprint8 وهي ضمن الفشل الموجود مسبقًا.
- لم يُشغَّل التطبيق على جهاز، ولم تُنفَّذ أي دورة مزامنة حقيقية مقابل خادم فعلي أو Postgres في هذه البيئة. الاختبارات تغطي المنطق النقي فقط (سياسات وحسابات)، ولا تغطي استجابة خادم حقيقي.


---

## 12) ترقيم الفواتير على الجهاز ببادئة من الخادم (تحديث ديسمبر 2026)

قرار المالكة: الترقيم يصدر من الجهاز وليس من الخادم، ببادئة يخصّصها الخادم لكل جهاز، حتى يعمل البيع بدون إنترنت ولا يتكرر الرقم بين الأجهزة.

### 12.1 البادئة تأتي من استجابة تسجيل الجهاز

- `lib/features/sync_and_backend/domain/services/i_remote_sync_api_client.dart`: أُضيف الحقل `invoicePrefix` إلى `RemoteDeviceAuthSession` ويُقرأ من الحقل `invoice_prefix` في استجابة التسجيل (كلا التطبيقين: عميل Dio والعميل التجريبي في الذاكرة).
- `lib/features/sync_and_backend/data/repositories/sync_repository_impl.dart`: بعد نجاح التسجيل تُخزَّن البادئة في العمود الجديد `registered_devices.invoice_prefix` (وتُحدَّث في المسارين: تحديث جهاز موجود وإدخال جهاز جديد، وتُسجَّل في `audit_logs` ضمن تفاصيل `SYNC_DEVICE_REGISTERED`). البادئة محفوظة محليًا فتعمل بعد إعادة التشغيل وبدون شبكة.

### 12.2 الصيغة والعدّاد

ملف جديد: `lib/features/pos_and_sales/domain/services/invoice_numbering.dart` (الصنف `DeviceInvoiceNumbering`)

- الصيغة: `<البادئة>-<التسلسل>` مع تصفير التسلسل إلى 6 خانات، مثل `D7-000001`.
- البادئة المستخدمة: بادئة الجهاز المسجَّل، فإن غابت بادئة الفرع، فإن غابت الاثنتان `INV`.
- العدّاد في جدول جديد `device_invoice_sequences (company_id, device_id, last_number, updated_at)` بمفتاح فريد على (الشركة، الجهاز). لا يُصفَّر أبدًا: لا مع يوم جديد ولا فرع جديد ولا تسجيل خروج ولا دورة مزامنة، ولا يُشاركه جهاز آخر.
- المبيعات والمرتجعات تسحب من نفس تسلسل الجهاز، فلا يمكن أن يحمل مستندان مختلفان الرقم نفسه. (إن أرادت المالكة تسلسلًا منفصلًا للمرتجعات، فالتغيير سطر واحد: إضافة `doc_type` إلى مفتاح الجدول.)
- قبل الحفظ يبقى فحص التعارض مع أي فاتورة موجودة (استيراد أو بيانات تجريبية) ويزيد التسلسل عند اللزوم قبل الحفظ فقط، وليس بعده.
- الجهاز غير المسجَّل بعد (تثبيت جديد بدون إنترنت) يستخدم مفتاح عدّاد محليًا باسم `LOCAL` حتى لا يصدر الرقم نفسه مرتين.

### 12.3 الرقم المطبوع والرقم بعد المزامنة

الرقم يُكتب مرة واحدة عند إنشاء الفاتورة في `sales_invoices.invoice_number`، والإيصال يُطبع من هذا العمود نفسه، ولا يوجد أي مسار في التطبيق يعيد ترقيم فاتورة بعد إنشائها أو بعد تأكيد الخادم لها.

### 12.4 رفض رقم مكرر

- رمز مستقل: `ERR_DUPLICATE_INVOICE_NUMBER` (في `InvoiceNumberingCodes`، ومطابق له في `BackendRuleCodes`).
- `_mapDioException` في عميل المزامنة يترجمه إلى `ConflictFailure` برسالته الخاصة، منفصلًا عن أخطاء التحقق (`ValidationFailure`)، ويقول صراحة إن الفاتورة لم تُحذف ولم يُعد ترقيمها تلقائيًا.
- `SyncFailurePolicy` يصنّفه `rejectPermanent`: لا إعادة محاولة تلقائية لرقم مكرر.
- عند رفض العملية في دورة المزامنة يُكتب صف في `audit_logs` بمفتاح `SYNC_DUPLICATE_INVOICE_NUMBER` يحمل رقم الفاتورة ورمز الخطأ، ويبقى الخطأ ظاهرًا في صف العملية في شاشة المزامنة (`last_error_code` / `last_error_message`).

### 12.5 تغييرات المخطط

- `AppConstants.schemaVersion`: 13 ← 14.
- `registered_devices`: عمود جديد `invoice_prefix TEXT` (يُضاف في تعريف الجدول، وفي قاعدة قائمة عبر `_ensureDeviceInvoicePrefixColumn` بفحص `PRAGMA table_info`).
- جدول جديد: `device_invoice_sequences`.
- جدول `branch_invoice_sequences` القديم بقي كما هو دون استخدام من مسار البيع؛ الأرقام القديمة بصيغة `PREFIX-INV-000001` تبقى في البيانات ولا تُعدَّل.

### 12.6 الاختبارات

- ملف جديد: `test/sprint18_invoice_numbering_test.dart` (15 اختبارًا، كلها ناجحة): الصيغة والتصفير، تطبيع البادئة وقصّها، أولوية بادئة الجهاز على الفرع، تقدّم العدّاد بلا تصفير، رموز التكرار ومعانيها، وأن التكرار رفض نهائي لا إعادة محاولة.
- `test/sprint5_pos_sales_and_returns_test.dart`: حُدِّث توقّعان فقط لأن صيغة الرقم تغيّرت بقرار المالكة: `RYD-INV-000001` ← `RYD-000001`، و`RYD-RET-000001` ← `RYD-000002` (المرتجع يأخذ التسلسل التالي في نفس سلسلة الجهاز).
- نتائج التحقق على Flutter 3.50.2: `flutter analyze` بلا أخطاء (42 ملاحظة قديمة)، و48 اختبارًا ناجحًا في الملفين الجديدين (17 و18). بقية الملفات أُعيد تشغيلها بعد التغيير: sprint5 صار 5 ناجحًا و1 فاشلًا (الفشل المتبقي هو توقّع رمز `ERR_RETURN_QTY_EXCEEDS_SOLD` مقابل الرمز الفعلي `ERR_RETURN_EXCEEDS_REMAINING_QTY`، وهو فشل موجود قبل هذا العمل)، وsprint10 وsprint11 وsprint12 بنفس عدد الفشل السابق، وsprint3 وsprint6 ناجحان بالكامل.
- ما لم يُختبر: لم تُجرَّب دورة ترقيم على جهاز حقيقي ولا استجابة خادم حقيقي تحمل `invoice_prefix`؛ الاختبارات تغطي منطق الترقيم والسياسات فقط، ومسار قاعدة البيانات (جدول العدّاد) يُغطى عبر اختبارات sprint5 التي تنشئ فواتير فعلية على SQLite.


---

## 13) نفس الترقيم لفواتير المشتريات (تحديث ديسمبر 2026)

بموافقة المالكة: فواتير المشتريات تُرقَّم بنفس بادئة الجهاز ونفس العدّاد، وبدون عدّاد منفصل، حتى لا يتصادم رقم فاتورة بيع ورقم فاتورة شراء صادرين من الجهاز نفسه.

### 13.1 عدّاد واحد لكل جهاز

- ملف جديد: `lib/core/database/invoice_number_allocator.dart` (الصنف `DeviceInvoiceNumberAllocator`) يحمل المنطق الذي كان داخل مسار البيع: قراءة الجهاز المسجَّل وبادئته، قراءة العدّاد من `device_invoice_sequences`، تقديم الرقم، ثم حفظ العدّاد.
- فحص التعارض مع الأرقام الموجودة يتم على الجدولين معًا (`sales_invoices` و`purchase_invoices`) عبر `defaultCollisionTables`، فلا يُسلَّم رقم مستخدم في أي منهما.
- `lib/features/pos_and_sales/data/repositories/pos_repository_impl.dart`: `_nextInvoiceNumberInTx` أصبح يستدعي هذا المخصِّص بدل تكرار المنطق.
- `lib/features/purchases_and_suppliers/data/repositories/purchases_repository_impl.dart`: `_nextPurchaseDocNumberInTx` يوجّه فواتير الشراء (`PUR`) ومرتجعات الشراء (`PRET`) إلى نفس المخصِّص، فيأخذان `<البادئة>-<التسلسل>` من نفس عدّاد الجهاز. سندات صرف الموردين (`SPAY`) ليست فواتير شراء وتبقى على تسلسلها القديم في `branch_invoice_sequences`.
- الصيغة موحّدة: `<البادئة>-<التسلسل>` بتصفير 6 خانات، وتُكتب مرة واحدة عند الإنشاء، وتُطبع من العمود المخزَّن كما هي.

### 13.2 رفض الرقم المكرر في المشتريات

- نفس الرمز `ERR_DUPLICATE_INVOICE_NUMBER` ونفس المعالجة: تعيينه في `_mapDioException` إلى `ConflictFailure`، وتصنيفه في `SyncFailurePolicy` كرفض نهائي بلا إعادة محاولة تلقائية.
- صف التدقيق `SYNC_DUPLICATE_INVOICE_NUMBER` أصبح يسجّل نوع الكيان من العملية نفسها (`origOp.entityType`) بدل تثبيته على `sale`، فيظهر للفاتورة أو أمر الشراء المصحوب بالرفض.
- مؤشر الخادم الفريد على (company_id, invoice_number) لفواتير المشتريات هو القاعدة التي يجعلها هذا الترقيم قابلة للتحقق قبل الوصول للخادم: الرقم لا يتكرر على الجهاز أصلًا، والرفض يظهر فقط إذا استخدم جهاز آخر الرقم نفسه.

### 13.3 الاختبارات

- ملف جديد: `test/sprint19_shared_invoice_counter_test.dart` (اختباران على قاعدة SQLite حقيقية): تسلسل ثلاث وثائق متتالية يعطي `RYD-000001` ثم `RYD-000002` ثم `RYD-000003` مع صف عدّاد واحد فقط للجهاز، واستخدام بادئة الجهاز المسجَّل (`DEV9-000001` ثم `DEV9-000002`) مع استمرار نفس العدّاد.
- `test/sprint6_purchases_and_suppliers_test.dart`: تحديث توقّع واحد بسبب الصيغة الجديدة: `RYD-PUR-000001` ← `RYD-000001` (فاتورة الشراء تأخذ أول رقم في سلسلة الجهاز).
- نتائج التحقق على Flutter 3.50.2: `flutter analyze` بلا أخطاء ولا تحذيرات (42 ملاحظة قديمة فقط)، sprint6 كامل ناجح (7/7)، sprint5 خمسة ناجحة وواحد فاشل (فشل قديم في رمز `ERR_RETURN_QTY_EXCEEDS_SOLD`)، والاختباران الجديدان ناجحان.
- ما لم يُختبر: لا يوجد في التطبيق بعد مسار دفع لفواتير المشتريات إلى الخادم (لا حمولة `PURCHASE_UPSERT` في طبقة المزامنة)، لذلك رفض `ERR_DUPLICATE_INVOICE_NUMBER` القادم من الخادم لفواتير المشتريات لم يُجرَّب مقابل خادم حقيقي؛ المعالجة موجودة في نفس الطبقة التي تتعامل مع رفض البيع. ولم يُجرَّب إنشاء فاتورة بيع وفاتورة شراء في نفس القاعدة داخل اختبار واحد (كلٌّ منهما مغطّى في ملف اختباره).


---

## 14) إرسال رسائل واتساب و SMS من التطبيق (الميزة الأولى من الخمس)

لا يوجد حساب مزوّد رسائل، لذلك لا يوجد مرسل على الخادم إطلاقًا. التطبيق يبني نص الرسالة ويسلّم رابطًا عميقًا لتطبيق الجهاز، والمستخدم يضغط إرسال هناك. هذا يعني أن حالة التسليم لا تُسجَّل في التطبيق، وهذا مقصود.

### 14.1 الملفات الجديدة

- `lib/features/customer_messaging/domain/services/customer_messaging.dart`: منطق نقي بلا اعتماديات.
  - `normalizePhone`: يحوّل الرقم المحلي إلى صيغة دولية (‎01012345678‎ ← ‎201012345678‎، ويعالج `+20` و`0020` والرقم بدون صفر البداية)، ويعيد `null` إذا كان الرقم غير صالح بدل فتح تطبيق برابط مكسور.
  - `whatsappUri`: `https://wa.me/<digits>?text=<encoded>`.
  - `smsUri`: `sms:<digits>?body=<encoded>`.
  - `formatMoney`: تنسيق المبالغ من الوحدات الصغرى بفواصل الآلاف.
  - قوالب الرسائل: `invoiceMessage` (رقم الفاتورة، الأصناف بالكمية والإجمالي، الإجمالي، المتبقي وتاريخ الاستحقاق إن وجد)، `orderStatusMessage`، `paymentReminderMessage`، و`balanceReminderMessage` لسجل العميل حيث لا توجد فاتورة بعينها.
- `lib/features/customer_messaging/data/services/message_launcher.dart`: `MessageLauncher` يفتح الرابط بـ `url_launcher` (`LaunchMode.externalApplication`)، والدالة قابلة للحقن للاختبار، وأي استثناء يتحول إلى `false` بدل انهيار. ومعه `messagingShopNameProvider` الذي يجلب اسم الشركة النشطة ليكون اسم المتجر في أول الرسالة.
- `lib/features/customer_messaging/presentation/widgets/customer_message_button.dart`: زر إرسال يفتح ورقة سفلية فيها النص **قابلًا للتعديل** قبل الإرسال، وزرَّي واتساب و SMS، وتنبيه واضح إذا لم يوجد رقم صالح.

### 14.2 أين يُستخدم

- **الفاتورة**: زر في نافذة تفاصيل الفاتورة في `lib/features/pos_and_sales/presentation/screens/pos_screen.dart` (قالب الفاتورة، والرقم يُقرأ من سجل العميل وقت الضغط لأن الفاتورة تحفظ اسم العميل لا رقمه).
- **العميل**: زر في قائمة العملاء في `lib/features/customers/presentation/screens/customers_screen.dart` (قالب تذكير بالرصيد المستحق).
- **طلب المنيو**: زر في بطاقة الطلب في `lib/features/emenus/presentation/screens/emenus_orders_screen.dart` (قالب تحديث حالة الطلب).

### 14.3 اعتمادية جديدة

`url_launcher: ^6.3.3` في `pubspec.yaml` (لم يكن في المشروع أي مشغّل روابط قبلها، فلم يكن هناك «launcher» جاهز يُستخدم).

### 14.4 الاختبارات

ملف جديد `test/sprint20_customer_messaging_test.dart`: 18 اختبارًا ناجحًا تغطي تطبيع الأرقام (محلي، دولي، `0020`، بدون صفر، غير صالح)، بناء رابط واتساب مع ترميز النص والأسطر، بناء رابط SMS، إرجاع `null` للرقم غير الصالح، تنسيق المبالغ، ومحتوى القوالب الأربعة، وسلوك `MessageLauncher` (لا يفتح شيئًا لرقم غير صالح، يمرّر الرابط للجهاز، ويحوّل الاستثناء إلى فشل).

`flutter analyze` بلا أخطاء ولا تحذيرات (43 ملاحظة قديمة فقط)، وsprint5 كما كان (5 ناجحة و1 فاشل قديم).

### 14.5 ما لم يُختبر

لم يُجرَّب فتح واتساب أو تطبيق الرسائل على جهاز حقيقي، ولا ترميز الرابط على Android/iOS فعليًا؛ الاختبارات تغطي بناء النص والرابط فقط. وعلى iOS قد يحتاج رابط SMS إلى `&body` بدل `?body` حسب إصدار النظام، والتطبيق يبني `?body` الآن.

## 15) عمولة مبيعات الموظفين (ديسمبر 2026)

### 15.1 قاعدة العمولة على الموظف
- أعمدة جديدة في جدول `employees`: `commission_type` (`NONE` / `PERCENT_OF_SALES` / `FIXED_PER_INVOICE` / `FIXED_PER_ITEM`)، `commission_rate_bps`، `commission_fixed_minor`.
- ربط الموظف بمستخدم النظام عبر `employees.linked_user_id`، لأن الفواتير تحفظ `cashier_user_id` ولا تحفظ الموظف. **لم تُضَف أي صلاحية جديدة**؛ من يعدّل الموظف يحتاج `employees.manage` كما كان.
- النسبة تُحفظ بنقاط الأساس (250 = 2.50%) والمبالغ بالوحدات الصغرى، فلا يلمس أي حساب قيمة عشرية.
- ملف الحساب: `lib/features/employees/domain/services/commission_calculator.dart` (تحقق من صحة القاعدة، حساب بتقريب نصف لأعلى، ووصف عربي للقاعدة).

### 15.2 سجل العمولات
- جدول `employee_commissions` مع `UNIQUE(company_id, idempotency_key)` و`UNIQUE(company_id, invoice_id, employee_id)`، فلا يمكن دفع عمولة الفاتورة نفسها مرتين ولو تكرر الإرسال.
- القيد يُكتب داخل معاملة البيع نفسها بعد حفظ الفاتورة وسطورها، بمفتاح `‎<مفتاح الفاتورة>:commission`. **لا يغيّر أي إجمالي بيع**، وأي خطأ فيه يُلتقط ولا يُلغي الفاتورة (العمولة رفاهية رواتب، لا شرط بيع).
- أساس النسبة هو صافي الفاتورة قبل الضريبة، وعدد الأصناف هو عدد سطور الفاتورة.

### 15.3 المزامنة
- عملية جديدة `EMPLOYEE_COMMISSION_UPSERT` في `SyncOperationType`، تُدفع من صفوف السجل المحلية بمفتاح `local-emp-comm:<id>:v<version>` كباقي الكيانات.
- أضيفت حقول العمولة إلى حمولة `EMPLOYEE_UPSERT` حتى تصل القاعدة إلى الخادم.
- استقبال العملية من الخادم يكتب الصف محليًا بحالة `SYNCED` ويتجاهل المكرر.

### 15.4 التقارير
- صف الرواتب في تقرير الموظفين صار يحمل `commissionEarnedMinor`، وأضيف حساب `netPayableMinor` (الراتب + العمولة + المكافآت − السلف − الخصومات).
- ملخص تقرير الموظفين صار يحمل `totalCommissionEarnedMinor`، محسوبًا لنفس فترة التقرير.

### 15.5 الواجهة
- نافذة تعديل الموظف: قائمة نوع العمولة وحقل القيمة (نسبة أو مبلغ حسب النوع)، وتُحفظ مع بقية بيانات الموظف.
- بطاقة الموظف تعرض وصف القاعدة بالعربية (مثل «2.50% من صافي المبيعات»).

### 15.6 الخادم
- `backend/migrations/007_staff_commission.sql`: أعمدة العمولة على `central_employees` (‏`linked_user_id` موجود أصلًا من 001 فلم يُكرَّر) وجدول `central_employee_commissions` مع فهارس القيد والتكرار.
- `sync_engine.py`: العملية `EMPLOYEE_COMMISSION_UPSERT` بصلاحية `pos.operate` وأولوية 94 (بعد الموظف والفاتورة)، ترفض صفًا بلا موظف أو فاتورة، وتعيد `DEPENDENCY_MISSING_RETRYABLE` إذا لم يصل الموظف بعد بدل إسقاط الدفعة.
- الخادم يخزّن المبلغ كما أرسله الجهاز ولا يعيد حسابه، ولا يمسّ مدقّق إجماليات البيع ولا ترقيم الفواتير.
- نُسخ كود الخادم المشدّد (الهجرات 004–006 + `app/`) إلى مجلد `backend/` في المستودع، فصار يحتوي 001–007.

### 15.7 ما شُغّل فعلًا وما لم يُشغّل
- شُغّل: `flutter analyze lib` بلا أخطاء (بقيت ملاحظات `deprecated_member_use` و`prefer_const` المعتادة)، و`flutter test test/sprint21_staff_commission_test.dart` = 12 اختبارًا ناجحًا.
- شُغّل: حزمة اختبارات الخادم `backend/tests` = 57 ناجحًا، 5 فاشلة، 3 متجاوزة — **وبنفس النتيجة تمامًا بعد إزالة الهجرة 007**، أي أن الإخفاقات الخمسة موجودة قبل هذا التغيير وليست منه.
- لم يُشغّل: لا Postgres ولا Docker في بيئة العمل، فالهجرة 007 لم تُطبَّق على قاعدة حقيقية (طُبِّقت ضمن اختبارات الخادم على SQLite فقط).
- لم يُشغّل: بيع كامل عبر شاشة الكاشير مع موظف له عمولة (يحتاج تهيئة فرع ومنتج ووردية)؛ الحساب والسجل مُختبَران كوحدات، والقيد داخل معاملة البيع لم يُنفَّذ فعليًا.
- لم يُشغّل: دفع/سحب المزامنة ضد خادم حقيقي.
- لم تُعاين الواجهة بصريًا على جهاز أو محاكي (لا محاكي في البيئة).

## 16) الربح التقديري لكل تصنيف (ديسمبر 2026)

### 16.1 ما أُضيف
- صف جديد `CategoryProfitReportItem` داخل تقرير الربح التقديري (تقرير 12): لكل تصنيف — صافي الإيراد شاملًا الضريبة وباستثنائها، التكلفة، الربح التقديري، الهامش بنقاط الأساس، الكمية المباعة بالوحدة الأساسية، وعدد السطور.
- `EstimatedProfitReportEntity.profitByCategory`: قائمة مرتبة من الأعلى ربحًا، وقيمتها الافتراضية فارغة فلا ينكسر أي مستدعٍ قديم.
- البناء يتم في `CategoryProfitReportItem.fromTotals` وحده (الربح = الإيراد بدون ضريبة − التكلفة، والهامش = الربح × 10000 ÷ الإيراد بتقريب لأسفل)، فلا يختلف الحساب بين التقرير وأي شاشة أخرى.

### 16.2 كيف يُحسب
- نفس مصدر بيانات تقرير الربح الحالي: سطور فواتير البيع والمرتجع، والتكلفة من `unit_cost_minor_snapshot` المسجّل وقت البيع (لا من تكلفة الصنف الحالية، فالتقارير القديمة لا تتغيّر بتغيّر التكلفة).
- سطر البيع يجمع، وسطر المرتجع يطرح، وفاتورة ملغاة تُستثنى — مطابق تمامًا لطريقة التقرير الإجمالي.
- الصنف بلا تصنيف يظهر في صف «بدون تصنيف» بدل أن يختفي من المجموع.
- الاستعلام أضاف ربطًا واحدًا فقط (`products` ← `categories`) على نفس استعلام السطور القائم، ولم يُضَف استعلام ثانٍ.

### 16.3 الواجهة
- تبويب «نظرة عامة ومجمل الربح» في شاشة التقارير: جدول «الربح التقديري لكل تصنيف» تحت مؤشرات الربح، بأعمدة الإيراد والتكلفة والربح والهامش والكمية وعدد السطور، وسطر إجمالي في الأسفل. الجدول يظهر فقط عند وجود بيانات.

### 16.4 ما شُغّل فعلًا وما لم يُشغّل
- شُغّل: `flutter analyze lib` بلا أخطاء، و`flutter test test/sprint22_category_profit_test.dart` = 7 اختبارات ناجحة (الحساب، تقريب الهامش لأسفل، تصنيف خاسر، تصنيف مرتجع بالكامل، عرض الكمية، تطابق مجموع التصنيفات مع مجمل الربح، والقيمة الافتراضية).
- شُغّل: `test/sprint8_reports_and_dashboard_test.dart` — 3 إخفاقات، وتأكدت أنها موجودة قبل هذا التغيير: أعدت التشغيل بعد إرجاع ملفات `lib` إلى ما قبل التعديل (git stash) فظهرت نفس الإخفاقات الثلاثة (الإخفاق عند إنشاء وحدة القياس في تهيئة الاختبار، وليس في حساب التقارير).
- لم يُشغّل: استعلام السطور المعدّل لم يُنفَّذ على قاعدة بيانات فعلية، لأن اختبار تقرير sprint8 لا يصل إلى تلك المرحلة في هذه البيئة. أي أن ربط `categories` والحساب الجماعي داخل الحلقة لم يُجرَّبا على بيانات حقيقية بعد، والمُختبَر هو رياضيات الصفوف فقط.
- لم تُعاين الشاشة بصريًا على جهاز أو محاكي.

## 17) نقاط الولاء (ديسمبر 2026)

### 17.1 ما أُضيف
- عمود `customers.loyalty_points` (عدد صحيح) يظهر على بطاقة العميل في شاشة العملاء.
- جدول `loyalty_point_transactions`: كل تغيير في رصيد النقاط صف مستقل (كسب / استبدال / تعديل يدوي) مع الرصيد بعد الحركة والفاتورة المرتبطة ومفتاح idempotency.
- خدمة `lib/features/customers/domain/services/loyalty_calculator.dart`: قاعدة الولاء (نقطة لكل 10.00 ر.س افتراضيًا، وقيمة النقطة 0.05 ر.س)، حساب النقاط المكتسبة، قيمة النقاط، وأقصى نقاط قابلة للاستبدال في فاتورة.
- النقاط تُكتسب تلقائيًا داخل معاملة البيع نفسها عند وجود عميل على الفاتورة، بعد حفظ الفاتورة. **لا تغيّر أي إجمالي بيع**، وأي خطأ فيها يُلتقط ولا يُلغي الفاتورة.
- الحماية من التكرار: يُفحص سجل النقاط بمفتاح `‎<مفتاح الفاتورة>:loyalty` قبل أي كتابة، فلا تُضاف نقاط الفاتورة نفسها مرتين لو تكرر الحفظ.
- مزامنة: عملية `LOYALTY_POINTS_UPSERT` في الـ outbox، واستقبالها من الخادم، وحالة الصف `LOCAL_ONLY` حتى تدفعه المزامنة كباقي الكيانات.
- خادم: `backend/migrations/008_loyalty_points.sql` (عمود على `central_customers` + جدول `central_loyalty_point_transactions`)، وفرع `LOYALTY_POINTS_UPSERT` في `sync_engine.py` بصلاحية `pos.operate` وأولوية 95؛ يحرّك رصيد العميل بنفس الفارق مرة واحدة فقط، ويعيد `DEPENDENCY_MISSING_RETRYABLE` إذا لم يصل العميل بعد.

### 17.2 ما لم يدخل في هذه الشريحة
- **الاستبدال عند البيع غير منفّذ**: استبدال النقاط يغيّر إجمالي الفاتورة، وهذا يمسّ مدقّق إجماليات البيع الذي طُلب عدم لمسه. الحساب جاهز في `LoyaltyCalculator.maxRedeemablePoints` وقيمة النقطة، لكن لم يُربط بشاشة الكاشير.
- لا شاشة لعرض سجل النقاط أو تعديلها يدويًا بعد؛ الرصيد يظهر على بطاقة العميل فقط.
- لا إعدادات للولاء في الواجهة: القاعدة الافتراضية (نقطة لكل 10.00 ر.س) ثابتة في الكود وقابلة للتغيير بمعامل واحد.

### 17.3 ما شُغّل فعلًا وما لم يُشغّل
- شُغّل: `flutter analyze lib` بلا أخطاء.
- شُغّل: `flutter test test/sprint23_loyalty_points_test.dart` = 13 اختبارًا ناجحًا (الحساب، العتبة الجزئية، الفاتورة الصفرية والسلبية، قيمة النقاط، أقصى نقاط قابلة للاستبدال، ووصف القاعدة).
- شُغّل: `flutter test test/sprint24_loyalty_schema_test.dart` = 3 اختبارات على قاعدة SQLite حقيقية: إنشاء الجدولين عند فتح القاعدة، وجود أعمدة العمولة والولاء، ورفض صف نقاط ثانٍ لنفس مفتاح الفاتورة (بقي صف واحد فقط بعد إعادة الإرسال).
- شُغّل: حزمة اختبارات الخادم = 57 ناجحًا، 5 فاشلة، 3 متجاوزة — نفس نتيجة ما قبل التغيير تمامًا (تأكدت سابقًا بمقارنة تشغيل مع الهجرة 007 ومع إزالتها).
- لم يُشغّل: لا Postgres ولا Docker، فالهجرة 008 طُبِّقت ضمن اختبارات الخادم على SQLite فقط.
- لم يُشغّل: بيع فعلي من شاشة الكاشير مع عميل لرؤية الرصيد يزيد (يحتاج تهيئة كاملة).
- لم تُعاين الشاشة بصريًا على جهاز أو محاكي.

## 18) مندوبو التوصيل (ديسمبر 2026)

### 18.1 ما أُضيف
- جدول `delivery_reps`: كود المندوب (فريد داخل الشركة)، الاسم، الجوال، نوع المركبة، أجر التوصيل لكل طلب مُسلَّم، وحالة النشاط.
- جدول `delivery_assignments`: كل طلب أُسند لمندوب — رقم الفاتورة، العميل، عنوان التوصيل، قيمة التوصيل المحصّلة، الحالة (قيد التوصيل / تم التسليم / ملغي)، وقت الإسناد ووقت التسليم، ومفتاح idempotency فريد.
- شاشة «مندوبو التوصيل» في القائمة الجانبية (تحتاج صلاحية `pos.operate`): إضافة وتعديل مندوب، إسناد طلب له، وتسجيل التسليم. لكل مندوب ملخص فوري: عدد الطلبات قيد التوصيل، المُسلَّمة، الملغاة، الأجر المستحق، وقيمة التوصيل المحصّلة.
- `DeliveryCalculator`: حساب الملخص والأجر (لا يُحتسب الأجر إلا للطلب المُسلَّم)، وعدد الطلبات المفتوحة، والتحقق من قيمة الأجر، ووصف عربي للأجر.
- مزامنة: عمليتا `DELIVERY_REP_UPSERT` و`DELIVERY_ASSIGNMENT_UPSERT` في الـ outbox واستقبالهما من الخادم. إسناد الطلب ثم تسليمه يُحدَّث بنفس المعرّف، فلا يتكرر الطلب في التقارير.
- خادم: `backend/migrations/009_delivery_reps.sql` (جدولا `central_delivery_reps` و`central_delivery_assignments` بفهارس وقيود فريدة)، وفرعان جديدان في `sync_engine.py` بصلاحية `pos.operate` وأولوية 96 و97؛ الإسناد لمندوب لم يصل بعد يعيد `DEPENDENCY_MISSING_RETRYABLE`.
- التوصيل لا يمسّ الفاتورة: قيمة التوصيل تُسجَّل بجانب الفاتورة (ما حصّله المندوب) ولا تُضاف كسطر في الفاتورة، فلا يتغيّر أي إجمالي بيع ولا ترقيم.

### 18.2 ما لم يدخل في هذه الشريحة
- لا ربط تلقائي بين إسناد التوصيل وفاتورة محفوظة في البرنامج: يُكتب رقم الفاتورة نصًا. الربط بمعرّف الفاتورة جاهز في الجدول (`invoice_id`) لكن الشاشة لا تختار من قائمة الفواتير بعد.
- لا تقرير مستقل لمندوبي التوصيل، ولا ترحيل لأجورهم إلى مسير الرواتب.
- لا خرائط ولا تتبّع موقع للمندوب.

### 18.3 ما شُغّل فعلًا وما لم يُشغّل
- شُغّل: `flutter analyze lib` بلا أخطاء.
- شُغّل: `flutter test test/sprint25_delivery_reps_test.dart` = 8 اختبارات ناجحة (احتساب الأجر للمُسلَّم فقط، تجاهل مندوب آخر، ملخص فارغ، أجر سالب، عدد الطلبات المفتوحة، التحقق والوصف).
- شُغّل: `flutter test test/sprint26_delivery_schema_test.dart` = 4 اختبارات على قاعدة SQLite حقيقية (إنشاء الجدولين، حفظ مندوب وقراءة أجره، رفض تكرار كود المندوب، تخزين الإسناد مرة واحدة ثم تحويله إلى «تم التسليم»).
- شُغّل: حزمة اختبارات الخادم بعد الهجرات 007 و008 و009 = 57 ناجحًا، 5 فاشلة، 3 متجاوزة — نفس نتيجة ما قبل هذا العمل حرفيًا.
- لم يُشغّل: لا Postgres ولا Docker، فالهجرة 009 طُبِّقت على SQLite داخل اختبارات الخادم فقط.
- لم يُشغّل: الشاشة لم تُفتح على جهاز أو محاكي، ولم تُجرَّب دورة كاملة من واجهة المستخدم (إضافة مندوب ← إسناد ← تسليم). ما تم اختباره هو الطبقة التي تحتها.
