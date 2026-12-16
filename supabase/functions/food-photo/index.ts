// КБЖУfidle: распознавание еды по фото через GigaChat (Сбер) или Google Gemini.
// Приложение присылает фото (base64) и выбранную модель ("gigachat" или "gemini"),
// функция возвращает список блюд с граммами и КБЖУ на 100 г.
// Если у выбранной модели не задан ключ или она не ответила, функция пробует вторую.
//
// Gemini: секрет GEMINI_KEY — ключ из Google AI Studio (aistudio.google.com → Get API key).
// Необязательный секрет GEMINI_MODEL — имя модели (по умолчанию пробуем gemini-flash-latest и запасные).
//
// GigaChat:
// Секрет GIGACHAT_KEY — «Authorization key» из личного кабинета GigaChat (scope GIGACHAT_API_PERS).
// Необязательные секреты: GIGACHAT_MODEL (по умолчанию GigaChat-2-Max), GIGACHAT_SCOPE,
// GIGACHAT_CA — текст корневого сертификата Минцифры (PEM), если без него не получается соединиться.

// Доступ: только у кого есть Pro, не больше 7 фото в день — это считает база (photo_take в setup.sql).
// Если в базе ещё нет обновления 1.9.0, пускаем только этот адрес:
const ALLOWED = ['fdleqizay@gmail.com'];

const OAUTH_URL = 'https://ngw.devices.sberbank.ru:9443/api/v2/oauth';
const API_BASES = ['https://api.giga.chat/v1', 'https://gigachat.devices.sberbank.ru/api/v1'];
const CA_URLS = [
  'https://gu-st.ru/content/lending/russian_trusted_root_ca_pem.crt',
  'https://gu-st.ru/content/lending/russian_trusted_sub_ca_pem.crt',
];
const UA = 'KBZHUfidle/1.0';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function reply(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json; charset=utf-8' } });
}

// ---------- Соединение с GigaChat (сертификат Минцифры) ----------
// deno-lint-ignore no-explicit-any
let caClient: any = null;
let caTried = false;

async function getCaClient() {
  if (caTried) return caClient;
  caTried = true;
  // deno-lint-ignore no-explicit-any
  const D = Deno as any;
  if (typeof D.createHttpClient !== 'function') return null;
  const certs: string[] = [];
  const fromSecret = Deno.env.get('GIGACHAT_CA');
  if (fromSecret && fromSecret.includes('BEGIN CERTIFICATE')) certs.push(fromSecret);
  if (certs.length === 0) {
    for (const u of CA_URLS) {
      try {
        const r = await fetch(u, { headers: { 'User-Agent': UA } });
        const t = await r.text();
        if (t.includes('BEGIN CERTIFICATE')) certs.push(t);
      } catch (_) { /* пропускаем */ }
    }
  }
  if (certs.length === 0) return null;
  try { caClient = D.createHttpClient({ caCerts: certs }); } catch (_) { caClient = null; }
  return caClient;
}

function why(e: unknown) {
  // deno-lint-ignore no-explicit-any
  const c = (e as any)?.cause;
  return c ? `${e} (${c})` : String(e);
}

function isTlsError(e: unknown) {
  const s = why(e).toLowerCase();
  return s.includes('certificate') || s.includes('tls') || s.includes('ssl') || s.includes('unknownissuer') || s.includes('invalid peer');
}

let useCa = false;
async function gfetch(url: string, init: RequestInit): Promise<Response> {
  if (!useCa) {
    try {
      return await fetch(url, init);
    } catch (e) {
      if (!isTlsError(e)) throw new Error(`Нет связи с GigaChat: ${why(e)}`);
      useCa = true;
    }
  }
  const client = await getCaClient();
  if (!client) throw new Error('Не удалось проверить сертификат GigaChat (нужен сертификат Минцифры).');
  try {
    // deno-lint-ignore no-explicit-any
    return await fetch(url, { ...init, client } as any);
  } catch (e) {
    throw new Error(`Нет связи с GigaChat: ${why(e)}`);
  }
}

// ---------- Токен ----------
let token = '';
let tokenUntil = 0;

async function getToken(): Promise<string> {
  if (token && Date.now() < tokenUntil - 60_000) return token;
  let key = (Deno.env.get('GIGACHAT_KEY') ?? '').trim();
  if (!key) throw new Error('В Supabase не задан секрет GIGACHAT_KEY.');
  key = key.replace(/^basic\s+/i, '');
  const scope = (Deno.env.get('GIGACHAT_SCOPE') ?? 'GIGACHAT_API_PERS').trim();
  const r = await gfetch(OAUTH_URL, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json',
      'RqUID': crypto.randomUUID(),
      'Authorization': `Basic ${key}`,
      'User-Agent': UA,
    },
    body: new URLSearchParams({ scope }),
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`GigaChat не выдал токен (${r.status}): ${t.slice(0, 200)}`);
  const j = JSON.parse(t);
  token = j.access_token;
  tokenUntil = Number(j.expires_at) || Date.now() + 25 * 60_000;
  return token;
}

// ---------- Запросы к API (пробуем новый адрес, затем старый) ----------
let baseIdx = 0;
async function api(path: string, init: RequestInit): Promise<Response> {
  let lastErr: unknown = null;
  for (let i = baseIdx; i < API_BASES.length; i++) {
    try {
      const r = await gfetch(API_BASES[i] + path, init);
      if (r.status === 404 && i + 1 < API_BASES.length) { lastErr = new Error('404'); continue; }
      baseIdx = i;
      return r;
    } catch (e) {
      lastErr = e;
    }
  }
  throw lastErr ?? new Error('GigaChat недоступен');
}

const PROMPT = `Ты диетолог. На фото еда. Определи каждое отдельное блюдо или продукт на фото и оцени его вес в граммах по размеру порции (тарелка обычно 24–26 см, вилка 19 см).
Для каждого укажи типичную пищевую ценность НА 100 ГРАММ: белки, жиры, углеводы в граммах и калории.
Ответь ТОЛЬКО JSON без пояснений и без markdown, строго в формате:
{"items":[{"name":"название по-русски","grams":150,"p":0,"f":0,"c":0,"kcal":0}]}
Если на фото нет еды, ответь {"items":[]}.`;

function num(x: unknown) {
  const n = typeof x === 'number' ? x : parseFloat(String(x ?? '').replace(',', '.'));
  return Number.isFinite(n) && n >= 0 ? Math.round(n * 10) / 10 : 0;
}

function parseItems(text: string) {
  const s = text.indexOf('{'), e = text.lastIndexOf('}');
  if (s < 0 || e <= s) return null;
  try {
    const j = JSON.parse(text.slice(s, e + 1));
    const arr = Array.isArray(j) ? j : j.items;
    if (!Array.isArray(arr)) return null;
    return arr
      // deno-lint-ignore no-explicit-any
      .map((x: any) => ({
        name: String(x.name ?? x.title ?? '').trim().slice(0, 80),
        grams: num(x.grams ?? x.weight),
        p: num(x.p ?? x.protein), f: num(x.f ?? x.fat), c: num(x.c ?? x.carbs), kcal: num(x.kcal ?? x.calories),
      }))
      .filter((x) => x.name);
  } catch (_) {
    return null;
  }
}

// ---------- GigaChat ----------
async function askGigaChat(bytes: Uint8Array<ArrayBuffer>, mime: string): Promise<{ answer: string; model: string }> {
  let fileId = '';
  try {
    const tk = await getToken();
    const h = { Authorization: `Bearer ${tk}`, 'User-Agent': UA, Accept: 'application/json' };

    // Загружаем фото в GigaChat.
    const fd = new FormData();
    const ext = mime.split('/')[1] === 'jpeg' ? 'jpg' : mime.split('/')[1];
    fd.append('file', new Blob([bytes], { type: mime }), `food.${ext}`);
    fd.append('purpose', 'general');
    const up = await api('/files', { method: 'POST', headers: h, body: fd });
    const upText = await up.text();
    if (!up.ok) throw new Error(`GigaChat не принял фото (${up.status}): ${upText.slice(0, 200)}`);
    fileId = JSON.parse(upText).id;

    // Спрашиваем модель.
    const model = (Deno.env.get('GIGACHAT_MODEL') ?? 'GigaChat-2-Max').trim();
    const r = await api('/chat/completions', {
      method: 'POST',
      headers: { ...h, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        model,
        temperature: 0.1,
        messages: [{ role: 'user', content: PROMPT, attachments: [fileId] }],
      }),
    });
    const t = await r.text();
    if (!r.ok) throw new Error(`GigaChat вернул ошибку (${r.status}): ${t.slice(0, 200)}`);
    return { answer: String(JSON.parse(t).choices?.[0]?.message?.content ?? ''), model };
  } finally {
    // Удаляем фото из GigaChat.
    if (fileId) {
      try {
        const tk = await getToken();
        await api(`/files/${fileId}/delete`, { method: 'POST', headers: { Authorization: `Bearer ${tk}`, 'User-Agent': UA } });
      } catch (_) { /* не страшно */ }
    }
  }
}

// ---------- Google Gemini ----------
const GEMINI_URL = 'https://generativelanguage.googleapis.com/v1beta/models';
// Если модель не найдена (404) или кончился бесплатный лимит (429) — пробуем следующую.
const GEMINI_MODELS = ['gemini-flash-latest', 'gemini-3.5-flash', 'gemini-2.5-flash', 'gemini-flash-lite-latest', 'gemini-3.1-flash-lite', 'gemini-2.5-flash-lite'];

async function askGemini(image: string, mime: string): Promise<{ answer: string; model: string }> {
  const key = (Deno.env.get('GEMINI_KEY') ?? '').trim();
  if (!key) throw new Error('В Supabase не задан секрет GEMINI_KEY.');
  const own = (Deno.env.get('GEMINI_MODEL') ?? '').trim();
  const models = own ? [own, ...GEMINI_MODELS.filter((m) => m !== own)] : GEMINI_MODELS;
  let last = '';
  for (const model of models) {
    let r: Response;
    try {
      r = await fetch(`${GEMINI_URL}/${model}:generateContent`, {
        method: 'POST',
        headers: { 'x-goog-api-key': key, 'Content-Type': 'application/json' },
        body: JSON.stringify({
          contents: [{ role: 'user', parts: [{ text: PROMPT }, { inline_data: { mime_type: mime, data: image } }] }],
          generationConfig: { temperature: 0.1, responseMimeType: 'application/json' },
        }),
      });
    } catch (e) {
      throw new Error(`Нет связи с Gemini: ${why(e)}`);
    }
    const t = await r.text();
    if (r.status === 404 || r.status === 429) {
      last = r.status === 429 ? 'Gemini: на сегодня закончился бесплатный лимит.' : `Gemini: модель ${model} не найдена.`;
      continue;
    }
    if (!r.ok) {
      if (t.includes('location is not supported')) throw new Error('Gemini недоступен из страны, где стоит сервер Supabase.');
      if (r.status === 400 && t.includes('API_KEY')) throw new Error('Gemini не принял ключ GEMINI_KEY — проверьте его в Supabase.');
      if (r.status === 403) throw new Error(`Gemini отказал в доступе (403): ${t.slice(0, 200)}`);
      throw new Error(`Gemini вернул ошибку (${r.status}): ${t.slice(0, 200)}`);
    }
    const j = JSON.parse(t);
    // deno-lint-ignore no-explicit-any
    const parts = (j.candidates?.[0]?.content?.parts ?? []) as any[];
    const answer = parts.filter((p) => !p.thought && typeof p.text === 'string').map((p) => p.text).join('');
    if (!answer) {
      const why2 = j.promptFeedback?.blockReason ?? j.candidates?.[0]?.finishReason ?? 'пустой ответ';
      throw new Error(`Gemini не ответил (${why2}).`);
    }
    return { answer, model };
  }
  throw new Error(last || 'Gemini недоступен.');
}

const ENGINES: Record<string, { name: string; hasKey: () => boolean }> = {
  gigachat: { name: 'GigaChat', hasKey: () => !!(Deno.env.get('GIGACHAT_KEY') ?? '').trim() },
  gemini: { name: 'Gemini', hasKey: () => !!(Deno.env.get('GEMINI_KEY') ?? '').trim() },
};

// ---------- Основной обработчик ----------
Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return reply({ error: 'Только POST' }, 405);

  // 1. Кто спрашивает: проверяем вход пользователя в Supabase.
  const auth = req.headers.get('Authorization') ?? '';
  const sbUrl = Deno.env.get('SUPABASE_URL')!;
  const anon = Deno.env.get('SUPABASE_ANON_KEY') ?? '';
  let email = '';
  try {
    const u = await fetch(`${sbUrl}/auth/v1/user`, { headers: { Authorization: auth, apikey: anon } });
    if (u.ok) email = String((await u.json()).email ?? '').toLowerCase();
  } catch (_) { /* ниже ответим 401 */ }
  if (!email) return reply({ error: 'Войдите в аккаунт.' }, 401);

  // 2. Фото и выбранная модель.
  let image = '', mime = 'image/jpeg', want = 'gigachat';
  try {
    const b = await req.json();
    image = String(b.image ?? '');
    if (b.mime) mime = String(b.mime);
    if (String(b.model ?? '').toLowerCase() === 'gemini') want = 'gemini';
  } catch (_) { /* пусто */ }
  image = image.replace(/^data:[^,]*,/, '');
  if (!image) return reply({ error: 'Нет фото.' }, 400);
  let bytes: Uint8Array<ArrayBuffer>;
  try {
    bytes = Uint8Array.from(atob(image), (ch) => ch.charCodeAt(0));
  } catch (_) {
    return reply({ error: 'Не получилось прочитать фото.' }, 400);
  }
  if (bytes.length > 14 * 1024 * 1024) return reply({ error: 'Фото слишком большое.' }, 400);
  if (!['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif'].includes(mime)) mime = 'image/jpeg';

  // Порядок: сначала выбранная модель, потом вторая (только если для неё задан ключ).
  const other = want === 'gemini' ? 'gigachat' : 'gemini';
  const order = [want, ...(ENGINES[other].hasKey() ? [other] : [])];

  // Лимит: берём одно фото из дневных 7 (база сама проверяет Pro).
  const rpc = (name: string) =>
    fetch(`${sbUrl}/rest/v1/rpc/${name}`, { method: 'POST', headers: { Authorization: auth, apikey: anon, 'Content-Type': 'application/json' }, body: '{}' });
  let left: number | null = null;
  try {
    const t = await rpc('photo_take');
    if (t.ok) left = Number(await t.json());
  } catch (_) { /* ниже — запасной вариант */ }
  if (left === null) {
    if (!ALLOWED.includes(email)) return reply({ error: 'Распознавание по фото пока недоступно для этого аккаунта.' }, 403);
  } else if (left === -1) {
    return reply({ error: 'Еда по фото — функция КБЖУfidle Pro.' }, 403);
  } else if (left < 0) {
    return reply({ error: 'На сегодня лимит исчерпан: 7 фото в день. Завтра снова можно!' }, 429);
  }
  let ok = false;

  try {
    const errors: string[] = [];
    for (const eng of order) {
      const name = ENGINES[eng].name;
      try {
        const { answer, model } = eng === 'gemini' ? await askGemini(image, mime) : await askGigaChat(bytes, mime);
        const items = parseItems(answer);
        if (items === null) {
          errors.push(`${name} ответил непонятно, попробуйте другое фото.`);
          continue;
        }
        ok = true;
        return reply({ items, engine: eng, model, left, fallback: eng !== want ? errors.join(' ') : undefined });
      } catch (e) {
        console.error(e);
        errors.push(String(e instanceof Error ? e.message : e));
      }
    }
    return reply({ error: errors.join('\n').slice(0, 500) }, 502);
  } finally {
    // Не получилось — возвращаем фото в лимит.
    if (!ok && left !== null) {
      try { await rpc('photo_refund'); } catch (_) { /* не страшно */ }
    }
  }
});
