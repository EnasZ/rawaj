# صفحة المنيو العامة (web_menu)

صفحة ثابتة (HTML/CSS/JS) من غير أدوات بناء، بتقرأ المنيو من الـ API وتاخد طلبات.
الهدف بتاعها على Cloudflare Pages.

## الملفات

| الملف | وظيفته |
|---|---|
| `index.html` | الصفحة، RTL، viewport للموبايل |
| `styles.css` | التنسيق |
| `app.js` | بيجيب المنيو، السلة، تأكيد الطلب |
| `config.js` | `apiBase` و`defaultSlug` — **نقطة التغيير الوحيدة** لعنوان الـ API |
| `build-config.mjs` | بيكتب `config.js` من متغير البيئة `PUBLIC_MENU_API_BASE` وقت البناء |
| `_headers` | هيدرز الأمان والكاش لـ Cloudflare Pages |
| `_redirects` | فاضي بقصد: الصفحة مفيهاش مسارات |

## المسارات اللي بتستخدمها من الـ API

- `GET  /api/v1/public/menu/{slug}`
- `POST /api/v1/public/menu/{slug}/orders`

الاتنين عامين، مش محتاجين توكن.

## إعدادات Cloudflare Pages

| الإعداد | القيمة |
|---|---|
| Framework preset | `None` |
| Build command | `node build-config.mjs` |
| Build output directory | `.` |
| Root directory (Advanced) | `web_menu` |
| Environment variable | `PUBLIC_MENU_API_BASE` = `https://rawaj-api.onrender.com` |

## تشغيل محلي

```bash
# من جذر الريبو
python3 -m http.server 5500 --directory web_menu
# افتحي http://localhost:5500/?m=<slug>
```

محليًا: إما تحطي `PUBLIC_MENU_API_BASE` وتشغّلي `node build-config.mjs`، أو تغيّري
السطر `apiBase` في `config.js` لـ `http://127.0.0.1:8000`.
