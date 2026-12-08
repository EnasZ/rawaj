# مراجعة الباك إند وإصلاحه — الرواق

تاريخ: 6 ديسمبر 2026 (آخر تحديث: 7 ديسمبر 2026 — ترقيم الفواتير للفواتير والمشتريات). كل ما هو مكتوب هنا اتجرب فعليًا على **PostgreSQL 16.2 حقيقي** شغال في بيئة المراجعة (سيرفر كامل، مش محاكي ومش SQLite)، عبر نفس الـ `SyncHttpDispatcher` اللي FastAPI بينادي عليه.

## الخلاصة في سطر

الباك إند كان **مستحيل يشتغل على Postgres**، ومش بسبب حاجة واحدة: أربع حاجات مستقلة، أولها كان بيوقف عند أول تسجيل جهاز. وبعد الإصلاح: **46 خطوة من 46 نجحت** على Postgres حقيقي، من تسجيل الجهاز لحد استرجاع جهاز ملغي، ومنها ترقيم الفواتير ببادئة لكل جهاز.

---

## 1. أسباب إن الباك إند مكانش يشتغل على Postgres

| # | العيب | إيه اللي كان بيحصل | الإصلاح |
|---|-------|-------------------|---------|
| 1 | كل الاستعلامات بتستخدم `?` | psycopg2 عايز `%s`، فكل استعلام كان بيفشل | مُترجم واحد في `database.py` بيحوّل `?` لـ `%s`، ومعاه اختبارات |
| 2 | `conn.execute(...)` على الاتصال نفسه | psycopg2 ماعندهاش `execute` على الاتصال، بس `cursor()`، فـ AttributeError في أول سطر | غلاف `PgConnection`/`PgCursor` بيوفّر نفس الشكل اللي SQLite بتوفره |
| 3 | `cursor.lastrowid` | psycopg2 عندها `lastrowid` بترجع **0** دايمًا، فالكود كان بيسجل `server_sequence = 0` لكل عملية، وبعدها `UPDATE ... WHERE server_sequence = 0` مش بتحدّث أي صف — **خطأ صامت** | `insert_returning()` بيستخدم `RETURNING` على Postgres و`lastrowid` على SQLite. دلوقتي أول عملية رجّعت `seq=1` والتانية `seq=2` |
| 4 | اتصال جديد لكل عملية | دفعة sync فيها 20 عملية = 20 اتصال TCP/TLS جديد | pool حقيقي بـ reuse وفحص liveness للاتصالات اللي قعدت idle |

**الترجمة نفسها كانت فيها فخ:** `str.replace("?", "%s")` البسيط بتكسر أي استعلام فيه `%` حرفي. قِستها على Postgres 16 + psycopg2 2.9.13: `SELECT '%x%', %s` بيرمي `IndexError`، وكذلك `%` جوّه تعليق وجوّه `$$...$$`. فالمترجم بقى scanner بيفرّق بين علامة الاستفهام جوه نص (دي بيانات) وبرّه، وبضاعف كل `%` حرفي لما فيه باراميترز. 10 حالات مغطاة باختبار.

## 2. عيب كان هيوقف كل حاجة تانية: مفيش مستودع

جدول `central_warehouses` عمره ما كان بيتعمّر: سكربت الـ seed مابيعملش مستودع، والتطبيق بيحتفظ بمخازنه محليًا ومش بيزامنها. النتيجة: **كل عملية بيع كانت بترجع `ERR_INVALID_WAREHOUSE`** على سيرفر جديد — يعني المنيو العام يشتغل، والبيع لأ.

الإصلاح: الـ seed بينشئ مستودع `main`، والباك إند بيتبنّى المستودع اللي جاي من الجهاز لو مش موجود وبيتحقق إنه تابع للفرع الصح. **الدليل:** قبل الإصلاح `SALE_INVOICE → REJECTED_FORBIDDEN`، بعده `ACKED seq=2`.

## 3. عيوب فلوس ومخزون

1. **الإجماليات كانت من العميل بالكامل.** جهاز يقدر يبعت فاتورة فيها صنفين بسعر 45 وعليها `net_total_minor = 0` والباك إند يقبلها. دلوقتي الباك إند بيقارن الإجماليات بسطور الفاتورة نفسها (سعر × كمية)، وبيقبل الشكلين: ضريبة مضافة، أو ضريبة داخل السعر (زي التطبيق بالظبط)، وسماحية وحدة صغرى لكل سطر للتقريب. **الدليل:** الطلب اتترفض بـ `ERR_SALE_TOTALS_MISMATCH`.
2. **حالة الدفع ومتبقي الفاتورة** بقوا محسوبين على السيرفر من المدفوع والإجمالي، مش مأخوذين من العميل.
3. **رصيد العميل** كان read-modify-write: جهازين بيبيعوا بالأجل في نفس اللحظة = واحد بيغطي على التاني. بقى `current_balance_minor = current_balance_minor + ?`.
4. **رصيد المخزون** نفس المشكلة، وبقى upsert ذرّي واحد.
5. **عميل جديد** كان العميل بيحدد رصيده الافتتاحي، وموظف جديد كان بيحدد رصيد السلفة. الاتنين بقوا صفر، والرصيد ملك دفتر الأستاذ على السيرفر.
6. **استلام تحويل مرتين** كان بيضاعف الكمية. بقى `UPDATE ... WHERE status = 'DISPATCHED'` واللي يخسر السباق مابيعملش حركة.
7. **`skip_stock_deduction`** كان بيقدر أي جهاز يبعته فيبيع من غير ما ينقص المخزون. بقى محتاج صلاحية `restaurant.operate` أو `pos.cancel_or_return`.

## 4. عيوب تزامن وأمان

1. **Idempotency تحت التزامن:** طلبين بنفس المفتاح كانوا بيعدّوا الفحص مع بعض ويرموا duplicate-key. بقى `ON CONFLICT DO NOTHING RETURNING`، والخاسر بيرجّع نتيجة الفايز كـ replay.
2. **التراجع عن الصلاحيات مكانش بيتطبق:** الكود كان بيقرأ `permissions_json` من الداتابيز وبعدين **يرميها** ويستخدم اللي في التوكن. صلاحية مسحوبة كانت شغالة لحد 8 ساعات. بقى الداتابيز هي المرجع.
3. **`X-Forwarded-Proto`** كان بيتصدق من أي عميل، فأي حد يبعت `https` على اتصال عادي ويعدي شرط HTTPS. بقى محتاج `BIZFLOW_TRUST_PROXY_HEADERS`.
4. **تسريب أخطاء داخلية:** أي استثناء كان بيرجّع `str(exc)` للعميل — SQL وأسماء جداول. بقى رسالة عامة + `error_id` في اللوج.
5. **سباق الترحيلات بين الـ workers:** كل worker كان بيشغّل الـ migrations. بقى `pg_advisory_xact_lock` (transaction-level، وده متوافق مع PgBouncer في وضع transaction).
6. **مقاعد الترخيص** كانت بتتفحص قبل الإدخال، فتفعيلين متزامنين بياخدوا نفس المقعد.
7. **رقم الأوردر في المنيو** كان `COUNT(*) + 1`، فأوردرين متزامنين بياخدوا نفس الرقم `WEB-00001`.
8. **الـ slug** كان فريد لكل شركة، مش عالمي، فشركتين بنفس الـ slug والمنيو العام مش عارف يخدم مين. بقى فريد عالميًا (migration 004).
9. **Rate limiter** في الذاكرة: مع 4 workers الحد بيبقى 4 أضعافه، وبينسى عند إعادة التشغيل. ده موثّق في الكود، والحد الحقيقي هو حد المنصة.
10. **N+1**: فاتورة فيها 20 صنف كانت بتعمل 20 استعلام منتجات. بقى استعلام واحد.
11. **مؤشرات (indexes)** على الأعمدة اللي الاستعلامات الساخنة بتفلتر بيها، في migration 004.

## 5. Render وNeon

- `GET /api/v1/health` مابيلمسش الداتابيز خالص — ده اللي Render بيضربه للـ keep-alive، فمش هيصحّي Neon كل 15 دقيقة. فحص الداتابيز في `/api/v1/health/db` منفصل.
- الترحيلات بتاخد `BIZFLOW_MIGRATION_DATABASE_URL` لو موجود (الرابط المباشر بتاع Neon)، والتطبيق بيفضل على الرابط المجمّع `-pooler`.
- مفيش `CREATE EXTENSION`، ولا `CONCURRENTLY`، ولا `SET`، ولا `PREPARE`، ولا `LISTEN/NOTIFY` في الكود — كله بيتفحص باختبار.
- الاتصال بيرتري 3 مرات قبل ما يرمي، فإيقاظ Neon البارد بيبقى بطء مش خطأ.
- **تحذير CU-hours:** أي تطبيق بيسأل السيرفر كل 30 ثانية بيخلي Neon صاحي 24/7، وده يتعدى 100 CU-hour. لازم فترة مزامنة أطول (5 دقايق أو أكتر) لو الداتابيز هتفضل على الخطة المجانية.

## 6. ترقيم الفواتير (migration 005)

المشكلة: رقم الفاتورة كان فريد لكل **جهاز**، مش لكل شركة. جهازين offline في نفس الفرع يقدروا يطلعوا `INV-0001` الاتنين، والسيرفر كان بيخزّنهم من غير ما يقول حاجة. المحاسب يبقى عنده بيعة مختلفة بنفس الرقم.

الحل: بادئة قصيرة لكل جهاز.

- **`invoice_prefix`**: عمود جديد على `central_devices`، 4 حروف من `ABCDEFGHJKLMNPQRSTUVWXYZ23456789` (من غير I وO و0 و1 عشان ماتتلخبطش في الطباعة). بيتولّد من `company_id + device_id` بالـ sha256، فبيكرر نفسه لنفس الجهاز، وبيتفحص على الشركة قبل ما يتسلّم. `ux_devices_company_invoice_prefix` هو الحائط لو جهازين سجلوا في نفس اللحظة.
- **`invoice_prefix`** بيترجع في رد `POST /api/v1/devices/register` جنب `access_token`، وكذلك في `GET /api/v1/diagnostics/sync-status` تحت `registered_devices`.
- **الصيغة**: `<prefix>-<sequence>`، والـ sequence الجهاز هو اللي بيولّده ويبعته مع البيعة. السيرفر مابيعيدش كتابة الرقم أبدًا، بيرفض المكرر بس.
- **`ux_sales_invoices_company_number`**: فريد على `(company_id, invoice_number)`. بيغطي الفواتير والمرتجعات لأن الاتنين في `central_sales_invoices`.
- **الخطأ**: `REJECTED_CONFLICT` مع `error_code = "ERR_DUPLICATE_INVOICE_NUMBER"`. ده كود مختلف عن `REJECTED_VALIDATION`، فالتطبيق يقدر يعرض "رقم فاتورة مكرر" ويعرضه للمستخدم بدل ما يعيد المحاولة. نفس الكود لو الرقم اتكرر والفحص المسبق عدّى في نفس اللحظة على جهازين (الـ index هو اللي بيمسكه).

### الموجود قبل الترحيل

ممكن يكون فيه أرقام مكررة في الداتابيز بالفعل، والـ migration **مش هتفشل** ومش هتحذف حاجة:

- أول صف وصل (الأقدم `server_received_at_ms`) بيحتفظ برقمه.
- كل صف بعده بيبقى `<number>-D<n>` (مثال: `INV-0001-D2`، `INV-0001-D3`).
- كل إعادة تسمية بتتسجل في جدول `central_invoice_number_conflicts` (الرقم القديم، الجديد، الصف اللي احتفظ بالرقم، ووقت الاستلام)، فمفيش حاجة حصلت في السر.

### اللي اشتغل فعليًا على Postgres 16.2 حقيقي

داتابيز فيها 4 فواتير، 3 منهم `INV-0001`، والـ migrations 1-4 متطبقة وبعدين 005:

```
migrations applied now: [5]
invoices: [('s1', 'INV-0001'), ('s3', 'INV-0002'), ('s2', 'INV-0001-D2'), ('s4', 'INV-0001-D3')]
conflicts recorded: 2
    s2 INV-0001 -> INV-0001-D2 kept: s1
    s4 INV-0001 -> INV-0001-D3 kept: s1
device prefixes: [('devA', 'DDEVA'), ('devB', 'DDEVB')]
duplicate rejected by the index: UniqueViolation duplicate key value violates unique constraint "ux_sales_invoices_company_number"
```

وفي التدفق الكامل:

```
PASS  registration returns an invoice_prefix  [prefix='26DX']
PASS  second device gets a different prefix  [26DX vs 27NV]
PASS  prefix is stable across re-registration  [26DX -> 26DX]
PASS  duplicate invoice number -> REJECTED_CONFLICT  [REJECTED_CONFLICT ERR_DUPLICATE_INVOICE_NUMBER]
PASS  prefixed number from the second device is accepted  [ACKED]
PASS  only one document holds INV-1001  [count=1]
PASS  diagnostics expose the device prefix  [27NV]
```

### اللي التطبيق لازم يعمله

1. يقرأ `invoice_prefix` من رد التسجيل ويخزنه مع إعدادات الجهاز (مش في الذاكرة).
2. يولّد الـ sequence محليًا ويبعت `invoice_number = "<prefix>-000001"`.
3. لو رجع `ERR_DUPLICATE_INVOICE_NUMBER`: يعرض "رقم فاتورة مكرر" ويعطي المستخدم يعدّل الرقم، مايعملش retry تلقائي.

### فواتير المشتريات (migration 006)

المشتريات في جدول تاني (`central_purchases`)، فكانت لسه من غير الضمان ده. الـ migration 006 بتكرر نفس القاعدة:

- `ux_purchases_company_number`: فريد على `(company_id, invoice_number)` في `central_purchases`. بيغطي استلام المشتريات ومرتجعاتها.
- نفس التعامل مع الموجود: الأقدم بيحتفظ برقمه، الباقي `<number>-D<n>`، وكل إعادة تسمية بتتسجل.
- جدول `central_invoice_number_conflicts` بقى فيه عمود `document_table` (القيمة الافتراضية `central_sales_invoices` للصفوف القديمة، والجديد `central_purchases`). يعني جدول تدقيق واحد للاتنين، مش جدولين.
- **مساحة أرقام واحدة**: الجهاز بيمسك عدّاد واحد لكل المستندات، والسيرفر بيفحص الجدولين قبل ما يقبل رقم. فمستحيل بيعة ومشتريات من نفس الجهاز ياخدوا نفس الرقم، ولو جهازين مختلفين حاولوا، اللي يجي التاني بيترفض بنفس الكود `ERR_DUPLICATE_INVOICE_NUMBER` / `REJECTED_CONFLICT`.

اللي اشتغل على Postgres 16.2 حقيقي — داتابيز فيها 4 مشتريات، 3 منهم `P-0001`، بعد 1-5:

```
migrations applied now: [6]
purchases: [('p1', 'P-0001'), ('p3', 'P-0002'), ('p2', 'P-0001-D2'), ('p4', 'P-0001-D3')]
conflicts recorded: 2
    central_purchases p2 P-0001 -> P-0001-D2 kept: p1
    central_purchases p4 P-0001 -> P-0001-D3 kept: p1
purchase duplicate rejected by the index: UniqueViolation duplicate key value violates unique constraint "ux_purchases_company_number"
```

وفي التدفق الكامل:

```
PASS  purchase with the device prefix is accepted  [ACKED]
PASS  second purchase with the same number -> REJECTED_CONFLICT  [REJECTED_CONFLICT ERR_DUPLICATE_INVOICE_NUMBER]
PASS  purchase reusing a sale's number -> REJECTED_CONFLICT  [REJECTED_CONFLICT ERR_DUPLICATE_INVOICE_NUMBER]
PASS  sale reusing a purchase's number -> REJECTED_CONFLICT  [REJECTED_CONFLICT ERR_DUPLICATE_INVOICE_NUMBER]
PASS  only one purchase row was stored  [count=1]
```

## 7. الأرقام الحقيقية

```
46/46  خطوة التدفق الكامل على PostgreSQL 16.2 حقيقي (منها 12 خطوة لترقيم الفواتير)
57     اختبار backend ناجح (كان 47 قبل التعديل، من 61)
5      اختبارات فاشلة — كلها موجودة في النسخة الأصلية كمان (ملفات Flutter،
       مفتاح Firebase في المستودع)، مش من التعديل
15/15  اختبارات طبقة الداتابيز والنشر، منها 3 بتشتغل على Postgres حقيقي بس
```

الأرقام دي من الشجرة الكاملة (الباك إند + تطبيق Flutter). لو شغّلت الاختبارات على
مجلد `backend/` لوحده (زي الـ zip)، 4 اختبارات زيادة بتفشل لأنها بتقرأ ملفات
`lib/...` بتاعة التطبيق اللي مش موجودة في الـ zip — مش عيب في الباك إند.

## 8. اللي لسه محتاج شغل (بصراحة)

- **حد الائتمان** (`credit_limit_minor`) مش مفروض عند البيع بالأجل. مسجل ومش متغيّر.
- **الموردين** مالهمش جدول مركزي، و`supplier_id` في المشتريات نص حر.
- **الـ rate limiter** مش مشترك بين العمليات (موثّق).
