# تشيك ليست بعد النشر

خدي دول بالترتيب. كل بند فيه الأمر أو الشاشة اللي تأكد بيه، ومش محتاجة أي
أداة غير المتصفح والتيرمنال.

## 1) الـ API صاحي؟

```bash
curl -s -o /dev/null -w "%{http_code}  %{time_total}s\n" \
  https://rawaj-api.onrender.com/api/v1/health
```

- المتوقع: `200` وزمن أقل من ثانيتين (لو الخدمة صاحية).
- أو افتحي نفس الرابط في المتصفح. لازم تشوفي:

```json
{"status":"ok","service":"bizflow-central-sync","version":"1.0.0"}
```

- كمان: **https://cron-job.org** → الجوب → **Last execution** لازم تكون `200`
  ووقتها قريب (أقل من 10 دقايق).

## 2) قاعدة البيانات موصولة؟

مرة واحدة بإيدك (متحطيهاش في الـ cron):

```bash
curl -s https://rawaj-api.onrender.com/api/v1/health/db
```

- المتوقع: `{"status":"ok","database":"reachable"}`
- لو رجع `503` و`"database":"unreachable"`: الرابط غلط، أو Neon نايم، أو حد
  الـ CU-hours خلص. شوفي `TROUBLESHOOTING_AR.md`.

## 3) الصفحة بتفتح؟

افتحي:

```
https://rawaj-menu.pages.dev/?m=main
```

| اللي شايفاه | معناه |
|---|---|
| المنيو وأصنافه | تمام، كمّلي |
| "إعداد الصفحة ناقص: apiBase مش متظبط" | متغير `PUBLIC_MENU_API_BASE` مش موجود وقت البناء |
| "المنيو ده مش موجود أو مش منشور" | الصفحة والـ API شغالين، بس لسه ما نشرتيش المنيو من التطبيق |
| "مفيش اتصال بالسيرفر" | الصفحة بتكلّم عنوان غلط أو الـ API نايم |

وتأكدي إن العنوان اتكتب صح وقت البناء:

```
https://rawaj-menu.pages.dev/config.js
```

لازم تلاقي فيه `apiBase: "https://rawaj-api.onrender.com"` — مش فاضي ومش
`127.0.0.1`.

## 4) الصفحة بتوصل للـ API فعلًا؟

**من المتصفح:** F12 → **Network** → اعملي refresh → دوّري على الطلب
`/api/v1/public/menu/main`:

- **Status:** `200`
- في **Response Headers**: `access-control-allow-origin: https://rawaj-menu.pages.dev`

**من التيرمنال:**

```bash
curl -s -D - -o /dev/null \
  -H "Origin: https://rawaj-menu.pages.dev" \
  https://rawaj-api.onrender.com/api/v1/health | grep -i access-control
```

- لو طلع `access-control-allow-origin`، الـ CORS متظبط.
- لو مفيش أي سطر، `PUBLIC_CORS_ORIGIN` مش مطابق → `TROUBLESHOOTING_AR.md` (1).

**آخر اختبار حقيقي:** افتحي اللينك من موبايل على شبكة موبايل (مش واي فاي
المحل)، اعملي طلب، وتأكدي إنه ظهر في شاشة **طلبات المنيو** في التطبيق.

## 5) أول طلب طلع بطيء — طبيعي ولا مشكلة؟

الطبيعي على الخطة المجانية:

| الحالة | الوقت المتوقع |
|---|---|
| الخدمة صاحية | أقل من ثانية |
| الخدمة كانت نايمة (Render) | 30–90 ثانية، والمتصفح بيعرض صفحة تحميل |
| Neon كان نايم بس Render صاحي | ثانية لثانيتين زيادة |

اللي تعمليه لو الطلب أخد أكتر من دقيقتين:

1. **https://cron-job.org** → الجوب **enabled**؟ وآخر تنفيذ امتى؟ لو آخر تنفيذ
   من ساعات، الـ ping واقف.
2. **https://dashboard.render.com** → خدمتك → **Logs**: دوّري على
   `Spinning up service` أو `Application startup complete`.
3. لو الرد كان `503` و`ERR_DATABASE_UNAVAILABLE`: استني 10 ثواني وجربي تاني
   (الكود بيعيد محاولة الاتصال بـ Neon 3 مرات لوحده).
4. قيسي بالملي:

```bash
curl -s -o /dev/null -w "%{http_code}  %{time_total}s\n" \
  https://rawaj-api.onrender.com/api/v1/health
```

5. لو الخدمة صاحية وبطيئة باستمرار: شوفي **Metrics** في Render — 512MB RAM
   و0.1 CPU بس، فمفيش داعي تشغّلي حاجة تقيلة جانبها.
