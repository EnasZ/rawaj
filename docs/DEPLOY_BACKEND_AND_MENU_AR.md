# من الريبو لرابط منيو شغال — دليل النشر خطوة بخطوة

الهدف: رابط زي `https://rawaj-menu.pages.dev/?m=qahwa-main` بيفتح منيو حقيقي ويستقبل طلبات.

الطريق: **Railway** يشغّل الباك إند (FastAPI + PostgreSQL) ← **Cloudflare Pages** يشغّل صفحة المنيو ← التطبيق يبعت المنيو للسيرفر وياخد الرابط.

---

## 0. التكلفة الحقيقية (اقرأي ده الأول)

| المنصة | الخطة المجانية | المشكلة العملية |
|---|---|---|
| Railway | Free | الخدمة بتنام عند عدم الاستخدام، **ومفيش دومين مخصص**، ورصيد محدود شهرياً. مش مناسب لمطعم شغال |
| Railway | **Hobby 5$/شهر** | **ده الحد الأدنى الأمين** لمطعم حقيقي: مفيش نوم، ودومين مخصص، ورصيد كافي |
| Render | Free | الخدمة بتنام بعد **15 دقيقة** خمول (أول طلب بعد النوم بياخد ~30 ثانية)، وقاعدة Postgres المجانية **بتنتهي بعد 30 يوم** |
| Cloudflare Pages | Free | مسموح تجارياً، طلبات وbandwidth غير محدودة. **مناسبة للإنتاج** |
| Cloudflare Pages | Pro 20$/شهر | مش محتاجة |

**الخلاصة:** المنيو نفسه على Cloudflare Pages مجاني وكافي. الباك إند هو اللي محتاج 5$ شهرياً على Railway (أو Starter على Render) عشان المطعم ميستناش 30 ثانية أول طلب في الصبح.

---

## 1. قبل ما تبدأي

- [ ] الريبو على GitHub (فرع `main`).
- [ ] حساب [Railway](https://railway.app) — التسجيل بـ GitHub.
- [ ] حساب [Cloudflare](https://dash.cloudflare.com) — مجاني، مفيش كارت.
- [ ] نسخة من الملفات اللي في الـ zip ده مرفوعة على الريبو (الـ Dockerfile و`railway.toml` و`render.yaml` و`backend/.env.example`).

---

## 2. Railway — الباك إند

### 2.1 إنشاء المشروع

1. افتحي [railway.app/new](https://railway.app/new).
2. **Deploy from GitHub repo** → اختاري ريبو RAWAJ → **Deploy Now**.
3. Railway هيقرا `railway.toml` من جذر الريبو، ويبني بـ `Dockerfile`، ويشغّل `uvicorn app.main:app` على `$PORT`.
4. أول بناء بيفشل غالباً — طبيعي، لسه مفيش قاعدة بيانات ولا متغيرات. كمّلي.

### 2.2 إضافة PostgreSQL

1. في المشروع: **+ New** → **Database** → **Add PostgreSQL**.
2. استني لحد ما الخدمة تبقى **Active**.
3. اضغطي على خدمة Postgres → تبويب **Variables** → هتلاقي `DATABASE_URL` و`DATABASE_PUBLIC_URL`. **مش هتستخدميهم مباشرة** (التطبيق بيقرا اسم تاني، شوفي تحت).

### 2.3 المتغيرات على خدمة التطبيق (مش على قاعدة البيانات)

افتحي خدمة التطبيق (اللي اسمها الريبو) → **Variables** → **+ New Variable**:

| الاسم | القيمة | مطلوب؟ |
|---|---|---|
| `BIZFLOW_DATABASE_URL` | `${{Postgres.DATABASE_URL}}` | ✅ |
| `BIZFLOW_ENV` | `production` | ✅ |
| `BIZFLOW_AUTH_SECRET_KEY` | مفتاح عشوائي 48 حرف (شوفي تحت) | ✅ |
| `BIZFLOW_ENFORCE_HTTPS` | `true` | ✅ |
| `PUBLIC_CORS_ORIGIN` | `https://rawaj-menu.pages.dev` (بعد خطوة 3) | ✅ |

**مهم جداً:** التطبيق **مش** بيقرا `DATABASE_URL`، بيقرا `BIZFLOW_DATABASE_URL`. لو نسيتي الربط ده، السيرفر هيحاول يتصل بـ `localhost:5432` وهيفشل. الصيغة `${{Postgres.DATABASE_URL}}` هي طريقة Railway في الإشارة لقيمة متغير من خدمة تانية (اسم الخدمة عندك ممكن يكون `Postgres` أو غيره — استخدمي الاسم اللي ظاهر عندك).

**توليد المفتاح:**

```bash
python3 -c "import secrets; print(secrets.token_urlsafe(48))"
```

لو المفتاح أقل من 32 حرف أو فيه `dev-only`، التطبيق **بيرفض يشتغل** في `production` عن قصد.

### 2.4 الدومين

1. خدمة التطبيق → **Settings** → **Networking** → **Generate Domain**.
2. هيطلعلك حاجة زي `rawaj-api-production.up.railway.app`. انسخيها — دي `API_BASE` بتاعة الصفحة.
3. على خطة Free مفيش دومين مخصص؛ على Hobby تقدري تضيفي `api.your-domain.com` من نفس الشاشة.

### 2.5 تأكدي إنه شغال

```bash
curl -s https://<railway-domain>/api/v1/health
# → {"status":"ok","service":"bizflow-central-sync"}
```

لو رجع 502: شوفي **Deployments → View Logs**. أشهر سبب: `BIZFLOW_DATABASE_URL` مش متظبط، أو المفتاح قصير.

---

## 3. تهيئة قاعدة البيانات (مرة واحدة)

المشكلة اللي بتوقف الكل: قاعدة فاضية. التطبيق مش هيعرف يعمل جهاز، ومش هيعرف يفعّل ترخيص، ومفيش منيو ينتشر.

### 3.1 الترحيلات — أوتوماتيك

`run_migrations()` بتتنفذ عند إقلاع السيرفر (`create_default_service` في `main.py`). بتطبّق:

- `001_initial_sync_schema.sql` — 21 جدول المزامنة
- `002_licensing.sql` — الترخيص والأجهزة
- `003_public_menu.sql` — المنيو العام والطلبات

وكل واحدة بتتسجل في `schema_migrations`، فإعادة النشر مش بتعيد تشغيلها. **متلمسيش حاجة يدوياً هنا.** للتأكد من اللوج: `Applied migrations: [1, 2, 3]` أول مرة، ومفيش حاجة بعد كده.

### 3.2 أول شركة ومستخدم وترخيص — سكربت جاهز

الملف `backend/scripts/seed_first_tenant.py` بيعمل الأربع صفوف المطلوبة (شركة، فرع، مستخدم OWNER، صف ترخيص) بكلمة مرور متجزئة بنفس المخطط اللي التطبيق والسيرفر بيستخدموه.

**على Railway** (من جهازك، بعد `npm i -g @railway/cli && railway login && railway link`):

```bash
railway run python3 -m backend.scripts.seed_first_tenant \
  --company-code rawaj \
  --company-name "قهوة الرواق" \
  --branch-code main \
  --branch-name "الفرع الرئيسي" \
  --username owner \
  --password 'StrongPass123!' \
  --license-key RAWAJ-DEMO-0001 \
  --seats 3 \
  --currency EGP
```

`railway run` بينفّذ الأمر ببيئة الخدمة، فـ `BIZFLOW_DATABASE_URL` بيبقى موجود لوحده.

**أو من داخل الحاوية** (Railway → Shell): نفس الأمر بدون `--database-url`.

**محلياً** (SQLite للتجربة): `--database-url /tmp/rawaj.db`.

هيطبعلك `company_id`, `branch_id`, `license_key`. **سجّليهم.**

السكربت آمن لإعادة التشغيل: لو الشركة أو الفرع موجودين بيستخدمهم، ولو المستخدم موجود بيصفّر كلمة المرور (مفيد لو نسيتيها).

### 3.3 نشر المنيو

المنيو نفسه لازم يتبعت من التطبيق (أو بـ curl) قبل ما الصفحة تلاقي حاجة. بـ curl، محتاجة توكن جهاز:

```bash
API=https://<railway-domain>

# 1) تسجيل جهاز → توكن
TOKEN=$(curl -s -X POST $API/api/v1/devices/register \
  -H 'Content-Type: application/json' \
  -d '{"company_code":"rawaj","username":"owner","password":"StrongPass123!",
       "device_id":"seed-device-1","branch_id":"<branch_id من السكربت>",
       "device_name":"Seed","platform":"WINDOWS","app_version":"1.0.0"}' \
  | python3 -c "import json,sys; print(json.load(sys.stdin)['access_token'])")

# 2) نشر منيو
curl -s -X POST $API/api/v1/emenus/publish \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"menu":{"slug":"qahwa-main","branch_id":"<branch_id>","name_ar":"قهوة الرواق",
       "currency_code":"EGP","is_published":true,"accepts_orders":true,"tax_bps":1500,
       "sections":[{"id":"hot","name_ar":"ساخن","sort_order":1,"items":[
         {"id":"espresso","name_ar":"إسبريسو","price_minor":2500,"is_available":true}]}]}}'
```

بعد كده:

```bash
curl -s $API/api/v1/public/menu/qahwa-main | head -c 200
```

---

## 4. Cloudflare Pages — صفحة المنيو

1. [dash.cloudflare.com](https://dash.cloudflare.com) → **Workers & Pages** → **Create** → **Pages** → **Connect to Git**.
2. اختاري الريبو.
3. الإعدادات:
   - **Project name:** `rawaj-menu`
   - **Production branch:** `main`
   - **Framework preset:** `None`
   - **Build command:** `node build-config.mjs`
   - **Build output directory:** `.`
   - **Root directory (Advanced):** `web_menu`
4. **Environment variables**:
   - `PUBLIC_MENU_API_BASE` = `https://<railway-domain>` (**من غير** `/` في الآخر، ومن غير `/api`)
   - `PUBLIC_MENU_DEFAULT_SLUG` = اختياري
5. **Save and Deploy**.

الرابط: `https://rawaj-menu.pages.dev`

**لو الدومين مختلف عندك،** عدّلي `PUBLIC_MENU_API_BASE` وأعيدي النشر، وبعدها افتحي `https://rawaj-menu.pages.dev/config.js` واتأكدي بعينك إن فيه الدومين الصح.

---

## 5. ربط الاثنين (CORS) — أهم خطوة بتتنسي

المتصفح بيرفض أي طلب من دومين لدومين تاني إلا لو السيرفر قال إنه مسموح.

1. على Railway → خدمة التطبيق → **Variables**:
   `PUBLIC_CORS_ORIGIN` = `https://rawaj-menu.pages.dev`
2. لو عندك دومين مخصص كمان، حطيهم في قائمة مفصولة بفواصل **بدون مسافات**:
   `PUBLIC_CORS_ORIGIN=https://rawaj-menu.pages.dev,https://menu.shop.com`
3. Railway هيعيد النشر تلقائياً بعد أي تغيير متغيرات. استني لحد ما يخلص.
4. تأكدي:

```bash
curl -s -D - -o /dev/null -H "Origin: https://rawaj-menu.pages.dev" \
  https://<railway-domain>/api/v1/public/menu/qahwa-main | grep -i access-control-allow-origin
# → Access-Control-Allow-Origin: https://rawaj-menu.pages.dev
```

---

## 6. الرابط النهائي وإدخاله في التطبيق

**الرابط اللي بتديه للعميل:**

```
https://rawaj-menu.pages.dev/?m=<slug>
```

مثال: `https://rawaj-menu.pages.dev/?m=qahwa-main`

**في التطبيق:**

- شاشة المنيو → "تعديل الرابط العام" → الصقي الرابط الكامل، أو سيبي الحقل فاضي لو ظبطي `PUBLIC_MENU_BASE_URL` وقت البناء:
  ```bash
  flutter build windows --release --dart-define=PUBLIC_MENU_BASE_URL=https://rawaj-menu.pages.dev/?m=
  ```
- زر **نسخ الرابط** في شاشة المنيو بياخد نفس الرابط.
- اعمل QR من الرابط ده (أي مولد QR) وحطه على الطرابيزة.

**في التطبيق كمان** لازم تضبطي عنوان السيرفر في إعدادات المزامنة على `https://<railway-domain>`، وتفعّلي الترخيص بمفتاح `RAWAJ-DEMO-0001` (أو اللي عملتيه).

---

## 7. اختبار نهائي قبل التسليم

```bash
API=https://<railway-domain>
MENU=https://rawaj-menu.pages.dev

# 1) السيرفر صاحي
curl -s $API/api/v1/health

# 2) المنيو بيرد
curl -s $API/api/v1/public/menu/qahwa-main | head -c 200

# 3) الصفحة بتفتح
curl -s -o /dev/null -w "%{http_code}\n" "$MENU/?m=qahwa-main"

# 4) CORS متظبط
curl -s -D - -o /dev/null -H "Origin: $MENU" $API/api/v1/public/menu/qahwa-main | grep -i access-control
```

وبعدها من **موبايل حقيقي على شبكة موبايل** (مش واي فاي المحل): افتحي الرابط، ضيفي صنف، اعملي طلب، وتأكدي إن رقم الطلب ظهر.

---

## 8. استكشاف الأخطاء

| اللي بيحصل | السبب | الحل |
|---|---|---|
| الصفحة بتقول "المنيو مش موجود" | المنيو مش منشور، أو الـ slug غلط | نفّذي خطوة 3.3، وتأكدي إن `is_published: true` |
| الصفحة بتقول "إعداد الصفحة ناقص" | `config.js` فيه `apiBase` فاضي | ظبطي `PUBLIC_MENU_API_BASE` وأعيدي النشر |
| خطأ CORS في الـ console | `PUBLIC_CORS_ORIGIN` مش فيه دومين الصفحة بالظبط | خطوة 5، وبعدها أعيدي نشر الباك إند |
| `502` على `/api/v1/health` | السيرفر مش قايم: متغير ناقص أو مفتاح قصير | Railway → Logs |
| `401 ERR_INVALID_TOKEN` | توكن منتهي (8 ساعات) | سجّلي الجهاز تاني |
| `404 ERR_MENU_NOT_FOUND` على POST طلب | نفس سبب أول سطر | خطوة 3.3 |
| `409 SEATS_EXHAUSTED` | عدد الأجهزة وصل سقف الترخيص | زوّدي `seats_total` في `central_licenses` أو الغي جهاز |
| أول طلب بعد فترة صيام بياخد 30 ثانية | خدمة مجانية نايمة | خطة مدفوعة |

---

## 9. حاجات لازم تعرفيها بصراحة

- **الـ Docker image ماتبنيش عندي.** مفيش Docker في بيئة الشغل، فمش هقول إنه بيتبني. الملف مكتوب على أساس إن `backend/` بيتنسخ لـ `/app/backend` والـ module اسمه `app.main:app`، وده مطابق لتخطيط المجلد واستيراداته النسبية. أول بناء على Railway هو الاختبار الحقيقي.
- **الـ Postgres ماتجربش على سيرفر Postgres حقيقي.** أضفت طبقة تحويل في `backend/app/database.py` بتخلّي اتصال psycopg2 يتصرف زي sqlite3: بتحوّل `?` لـ `%s` وبتوفّر `conn.execute()` اللي psycopg2 مش فيه. من غيرها كل مسارات المزامنة كانت هتقع على Postgres. اتجربت على اتصال مزيف بيحاكي psycopg2 (11 اختبار في `backend/tests/test_sprint16_deploy.py`)، لكن على قاعدة Postgres حقيقية — أول نشر هو الاختبار.
- **الـ seed والمسارات العامة اتجربوا فعلياً** على SQLite: السكربت عمل الشركة والفرع والمستخدم والترخيص، وتسجيل الجهاز رجّع توكن، ونشر المنيو رجع 200، والقراءة العامة رجعت اسم المحل.
- **الصفحة ماتفتحتش في متصفح حقيقي** عندي. اتأكدت إن الملفات بتتحمّل 200 والـ JS سليم، لكن الشكل النهائي على الموبايل هتشوفيه أول مرة.
- **الطلبات مش بتوصل لبورد التطبيق أوتوماتيك** — محتاجة تخزين آمن لتوكن الجهاز (شرحها في سجل التغييرات).
