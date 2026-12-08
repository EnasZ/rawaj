# من صفر لحد لينك شغّال — RAWAJ على استضافة مجانية بالكامل

الخطة اللي إنتِ اخترتيها: الصفحة الثابتة على **Cloudflare Pages**، الـ API على
**Render Free**، قاعدة البيانات على **Neon Free**، و**ping خارجي مجاني** عشان
خدمة Render المجانية متنامش. مفيش كارت بنكي في أي خطوة، ومفيش Oracle Cloud.

## اللي في الكيت ده

| الملف | وظيفته |
|---|---|
| `README_AR.md` | الملف ده: الخطوات بالترتيب من صفر لحد لينك شغّال |
| `render.yaml` | تعريف خدمة Render (خدمة واحدة، مفيش database، health check على `/api/v1/health`) |
| `.env.example` | كل متغير بيئة الـ API بيقراه، بتعليقات عربي، ومعلّم فيه اللي إنتِ لازم تحدّديه |
| `web_menu/` | صفحة المنيو جاهزة للنشر على Cloudflare Pages |
| `CHECKLIST_AR.md` | تشيك ليست قصيرة بعد كل خطوة |
| `TROUBLESHOOTING_AR.md` | أعطال متوقعة وحلولها |

## حاجة لازم تعرفيها من الأول

**أنا مبنيتش الخطة دي فعليًا.** مفيش عندي Docker ولا حساب Neon ولا حساب Render
ولا متصفح بحسابك، فمقدرتش أشغّل الخدمة ولا أنشر الصفحة. اللي اتحقق منه فعليًا
مذكور في آخر الملف. الخطوات مكتوبة من ملفات المشروع الحقيقية (Dockerfile،
`backend/app/config.py`، `backend/app/main.py`، `web_menu/`) ومن توثيق المنصات
الرسمي، مش من الذاكرة.

---

# 1) الحدّين الصلبين — اقريهم قبل أي خطوة

الاتنين دول مش نصايح، دول حدود بتوقف الخدمة فعلًا:

**الأول: Render بيدي 750 ساعة/شهر لكل workspace.**
الشهر فيه حوالي 730 ساعة. يعني خدمة واحدة شغالة 24/7 بتاكل الحد كله تقريبًا.
لو شغّلتي خدمتين مجانيتين في نفس الحساب، الاستهلاك بيبقى حوالي 1460 ساعة،
وRender بيوقف كل الخدمات المجانية لحد أول الشهر اللي بعده.
**الخلاصة: خدمة مجانية واحدة بس. الـ API. مش خدمة تانية، ومش نسخة تجريبية
شغالة جنبها.**

**التاني: Neon بيدي 100 CU-hour لكل مشروع في الشهر.**
الـ compute الافتراضي 0.25 CU، يعني 400 ساعة تشغيل. Neon بينام بعد 5 دقايق من
غير أي استعلام، وأي استعلام بيصحّيه ويصفّر العدّاد. فلو حاجة بتضرب قاعدة
البيانات كل أقل من 5 دقايق، الـ compute بيفضل صاحي على طول: 730 ساعة × 0.25 =
حوالي 182 CU-hour، يعني الحد بيخلص قبل آخر الشهر وقاعدة البيانات بتتقفل.
عشان كده:
- **مدة المزامنة في التطبيق تفضل 5 دقايق أو أكتر.** التطبيق أصلًا بيفرض 5
  دقايق كحد أدنى (`SyncCadencePolicy.minimumAutoSyncIntervalMinutes = 5`)،
  فمتحاوليش تقلّليها.
- **الـ ping بتاع الـ keep-alive ميمسّش قاعدة البيانات.** عشان كده بنضرب على
  `/api/v1/health` ومش على `/api/v1/health/db`. الراوت الأول بيرد من غير أي
  اتصال بقاعدة البيانات (ده مكتوب في الكود ومتحقق منه)، والتاني بيفتح اتصال
  وبيصحّي Neon كل مرة.
- التطبيق شغال ساعات المحل بس، مش 24 ساعة، فالحساب بيفضل في الأمان.

---

# 2) الخطوة صفر: الملفات لازم تكون في الريبو

الريبو بتاعك: **https://github.com/EnasZ/rawaj**

اتأكدت النهارده (7 ديسمبر 2026) من محتوى الريبو على GitHub: الفرع `main` فيه
التطبيق بس. الناقص فيه: `Dockerfile`، `render.yaml`، مجلد `web_menu/`،
`backend/app/public_menu.py`، `backend/app/licensing.py`، `backend/scripts/`،
والميجريشن من `002` لحد `006`. يعني Render مش هيلاقي Dockerfile يبني بيه،
وCloudflare مش هيلاقي الصفحة. الخطوة دي قبل أي حاجة.

```bash
git clone https://github.com/EnasZ/rawaj.git
cd rawaj

# 1) الباك إند المتشدّد (الملف اللي معاكِ: rawaj_backend_hardened-5aebf180.zip)
unzip -o ~/Downloads/rawaj_backend_hardened-5aebf180.zip -d .

# 2) صفحة المنيو (من rawaj_additions-ae878bb9.zip)
unzip -o ~/Downloads/rawaj_additions-ae878bb9.zip -d /tmp/additions
cp -r /tmp/additions/rawaj/web_menu ./web_menu

# 3) render.yaml من الكيت ده — بيستبدل أي نسخة قديمة في الريبو
cp /path/to/rawaj_free_hosting_kit/render.yaml ./render.yaml

# 4) تأكدي إن كل حاجة في مكانها
ls Dockerfile render.yaml web_menu/index.html backend/scripts/seed_first_tenant.py

# 5) ارفعي
git add Dockerfile .dockerignore render.yaml backend docs web_menu railway.toml
git commit -m "deploy: hardened backend + public menu + free hosting config"
git push origin main
```

`ls` في الخطوة 4 لازم يطبع الأربعة أسماء. لو واحد ناقص، متكمّليش.

لو مش مرتاحة لـ git من التيرمنال: من صفحة الريبو على GitHub فيه **Add file →
Upload files**، واسحبي الملفات والمجلدات، وبعدها **Commit changes**.

---

# 3) Neon — قاعدة البيانات

**https://console.neon.tech**

1. **Sign up** بحساب GitHub أو Google. مفيش كارت.
2. **Create project**:
   - **Project name:** `rawaj`
   - **Postgres version:** سيبيه زي ما هو (17)
   - **Region:** `AWS Europe (Frankfurt) / eu-central-1` — نفس منطقة Render اللي
     هنختارها، عشان أقل زمن استجابة
   - **Create project**
3. بعد ما المشروع يفتح، دوسي زر **Connect** (فوق، جنب اسم المشروع). هيفتح
   مودال اسمه **Connect to your branch**. من المودال ده هتاخدي **رابطين**:
   - **الرابط المجمّع (pooled):** المودال بيعرضه افتراضيًا، والـ host فيه
     `-pooler`. انسخي الرابط كامل → ده قيمة **`BIZFLOW_DATABASE_URL`**.
   - **الرابط المباشر (direct):** اقفلي سويتش **Connection pooling** جوه نفس
     المودال، هيتغيّر الـ host ويبقى من غير `-pooler`. انسخيه → ده قيمة
     **`BIZFLOW_MIGRATION_DATABASE_URL`**.
4. الاتنين لازم يكون في آخرهم `?sslmode=require`. لو مش موجود، ضيفيه بإيدك.
5. الرابطين فيهم كلمة سر الدور (role). لو ضاعت، من **Roles** في الداشبورد
   تقدري تعملي **Reset password**.
6. فين تلاقيهم تاني بعد كده: من الداشبورد → مشروع `rawaj` → **Connect**، ونفس
   السويتش بيغيّر بين المجمّع والمباشر.

**ليه اتنين؟** الرابط المجمّع بيعيد استخدام الاتصالات (PgBouncer) وده الصح
لتطبيق ويب. الرابط المباشر بيدي جلسة واحدة كاملة، وده اللي الميجريشن محتاجه.
الكود بيدّي الميجريشن الرابط المباشر لو موجود، والـ API بيفضل على المجمّع.

**حاجة صغيرة بس مهمة:** في **Settings → Compute** خلي الحجم على `0.25 CU`
(أصغر حجم). الحجم الأكبر بيحرق الـ 100 CU-hour أسرع بنفس النسبة.

---

# 4) Render — الـ API

**https://dashboard.render.com**

## 4.1 اعمل حساب

**Sign up** بحساب GitHub، ووافق على الوصول للريبوهات. مفيش كارت، والخطة
المجانية مش بتطلبه.

## 4.2 اعمل الخدمة

1. **New +** → **Web Service**.
2. **Connect a repository** → اختاري **https://github.com/EnasZ/rawaj**
   (لو مش ظاهر: **Configure account** وامنحي الوصول للريبو).
3. املأي الإعدادات كده بالظبط:

| الإعداد | القيمة |
|---|---|
| **Name** | `rawaj-api` |
| **Region** | `Frankfurt (EU Central)` |
| **Branch** | `main` |
| **Language / Runtime** | `Docker` (بيتعرّف عليه من وجود `Dockerfile`) |
| **Root Directory** | سيبيه فاضي |
| **Dockerfile Path** | `./Dockerfile` |
| **Instance Type** | `Free` |
| **Health Check Path** | `/api/v1/health` |

4. متضيفيش أي **Disk** ومتضيفيش **Database** — قاعدة البيانات على Neon.
5. **PORT**: متحطيهاش في المتغيرات. Render بيحقنها لوحده والـ Dockerfile
   بيستخدمها (`--port ${PORT}`).

## 4.3 متغيرات البيئة

قبل ما تدوسي **Create Web Service**، انزلي لقسم **Environment Variables**
وضيفي دول. الجدول ده هو نفسه اللي في `render.yaml`:

| المتغير | القيمة | مين بيحطها |
|---|---|---|
| `BIZFLOW_ENV` | `production` | إنتِ (ثابت) |
| `BIZFLOW_ENFORCE_HTTPS` | `true` | إنتِ (ثابت) |
| `BIZFLOW_TRUST_PROXY_HEADERS` | `true` | إنتِ (ثابت) |
| `BIZFLOW_AUTH_SECRET_KEY` | دوسي **Generate** جنب الحقل | Render |
| `BIZFLOW_DATABASE_URL` | رابط Neon الـ **pooled** | إنتِ |
| `BIZFLOW_MIGRATION_DATABASE_URL` | رابط Neon الـ **direct** | إنتِ |
| `PUBLIC_CORS_ORIGIN` | `https://rawaj-menu.pages.dev` | إنتِ |

`PUBLIC_CORS_ORIGIN` ده أصل الصفحة المسموح لها تكلّم الـ API. اكتبيه من غير
`/` في الآخر. لو اسم مشروع Cloudflare طلع مختلف (الخطوة 6)، ارجعي حدّثيه.

**متسيبيش `BIZFLOW_TRUST_PROXY_HEADERS` فاضي أو `false`:** جرّبت الكود، ولما
الهيدر مش موثوق فيه، كل طلبات الـ API بترجع `403 ERR_HTTPS_REQUIRED` (الصفحة
بتفضل شغالة والـ health كمان، فالعطل بيبان كأنه مشكلة شبكة). Render بيحط
`X-Forwarded-Proto: https` بنفسه، والمتغير ده هو اللي بيخلي الكود يصدّقه.

باقي المتغيرات اللي الكود بيقراها ليها قيم افتراضية، وكلها متوثّقة في
`.env.example` — مش محتاجة تضيفيها.

**الطريقة التانية (Blueprint):** لو حبيتي Render يقرا `render.yaml` بنفسه:
**New +** → **Blueprint** → اختاري الريبو → هو هيقرا الملف ويطلب منك القيم
اللي معلّمة `sync: false` بس. نفس النتيجة.

## 4.4 النشر واللينك

دوسي **Create Web Service** واستني البناء (أول مرة 3–6 دقايق). اللينك بيبقى
شكل `https://rawaj-api.onrender.com` — لو الاسم ده محجوز، Render هيديك اسم
تاني، وخدي اللينك الحقيقي من فوق في صفحة الخدمة (تحت الاسم، جنب **Live**).
ده اللينك اللي هتحتاجيه في كل الخطوات الجاية.

---

# 5) الميجريشن والبيانات الأولية (seed)

## 5.1 الميجريشن — بيشتغل لوحده

الكود بيشغّل الميجريشن عند الإقلاع على **الرابط المباشر**، تحت advisory lock،
ومرة واحدة بس، وكله في ترانزاكشن واحدة (فشل = رجوع كامل، مفيش نص جداول).

الدليل العملي إنه نجح:

```bash
curl -s https://rawaj-api.onrender.com/api/v1/health/db
# {"status":"ok","database":"reachable"}
```

ولو شغّلتي سكربت السيد من جهازك (القسم 5.2)، هو بيطبع في الآخر:
`Applied migrations: [1, 2, 3, 4, 5, 6]`.

ملاحظة على اللوج: سطر النجاح بيتكتب بمستوى info، ومش مضمون إنه يظهر في
**Logs** في Render (المستوى الافتراضي بيطلّع الأخطاء). اللي يظهر دايمًا هو
**الفشل**: سطر `startup migration failed`. ولو فشل، الخدمة بتفضل ترد على
`/api/v1/health` وبتعيد المحاولة عند أول طلب محتاج قاعدة البيانات. ومفيش
Shell على الخطة المجانية عشان تشغّلي الميجريشن بإيدك، فالحل دايمًا: صلّحي
الرابط واعملي Restart.

## 5.2 السيد — من جهازك، مش من Render

الخطة المجانية في Render **مفيهاش Shell** (ولا one-off jobs)، فمش هتقدري
تشغّلي السكربت جوه الخدمة. بتشغّليه من جهازك على الرابط المباشر بتاع Neon:

```bash
git clone https://github.com/EnasZ/rawaj.git
cd rawaj

python3 -m pip install "psycopg2-binary>=2.9.9"

python3 backend/scripts/seed_first_tenant.py \
  --database-url 'postgresql://...الرابط المباشر...?sslmode=require' \
  --company-code rawaj \
  --company-name "قهوة الرواق" \
  --branch-code main \
  --branch-name "الفرع الرئيسي" \
  --username owner \
  --password 'BeddaPass123!' \
  --license-key RAWAJ-DEMO-0001 \
  --seats 3 \
  --currency EGP
```

- على Windows/PowerShell حوّطي الرابط بـ `"` بدل `'`.
- **متحطيش** `BIZFLOW_ENV=production` في التيرمنال وقت تشغيل السكربت: في الحالة
  دي الكود هيطلب مفتاح توقيع، وإنتِ مش محتاجاه هنا.
- السكربت بيطبع في الآخر: `company_code` و`username` و`license_key`. دول
  اللي هتدخلي بيهم على التطبيق وتفعّلي بيهم الترخيص.
- السكربت ده بيعمل الميجريشن كمان لو لسه ما اتعملش، فمفيش ضرر لو شغّلتيه قبل
  أول إقلاع للخدمة.

---

# 6) Cloudflare Pages — صفحة المنيو

**https://dash.cloudflare.com**

1. اعمل حساب (**Sign up**) — مفيش كارت. الخطة المجانية بتسمح بالاستخدام
   التجاري.
2. من القائمة: **Workers & Pages** → **Create** → تبويب **Pages** →
   **Connect to Git**.
3. اربطي GitHub واختاري ريبو **rawaj**.
4. إعدادات البناء — دي أهم خطوة في الصفحة كلها:

| الإعداد | القيمة |
|---|---|
| **Project name** | `rawaj-menu` (هو اللي بيحدد `rawaj-menu.pages.dev`) |
| **Production branch** | `main` |
| **Framework preset** | `None` |
| **Build command** | `node build-config.mjs` |
| **Build output directory** | `.` |
| **Root directory** (Advanced) | `web_menu` |

5. **Environment variables** (Production، وPreview لو حبيتي):
   - `PUBLIC_MENU_API_BASE` = `https://rawaj-api.onrender.com` (لينك Render
     بتاعك، من غير `/` في الآخر)
   - `PUBLIC_MENU_DEFAULT_SLUG` = اختياري
6. **Save and Deploy**. البناء بياخد ثواني: مفيش compile، السكربت بيكتب
   `config.js` من المتغير وبس.
7. اللينك: `https://rawaj-menu.pages.dev` — ولو الاسم محجوز، Cloudflare هتضيف
   حاجة على الاسم، وخدي اللينك الحقيقي من صفحة المشروع.

**نقطة التغيير الوحيدة في الصفحة** هي `apiBase`:
- إما متغير `PUBLIC_MENU_API_BASE` وقت البناء (الأفضل)،
- أو سطر واحد في `web_menu/config.js`.

`index.html` و`app.js` مفيهمش أي عنوان سيرفر متكتوب. لو نسيتي المتغير،
`config.js` بيفضل فاضي والصفحة بتقول **"إعداد الصفحة ناقص"** بدل ما تحاول
تكلّم عنوان غلط.

**بعد ما تاخدي اللينك:** ارجعي لـ Render →
**https://dashboard.render.com** → خدمتك → **Environment** → حدّثي
`PUBLIC_CORS_ORIGIN` باللينك الحقيقي → **Save**. Render بيعمل deploy جديد
لوحده بعد أي تغيير في المتغيرات.

---

# 7) المنيو نفسه: من التطبيق

الصفحة فاضية لحد ما تنشري منيو. من تطبيق RAWAJ:

1. في شاشة **المزامنة والنسخ الاحتياطي**: حطي **عنوان الخادم (HTTPS)** =
   `https://rawaj-api.onrender.com`، ومعرّف الجهاز واسمه، ودوسي **تسجيل
   الجهاز**.
2. في شاشة **المنيو الإلكتروني**: اكتبي الـ slug (افتراضي `main`)، جهّزي
   الأصناف، ودوسي **نشر المنيو**.
3. اللينك اللي تعطيه للعميل:
   `https://rawaj-menu.pages.dev/?m=main`

قبل النشر، الصفحة بتقول "المنيو ده مش موجود أو مش منشور" — ده متوقع.

---

# 8) cron-job.org — الـ ping اللي بيخلي Render صاحي

**https://cron-job.org**

1. **Sign up** بإيميلك. مفيش كارت. الخطة المجانية بتسمح بجدولة كل دقيقة.
2. **Create cronjob**:
   - **Title:** `rawaj keep-alive`
   - **URL:** `https://rawaj-api.onrender.com/api/v1/health`
   - **Schedule:** **Every 10 minutes**
   - **Enable job:** مفتوح
3. **TEST RUN** مرة، لازم ترجع `200` وجسم الرد:
   `{"status":"ok","service":"bizflow-central-sync","version":"1.0.0"}`
4. من إعدادات الجوب، شغّلي **إشعار بالفشل** على إيميلك — عشان تعرفي لو الـ
   ping وقف.
5. متغيّريش المسار لـ `/api/v1/health/db`. ده بيفتح اتصال بقاعدة البيانات
   ويصحّي Neon كل 10 دقايق ويحرق الـ CU-hours (شوفي القسم 1).

10 دقايق أقل من 15 دقيقة (مهلة سكون Render)، فالتوقيت ده مقصود: لو واحدة
اتأخرت أو فشلت، اللي بعدها بيلحق.

---

# 9) التشيك ليست والمشاكل

- **بعد كل خطوة:** `CHECKLIST_AR.md` — إزاي تتأكدي إن الـ API صاحي، إن الصفحة
  بتوصل للـ API، وإيه اللي تعمليه لو أول طلب بطيء.
- **لو حاجة وقفت:** `TROUBLESHOOTING_AR.md` — CORS بين pages.dev وRender،
  أول cold start بعد ما الـ ping يقع، وميجريشن فشل لأن الرابط المجمّع اتستخدم
  بدل المباشر.

---

# 10) إيه اللي اتحقق منه فعلًا وإيه اللي لأ

اتحقق منه (بأدوات على الملفات الحقيقية، مش بالكلام):
- `render.yaml` YAML سليم، وبيساوي مواصفات Render الحالية: `runtime: docker`،
  `plan: free`، `region: frankfurt`، `healthCheckPath`، `sync: false`،
  `generateValue` (اتقارن بـ https://render.com/docs/blueprint-spec).
- كل متغير في `render.yaml` و`.env.example` موجود فعلًا في كود الباك إند،
  وكل متغير الكود بيقراه موجود في الملفين.
- صفحة المنيو: `node build-config.mjs` بيكتب `config.js` من
  `PUBLIC_MENU_API_BASE`، و`app.js` بياخد العنوان من `config.js` بس.
- `app.js` و`config.js` و`build-config.mjs` سليمين نحويًا، والصفحة بتخدم
  محليًا بكل ملفاتها.

متحققش منه (ومدّعيش إنه اتحقق):
- مفيش Docker ولا Neon ولا Render في بيئتي، فالخدمة **متشغّلتش** ولا اتبنت
  صورة ولا الميجريشن اشتغل على PostgreSQL حقيقي.
- الصفحة **متنشرتش** على Cloudflare Pages، ومفيش ping حقيقي على cron-job.org.
- أسماء اللينكات (`rawaj-api.onrender.com`، `rawaj-menu.pages.dev`) متوقعة
  ومش مضمونة، لأن الأسماء لازم تكون فاضية. خدي اللينك الحقيقي من كل منصة.
