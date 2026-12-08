/* Public e-menu — plain JS, no build step.
 *
 * Flow: read the slug from ?m=, fetch the menu, let the customer build a cart,
 * post the order. Prices shown here are an estimate; the server re-prices every
 * line from its own table and returns the final total, which is what we show on
 * the confirmation screen.
 */
(function () {
  'use strict';

  var cfg = window.RAWAJ_MENU_CONFIG || {};
  var API_BASE = String(cfg.apiBase || '').replace(/\/+$/, '');
  var params = new URLSearchParams(window.location.search);
  var slug = String(params.get('m') || cfg.defaultSlug || '')
    .trim()
    .toLowerCase();
  var STORAGE_KEY = 'rawaj_menu_cart_' + (slug || 'unknown');

  var state = {
    menu: null,
    cart: {}, // itemId -> quantity
    externalRef: '',
    currency: 'EGP',
    submitting: false,
  };

  var ERROR_MESSAGES = {
    ERR_MENU_NOT_FOUND: 'المنيو ده مش موجود أو مش منشور.',
    ERR_MENU_CLOSED: 'المحل مش بياخد طلبات دلوقتي.',
    ERR_PUBLIC_MENU_ITEM_UNAVAILABLE: 'صنف في طلبك خلص. شيله وجرب تاني.',
    ERR_PUBLIC_MENU_UNKNOWN_ITEM: 'صنف في طلبك اتشال من المنيو. حدّث الصفحة وجرب تاني.',
    ERR_PUBLIC_MENU_BELOW_MINIMUM: 'إجمالي الطلب أقل من الحد الأدنى للمحل.',
    ERR_PUBLIC_MENU_BAD_PHONE: 'رقم الموبايل مش صحيح.',
    ERR_PUBLIC_MENU_EMPTY_CART: 'مفيش أصناف في الطلب.',
    ERR_PUBLIC_MENU_TABLE_REQUIRED: 'اكتب رقم الطاولة.',
    ERR_PUBLIC_MENU_ADDRESS_REQUIRED: 'اكتب عنوان التوصيل.',
    ERR_PUBLIC_MENU_BAD_QTY: 'الكمية لازم تكون بين 1 و 99.',
  };

  var $ = function (id) {
    return document.getElementById(id);
  };

  function money(minor) {
    var value = Number(minor || 0) / 100;
    return value.toLocaleString('ar-EG', {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    }) + ' ' + state.currency;
  }

  function newRef() {
    if (window.crypto && typeof window.crypto.randomUUID === 'function') {
      return window.crypto.randomUUID();
    }
    return 'ref-' + Date.now() + '-' + Math.random().toString(36).slice(2, 10);
  }

  function saveCart() {
    try {
      window.localStorage.setItem(
        STORAGE_KEY,
        JSON.stringify({ ref: state.externalRef, cart: state.cart })
      );
    } catch (e) {
      /* private mode: the cart just will not survive a reload */
    }
  }

  function loadCart() {
    try {
      var raw = window.localStorage.getItem(STORAGE_KEY);
      if (!raw) return;
      var parsed = JSON.parse(raw);
      if (parsed && parsed.cart && typeof parsed.cart === 'object') {
        state.cart = parsed.cart;
        state.externalRef = String(parsed.ref || '');
      }
    } catch (e) {
      /* ignore a corrupted cart */
    }
  }

  function allItems() {
    var out = [];
    (state.menu.sections || []).forEach(function (section) {
      (section.items || []).forEach(function (item) {
        out.push(item);
      });
    });
    return out;
  }

  function findItem(id) {
    var items = allItems();
    for (var i = 0; i < items.length; i++) {
      if (String(items[i].id) === String(id)) return items[i];
    }
    return null;
  }

  function cartLines() {
    return Object.keys(state.cart)
      .map(function (id) {
        var item = findItem(id);
        var qty = Number(state.cart[id] || 0);
        if (!item || qty <= 0) return null;
        return {
          item: item,
          quantity: qty,
          lineTotal: Number(item.price_minor || 0) * qty,
        };
      })
      .filter(Boolean);
  }

  function cartSubtotal() {
    return cartLines().reduce(function (sum, line) {
      return sum + line.lineTotal;
    }, 0);
  }

  function cartCount() {
    return cartLines().reduce(function (sum, line) {
      return sum + line.quantity;
    }, 0);
  }

  // ------------------------------------------------------------------ render

  function setStateMessage(id, text) {
    var node = $(id);
    if (!node) return;
    node.textContent = text || '';
    node.hidden = !text;
  }

  function renderMenu() {
    var menuNode = $('menu');
    menuNode.textContent = '';
    var sections = state.menu.sections || [];
    if (!sections.length) {
      setStateMessage('error', 'المنيو فاضي دلوقتي.');
      return;
    }
    sections.forEach(function (section) {
      var wrapper = document.createElement('section');
      wrapper.className = 'section';
      var heading = document.createElement('h2');
      heading.textContent = section.name_ar || '';
      wrapper.appendChild(heading);

      var list = document.createElement('div');
      list.className = 'items';
      (section.items || []).forEach(function (item) {
        list.appendChild(renderItem(item));
      });
      wrapper.appendChild(list);
      menuNode.appendChild(wrapper);
    });
  }

  function renderItem(item) {
    var card = document.createElement('article');
    card.className = 'item' + (item.is_available ? '' : ' item--out');

    var main = document.createElement('div');
    main.className = 'item__main';

    var name = document.createElement('p');
    name.className = 'item__name';
    name.textContent = item.name_ar || '';
    main.appendChild(name);

    if (item.description_ar) {
      var desc = document.createElement('p');
      desc.className = 'item__desc';
      desc.textContent = item.description_ar;
      main.appendChild(desc);
    }

    var price = document.createElement('p');
    price.className = 'item__price';
    price.textContent = money(item.price_minor);
    main.appendChild(price);

    if (!item.is_available) {
      var badge = document.createElement('p');
      badge.className = 'item__badge';
      badge.textContent = 'غير متاح حالياً';
      main.appendChild(badge);
    }
    card.appendChild(main);

    if (item.is_available && state.menu.shop.accepts_orders) {
      card.appendChild(renderQty(item));
    }
    return card;
  }

  function renderQty(item) {
    var wrap = document.createElement('div');
    wrap.className = 'qty';

    var minus = document.createElement('button');
    minus.type = 'button';
    minus.textContent = '−';
    minus.setAttribute('aria-label', 'تقليل ' + (item.name_ar || ''));
    minus.addEventListener('click', function () {
      addToCart(item.id, -1);
    });

    var count = document.createElement('span');
    count.textContent = String(state.cart[item.id] || 0);

    var plus = document.createElement('button');
    plus.type = 'button';
    plus.textContent = '+';
    plus.setAttribute('aria-label', 'زيادة ' + (item.name_ar || ''));
    plus.addEventListener('click', function () {
      addToCart(item.id, 1);
    });

    wrap.appendChild(minus);
    wrap.appendChild(count);
    wrap.appendChild(plus);
    return wrap;
  }

  function addToCart(itemId, delta) {
    var current = Number(state.cart[itemId] || 0);
    var next = Math.max(0, Math.min(99, current + delta));
    if (next === 0) {
      delete state.cart[itemId];
    } else {
      state.cart[itemId] = next;
    }
    if (!state.externalRef) state.externalRef = newRef();
    saveCart();
    renderMenu();
    renderCartBar();
    if (!$('sheet').hidden) renderSheet();
  }

  function renderCartBar() {
    var bar = $('cartbar');
    var count = cartCount();
    if (!count) {
      bar.hidden = true;
      return;
    }
    bar.hidden = false;
    $('cart-count').textContent = String(count);
    $('cart-total').textContent = money(cartSubtotal());
  }

  function renderSheet() {
    var lines = cartLines();
    var list = $('cart-lines');
    list.textContent = '';
    lines.forEach(function (line) {
      var li = document.createElement('li');
      var label = document.createElement('span');
      label.textContent = line.item.name_ar || '';
      var qty = document.createElement('span');
      qty.className = 'lines__qty';
      qty.textContent = '× ' + line.quantity;
      var total = document.createElement('span');
      total.textContent = money(line.lineTotal);
      li.appendChild(label);
      li.appendChild(qty);
      li.appendChild(total);
      list.appendChild(li);
    });

    var shop = state.menu.shop;
    var subtotal = cartSubtotal();
    var tax = Math.round((subtotal * Number(shop.tax_bps || 0)) / 10000);
    var service = Math.round((subtotal * Number(shop.service_fee_bps || 0)) / 10000);
    $('sum-subtotal').textContent = money(subtotal);
    $('sum-tax').textContent = money(tax);
    $('sum-service').textContent = money(service);
    $('sum-total').textContent = money(subtotal + tax + service);
  }

  // -------------------------------------------------------------------- load

  function showFatal(message) {
    setStateMessage('loading', '');
    setStateMessage('error', message);
  }

  function loadMenu() {
    if (!API_BASE) {
      showFatal('إعداد الصفحة ناقص: apiBase مش متظبط في config.js.');
      return;
    }
    if (!slug) {
      showFatal('الرابط ناقص كود المنيو (?m=slug).');
      return;
    }

    fetch(API_BASE + '/api/v1/public/menu/' + encodeURIComponent(slug), {
      headers: { Accept: 'application/json' },
    })
      .then(function (response) {
        return response.json().then(function (body) {
          return { ok: response.ok, status: response.status, body: body };
        });
      })
      .then(function (result) {
        if (!result.ok) {
          var code = (result.body && result.body.error_code) || '';
          showFatal(ERROR_MESSAGES[code] || 'مقدرناش نحمّل المنيو.');
          return;
        }
        state.menu = result.body;
        state.currency = (result.body.shop && result.body.shop.currency_code) || 'EGP';
        applyBranding(result.body.shop || {});
        setStateMessage('loading', '');
        renderMenu();
        renderCartBar();
      })
      .catch(function () {
        showFatal('مفيش اتصال بالسيرفر. جرّب تاني بعد شوية.');
      });
  }

  function applyBranding(shop) {
    if (shop.name_ar) {
      $('shop-name').textContent = shop.name_ar;
      document.title = shop.name_ar;
    }
    if (shop.description_ar) {
      $('shop-desc').textContent = shop.description_ar;
      $('shop-desc').hidden = false;
    }
    if (shop.accent_color) {
      document.documentElement.style.setProperty('--accent', shop.accent_color);
      var meta = document.querySelector('meta[name="theme-color"]');
      if (meta) meta.setAttribute('content', shop.accent_color);
    }
    if (shop.cover_image_url) {
      var cover = $('shop-cover');
      cover.style.backgroundImage = 'url("' + String(shop.cover_image_url).replace(/"/g, '') + '")';
      cover.hidden = false;
    }
    if (!shop.accepts_orders) {
      var bar = $('cartbar');
      bar.hidden = true;
      var note = document.createElement('p');
      note.className = 'state';
      note.textContent = 'المنيو للعرض بس، المحل مش بياخد طلبات دلوقتي.';
      $('menu').prepend(note);
    }
  }

  // ------------------------------------------------------------------ submit

  function selectedType() {
    var checked = document.querySelector('input[name="order_type"]:checked');
    return checked ? checked.value : 'TAKEAWAY';
  }

  function submitOrder(event) {
    event.preventDefault();
    if (state.submitting) return;

    var lines = cartLines();
    if (!lines.length) {
      setStateMessage('form-error', 'ضيف صنف واحد على الأقل.');
      return;
    }

    var name = $('customer-name').value.trim();
    var phone = $('customer-phone').value.trim();
    var type = selectedType();
    var table = $('table-number').value.trim();
    var address = $('delivery-address').value.trim();
    var notes = $('order-notes').value.trim();

    if (!name) {
      setStateMessage('form-error', 'اكتب اسمك.');
      return;
    }
    if (phone.replace(/\D/g, '').length < 7) {
      setStateMessage('form-error', ERROR_MESSAGES.ERR_PUBLIC_MENU_BAD_PHONE);
      return;
    }
    if (type === 'DINE_IN' && !table) {
      setStateMessage('form-error', ERROR_MESSAGES.ERR_PUBLIC_MENU_TABLE_REQUIRED);
      return;
    }
    if (type === 'DELIVERY' && !address) {
      setStateMessage('form-error', ERROR_MESSAGES.ERR_PUBLIC_MENU_ADDRESS_REQUIRED);
      return;
    }

    setStateMessage('form-error', '');
    state.submitting = true;
    $('submit-order').disabled = true;
    $('submit-order').textContent = 'بنبعت الطلب…';

    var payload = {
      external_ref: state.externalRef || (state.externalRef = newRef()),
      customer_name: name,
      customer_phone: phone,
      order_type: type,
      table_number: type === 'DINE_IN' ? table : null,
      delivery_address: type === 'DELIVERY' ? address : null,
      notes: notes || null,
      items: lines.map(function (line) {
        return { item_id: line.item.id, quantity: line.quantity };
      }),
    };

    fetch(API_BASE + '/api/v1/public/menu/' + encodeURIComponent(slug) + '/orders', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify(payload),
    })
      .then(function (response) {
        return response.json().then(function (body) {
          return { ok: response.ok, body: body };
        });
      })
      .then(function (result) {
        if (!result.ok) {
          var code = (result.body && result.body.error_code) || '';
          setStateMessage(
            'form-error',
            ERROR_MESSAGES[code] || 'مقدرناش نبعت الطلب. جرّب تاني.'
          );
          return;
        }
        showConfirmation(result.body);
      })
      .catch(function () {
        setStateMessage(
          'form-error',
          'الطلب مظبطش يتبعت. اتأكد من النت وجرب تاني — مش هيتسجل مرتين.'
        );
      })
      .then(function () {
        state.submitting = false;
        $('submit-order').disabled = false;
        $('submit-order').textContent = 'تأكيد الطلب';
      });
  }

  function showConfirmation(order) {
    $('sheet-body').hidden = true;
    $('sheet-done').hidden = false;
    $('done-number').textContent = order.order_number || '';
    $('done-total').textContent = money(order.total_minor);
    $('done-note').textContent = order.duplicate
      ? 'الطلب ده كان مسجل عندنا بالفعل، فمفيش نسخة تانية.'
      : 'هنكلمك على الرقم اللي كتبته لو احتجنا حاجة.';
    state.cart = {};
    state.externalRef = '';
    saveCart();
    renderCartBar();
    renderMenu();
  }

  // -------------------------------------------------------------------- boot

  function openSheet() {
    if (!cartCount()) return;
    $('sheet-done').hidden = true;
    $('sheet-body').hidden = false;
    renderSheet();
    $('sheet').hidden = false;
  }

  function closeSheet() {
    $('sheet').hidden = true;
  }

  function bindEvents() {
    $('open-cart').addEventListener('click', openSheet);
    $('close-cart').addEventListener('click', closeSheet);
    $('done-close').addEventListener('click', closeSheet);
    $('order-form').addEventListener('submit', submitOrder);

    document.querySelectorAll('input[name="order_type"]').forEach(function (input) {
      input.addEventListener('change', function () {
        var type = selectedType();
        $('table-field').hidden = type !== 'DINE_IN';
        $('address-field').hidden = type !== 'DELIVERY';
      });
    });

    $('sheet').addEventListener('click', function (event) {
      if (event.target === $('sheet')) closeSheet();
    });
  }

  loadCart();
  bindEvents();
  loadMenu();
})();
