# نشر المنيو الإلكتروني — Cloudflare Pages أولاً

المنيو الإلكتروني وشين:

- **الباك إند** (`backend/`): API عام للقراءة والطلب، من غير توكن جهاز.
- **صفحة الويب** (`web_menu/`): موقع ثابت (HTML/CSS/JS) بيقرأ من الـ API.

**الصفحة مش منشورة من عندي** — مفيش استضافة ولا دومين في البيئة اللي اشتغلت فيها. الخطوات دي هي اللي تنفذيها.

---

## ليه Cloudflare Pages

| | Cloudflare Pages (Free) | Vercel (Hobby) |
|---|---|---|
| الاستخدام التجاري | **مسموح** | **ممنوع** — الخطة Hobby للاستخدام الشخصي/غير التجاري |
| طلبات الملفات الثابتة | غير محدودة | محدودة بحصة الاستخدام |
| الـ bandwidth | غير محدود | محدود |
| التكلفة لو تجاري | 0 | 20$+/شهر (Pro) |

النظام ده بتتبيعي بيه ل مطاعم بتدفع، يعني استخدام تجاري بحت. على Vercel ده يحتاج Pro، وعلى Cloudflare Pages الخطة المجانية كفاية.

**الحدود على الخطة المجانية** (من [صفحة الحدود الرسمية](https://developers.cloudflare.com/pages/platform/limits/)، اتأكدت منها في ديسمبر 2026):

- 500 عملية بناء شهرياً، بناء واحد في المرة (بيخلص أقصى 20 دقيقة).
- 20,000 ملف للموقع، 25 MiB كحد أقصى للملف.
- طلبات الملفات الثابتة والـ bandwidth غير محدودة.
- إضافة دومين مخصص متاحة على الخطة المجانية.

**مش محتاجة Pages Functions:** الصفحة بتكلّم الـ API بتاعك مباشرة من المتصفح، فمفيش Functions ولا Workers، وبالتالي حصة الـ 100k طلب/يوم بتاعة Workers مش داخلة في الحساب خالص.

---

> **للدليل الكامل من الصفر** (الباك إند على Railway + قاعدة البيانات + أول شركة + المنيو + الصفحة): `docs/DEPLOY_BACKEND_AND_MENU_AR.md`. الملف ده بيركّز على Cloudflare Pages نفسها.

## 1. النشر على Cloudflare Pages — من Git

1. اعملي حساب على [dash.cloudflare.com](https://dash.cloudflare.com) (مجاني، مفيش كارت).
2. من القائمة: **Workers & Pages** → **Create** → تبويب **Pages** → **Connect to Git**.
3. اربطي GitHub واختاري ريبو RAWAJ.
4. إعدادات البناء:
   - **Project name:** `rawaj-menu` (هيحدد الدومين `rawaj-menu.pages.dev`).
   - **Production branch:** `main`.
   - **Framework preset:** `None`.
   - **Build command:** `node build-config.mjs`
   - **Build output directory:** `.`
   - **Root directory (Advanced):** `web_menu`
5. **Environment variables** (Production و Preview):
   - `PUBLIC_MENU_API_BASE` = `https://api.your-domain.com` (عنوان الباك إند بتاعك، من غير `/` في الآخر)
   - `PUBLIC_MENU_DEFAULT_SLUG` = اختياري، لو عايزة منيو معين يفتح من غير `?m=`
6. **Save and Deploy**. أول بناء بياخد ثواني لأن مفيش build فعلي — `build-config.mjs` بيكتب `config.js` من المتغيرات وبس.
7. الرابط: `https://rawaj-menu.pages.dev/?m=<slug>`

**ليه `build-config.mjs`:** الملفات الثابتة مبيقراش المتغيرات وقت التشغيل، فالسكربت بيحوّل `PUBLIC_MENU_API_BASE` لـ `config.js` وقت البناء. لو المتغير مش موجود، بيسيب `config.js` اللي في الريبو زي ما هو (مفيد للتجربة المحلية).

---

## 2. النشر بدون Git (Direct Upload)

لو مش عايزة تربطي الريبو:

```bash
cd web_menu
PUBLIC_MENU_API_BASE=https://api.your-domain.com node build-config.mjs
npx wrangler pages deploy . --project-name rawaj-menu
```

`wrangler` هيسألك تسجلي دخول أول مرة. بعد كده أي تحديث: نفس الأمرين.

---

## 3. دومين مخصص

1. **Pages → المشروع → Custom domains → Set up a custom domain**.
2. اكتبي `menu.your-domain.com`.
3. لو الدومين على Cloudflare: الصفحة بتضيف الـ DNS record لوحدها.
   لو على مزود تاني: ضيفي `CNAME` يشاور على `rawaj-menu.pages.dev`.
4. شهادة SSL بتطلع تلقائياً (Universal SSL). استنى دقايق لحد ما الحالة تبقى **Active**.

الرابط النهائي للعميل: `https://menu.your-domain.com/?m=<slug>`

---

## 4. إعدادات الباك إند (FastAPI)

| المتغير | القيمة | ليه |
|---|---|---|
| `BIZFLOW_DATABASE_URL` | `postgresql://user:pass@host/db` | قاعدة البيانات. **مش** `DATABASE_URL` — التطبيق مش بيقرا الاسم ده (شوفي `backend/app/config.py`) |
| `PUBLIC_CORS_ORIGIN` | `https://menu.your-domain.com,https://rawaj-menu.pages.dev` | يسمح للصفحة تكلّم الـ API. **قائمة مفصولة بفواصل** مسموحة، عشان تشتغل على الدومين المخصص ودومين pages.dev في نفس الوقت |
| `BIZFLOW_ENFORCE_HTTPS` | `true` | إجباري في الإنتاج |
| `BIZFLOW_ENV` | `production` | بيفعّل فحص قوة مفتاح التوقيع |

الـ API بيرجّع على كل رد:

```
Access-Control-Allow-Origin: <الأوريجن بتاع الطلب لو موجود في القائمة>
Access-Control-Allow-Methods: GET, POST, OPTIONS
Access-Control-Allow-Headers: Content-Type, Authorization
Access-Control-Max-Age: 86400
Vary: Origin
```

`OPTIONS` بيرجع `204` قبل أي تحقق تاني، فالـ preflight بيمشي حتى لو التوكن مش موجود (المسارات العامة مش محتاجة توكن أصلاً).

**لو الأوريجن غلط**، المتصفح بيرفض الطلب ورسالة CORS بتظهر في الـ console. أسرع تشخيص: افتحي Network tab وشوفي الطلب بيخرج ولا بيتمنع قبل ما يخرج، وشوفي قيمة `Access-Control-Allow-Origin` في الرد.

**ملاحظة على الـ database:** على PostgreSQL، الطبقة الجديدة في `backend/app/database.py` بتحوّل `?` لـ `%s` وبتوفّر `conn.execute()` لاتصال psycopg2، فالـ `sync_engine` المفروض يشتغل على Postgres. الحل ده متجرب على اتصال مزيف مش على سيرفر Postgres حقيقي — أول نشر هو الاختبار. تفاصيل النشر الكامل على Railway في `docs/DEPLOY_BACKEND_AND_MENU_AR.md`.

---

## 5. ربط التطبيق بالرابط

التطبيق بيبني رابط العميل من إعداد وقت البناء:

```bash
flutter build windows --release \
  --dart-define=PUBLIC_MENU_BASE_URL=https://menu.your-domain.com/?m=
```

لو منيو معين على دومين خاص بيه، اكتبي الرابط الكامل في شاشة المنيو → "تعديل الرابط العام"، وهو اللي يظهر للعميل بدل المُولّد.

---

## 6. اختبار بعد النشر

```bash
# 1) الصفحة بتفتح
curl -s -o /dev/null -w "%{http_code}\n" "https://menu.your-domain.com/?m=qahwa-main"

# 2) الـ API بيرد (من غير توكن)
curl -s https://api.your-domain.com/api/v1/public/menu/qahwa-main | head -c 300

# 3) الـ CORS متظبط على الدومين الصح
curl -s -D - -o /dev/null -H "Origin: https://menu.your-domain.com" \
  https://api.your-domain.com/api/v1/public/menu/qahwa-main | grep -i access-control
```

بعد كده: افتحي الرابط من موبايل حقيقي على شبكة موبايل، اعمل طلب، وتأكدي إنه اتسجل.

---

## 7. تحذير مهم لو هتضيفي دفع أونلاين

شروط Cloudflare بتمنع **جمع أو معالجة بيانات الكروت** على الخدمات المجانية. يعني:

- ممنوع تحطي فورم لإدخال رقم الكارت جوه صفحة المنيو.
- لو هتضيفي دفع بالكارت، لازم الطلب يتسلّم لصفحة دفع مستضافة عند مزود دفع (Stripe Checkout، Paymob Hosted، Fawry، وما شابه)، والمزوّد هو اللي بيجمع بيانات الكارت، مش صفحتك.
- الحل التاني: العميل يدفع كاش/عند الاستلام، والصفحة تفضل زي ما هي.

**الصفحة الحالية مبتاخدش أي دفع** — بتسجل الطلب بس، والدفع بيتحسب في المحل. ده مقصود ومتوافق مع الشروط.

---

## 8. البدائل (لو Cloudflare مش مناسب)

### Netlify (Free)

الخطة المجانية بتسمح بالاستخدام التجاري، والخطوات في `web_menu/netlify.toml` جاهزة:

1. **Sites → Add new site → Deploy manually** واسحبي مجلد `web_menu/` (بعد `node build-config.mjs`).
2. أو **Import from Git**: Base directory `web_menu`، Build command `node build-config.mjs`، Publish directory `web_menu`.
3. المتغيرات: نفس `PUBLIC_MENU_API_BASE`.
4. حدّثي `PUBLIC_CORS_ORIGIN` بدومين Netlify.

### Vercel — **اقرأي ده الأول**

خطة **Hobby مجانية لكن للاستخدام الشخصي أو غير التجاري فقط** حسب [شروط الخدمة](https://vercel.com/legal/terms) و[صفحة الخطط](https://vercel.com/docs/plans/hobby). بيع نظام POS لمطاعم = استخدام تجاري، يعني محتاجة **Pro بـ 20$/شهر**. لو هتستخدميها للعرض التجريبي بس (ديمو لمطعم واحد مش بيدفع)، الـ Hobby مقبول؛ أول عميل بيدفع يبقى ترقية أو نقل.

الخطوات لو اخترتيها: Framework Preset `Other` · Root Directory `web_menu` · Build Command `node build-config.mjs` · Output Directory `.` · Environment Variable `PUBLIC_MENU_API_BASE`.

### سيرفرك

الملفات ثابتة، فأي ويب سيرفر بيعمل الشغل. Nginx:

```nginx
server {
    listen 443 ssl;
    server_name menu.your-domain.com;
    root /var/www/rawaj-web-menu;
    index index.html;
    location / { try_files $uri $uri/ /index.html; }
    location ~* \.(css|js)$ { expires 1h; add_header Cache-Control "public"; }
}
```

انسخي محتوى `web_menu/` إلى `/var/www/rawaj-web-menu/` بعد `node build-config.mjs`، وبعدها `certbot --nginx`.

---

## 9. قبل ما تسلمي الرابط لعميل

- المنيو منشور (`is_published`) وفيه أصناف متاحة.
- `config.js` على الموقع المنشور فيه `apiBase` الصح بـ https (افتحي `https://menu.your-domain.com/config.js` واتأكدي بعينك).
- `PUBLIC_CORS_ORIGIN` فيه الدومين المنشور بالظبط (بما فيهم `https://`).
- جرّبي الطلب من موبايل حقيقي على شبكة موبايل.
- الطلبات بتتحفظ على السيرفر وبتتسحب بـ `GET /api/v1/emenus/orders?slug=...`. **السحب ده لسه مش متوصل أوتوماتيك في واجهة التطبيق** (محتاج تخزين آمن لتوكن الجهاز) — شوفي آخر قسم في سجل التغييرات.
