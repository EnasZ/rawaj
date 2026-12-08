# أعطال متوقعة — وحلولها

تلات أعطال هتقابل أي حد بيشغّل التركيبة دي (Cloudflare Pages + Render Free +
Neon Free). كل واحد مكتوب بالعَرَض، والسبب، والتشخيص، والحل.

---

## 1) CORS بين `pages.dev` والـ Render

**العَرَض:** الصفحة بتفتح، العنوان والستايل ظاهرين، بس المنيو مش بييجي،
وفي Console:

```
Access to fetch at 'https://rawaj-api.onrender.com/api/v1/public/menu/main'
from origin 'https://rawaj-menu.pages.dev' has been blocked by CORS policy:
No 'Access-Control-Allow-Origin' header is present on the requested resource.
```

**السبب:** `PUBLIC_CORS_ORIGIN` على Render مش مطابق للأصل (origin) اللي
المتصفح بيبعته. الأصل = البروتوكول + الاسم + البورت، من غير أي مسار ومن غير
`/` في الآخر. المطابقة حرفية: `http` مش زي `https`، و`rawaj-menu.pages.dev`
مش زي `rawaj-menu-2.pages.dev`.

**التشخيص** (من التيرمنال، مش من المتصفح):

```bash
curl -s -D - -o /dev/null \
  -H "Origin: https://rawaj-menu.pages.dev" \
  https://rawaj-api.onrender.com/api/v1/health | grep -i access-control
```

- مفيش أي سطر `access-control-allow-origin` → القيمة مش مطابقة.
- فيه سطر بقيمة `*` → يعني `PUBLIC_CORS_ORIGIN` مش موجود أصلًا (الكود بيرجع
  مفتوح للكل لو المتغير فاضي). ده بيشتغل، بس مش اللي عايزينه في الإنتاج.

**الحل:**

1. **https://dashboard.render.com** → خدمتك → **Environment**.
2. `PUBLIC_CORS_ORIGIN` = `https://rawaj-menu.pages.dev`
   (ولو عندك دومين مخصص كمان: `https://rawaj-menu.pages.dev,https://menu.your-domain.com`
   — بفاصلة، من غير مسافات).
3. **Save**. Render بيعمل deploy جديد لوحده؛ استني لحد ما يخلص (Events).
4. اعملي refresh بـ `Ctrl+Shift+R` على الصفحة، أو جرّبي في نافذة خاصة.

**حاجات بتلخبط الناس:**
- `http://` بدل `https://`.
- `/` في آخر العنوان.
- اسم مشروع Cloudflare مختلف عن اللي كتبتيه (شوفيه من صفحة المشروع).
- روابط الـ Preview deployments: كل واحد له subdomain مختلف
  (`abc123.rawaj-menu.pages.dev`) ومش متغطي بأوريجن الإنتاج. لو محتاجة
  الـ preview تشتغل، ضيفي الـ subdomain بتاعه كأوريجن كمان.

---

## 2) أول cold start بعد ما الـ ping يقع

**العَرَض:** أول طلب في اليوم بياخد 30–90 ثانية، أو المتصفح بيعرض صفحة
"service is starting"، أو أول طلب بيرجع خطأ وبعدها كل حاجة تمام.

**السبب:** خدمة Render المجانية بتتوقف بعد **15 دقيقة** من غير أي traffic،
ووقت الرجوع حوالي **دقيقة**. وNeon كمان بينام بعد **5 دقايق** من غير
استعلامات، فأول استعلام بيصحّيه (ثانية أو اتنين). الاتنين مع بعض = أول طلب
بطيء.

**التشخيص:**

1. **https://cron-job.org** → الجوب → **Last execution**: لو آخر تنفيذ من
   ساعات، أو الحالة حمراء، يبقى الـ ping واقف. الأسباب الشائعة: الجوب
   **disabled**، أو العنوان اتغيّر، أو إيميل الحساب ما اتفعلش.
2. **https://dashboard.render.com** → خدمتك → **Logs**: هتلاقي
   `Spinning up service` مع الوقت.

**الحل الفوري:** افتحي `https://rawaj-api.onrender.com/api/v1/health` في
المتصفح، استني 60–90 ثانية، وجربي تاني. أول طلب ممكن يفشل مرة واحدة لأن
الاتصال بـ Neon لسه بيقوم — التاني بينجح.

**الحل الدائم:**

1. تأكدي إن الجوب في cron-job.org **enabled**، كل **10 دقايق**، والمسار
   `/api/v1/health` بالظبط.
2. شغّلي **إشعارات الفشل** على إيميلك، عشان تعرفي في نفس اليوم لو الـ ping
   وقف مش بعد أسبوع.
3. افتحي اللوج في Render من وقت للتاني — Render ممكن يعمل **restart** للخدمة
   المجانية من نفسه (ده موثّق عندهم)، وساعتها أول طلب بعد الـ restart بياخد
   نفس الدقيقة.

**ملاحظة على التجربة:** لو المحل بيفتح الصبح، أول واحد بيفتح التطبيق ممكن
يستنى دقيقة. الحل الوحيد إنك تسيبي الـ ping شغال 24/7 (وهو اللي بيعمل كده
أصلًا)، أو تدفعي لخطة مدفوعة — وده بره خطة "مجاني بالكامل".

---

## 3) ميجريشن فشل لأن الرابط المجمّع اتستخدم بدل المباشر

**العَرَض:** في **Logs** في Render:

```
startup migration failed; the API will retry on the first database request
```

ومعاها خطأ من psycopg2، و`/api/v1/health/db` بيرجع `503`، وأول طلب بيحتاج
قاعدة البيانات بيرجع `ERR_DATABASE_UNAVAILABLE`. الأخطاء اللي بتظهر عادةً:
`server closed the connection unexpectedly`، أو مشاكل مع transaction block،
أو اتصال بيتقطع في نص الميجريشن.

**السبب:** `BIZFLOW_MIGRATION_DATABASE_URL` مش متظبط (فالكود بيرجع يستخدم
`BIZFLOW_DATABASE_URL`)، أو اتحط فيه الرابط المجمّع بالغلط. الرابط المجمّع هو
PgBouncer في وضع transaction، وده مش مكان شغل الميجريشن — Neon نفسها بتقول
استخدم الـ direct للـ schema migrations.

**التشخيص:** في **https://dashboard.render.com** → خدمتك → **Environment**،
بصي على الـ host في المتغيرين:

| المتغير | الـ host لازم يكون |
|---|---|
| `BIZFLOW_DATABASE_URL` | فيه `-pooler` |
| `BIZFLOW_MIGRATION_DATABASE_URL` | **من غير** `-pooler` |

لو لقيتي `-pooler` في التاني، ده العطل.

**الحل:**

1. من **https://console.neon.tech** → مشروعك → **Connect** → اقفلي
   **Connection pooling** → انسخي الرابط.
2. في Render → **Environment** → الصقي الرابط في
   `BIZFLOW_MIGRATION_DATABASE_URL` → **Save**.
3. **Manual Deploy → Deploy latest commit** (أو **Restart**).
4. بعد الـ Restart، اتأكدي من قاعدة البيانات مباشرة:

   ```bash
   curl -s https://rawaj-api.onrender.com/api/v1/health/db
   # {"status":"ok","database":"reachable"}
   ```

   سطر `applied migrations [1, 2, 3, 4, 5, 6]` بيتكتب بمستوى info، ومش
   مضمون إنه يظهر في **Logs** (الافتراضي بيطلّع الأخطاء بس). اللي يظهر
   دايمًا هو الفشل: `startup migration failed`.

**حاجات مهمة:**
- كل الميجريشن بيمشي في **ترانزاكشن واحدة**، فلو فشل بيرجع كله — مش هتلاقي
  نص جداول. يعني إعادة التشغيل بعد تصحيح الرابط كافية.
- نفس القاعدة على السيد: `--database-url` لازم يكون **الرابط المباشر**، مش
  المجمّع.
- متغيّريش `BIZFLOW_DATABASE_URL` لمباشر كحل سريع: هتشتغل، بس الـ API هيفتح
  اتصال لكل طلب على compute صغير (0.25 CU) وده بيستهلك اتصالات Neon بسرعة
  على 512MB RAM. الميجريشن بس هو اللي محتاج المباشر.
