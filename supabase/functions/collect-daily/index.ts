// 하루 한 번 시세·환율을 모아 daily_prices에 저장한다.
//
// 호출: POST /functions/v1/collect-daily
//   헤더 x-collect-secret: <COLLECT_SECRET>
//   본문(선택) {"symbols": ["KR:005930"]}  // 일부 종목만
//
// 처음 실행하면 종목마다 전체 기간을 받느라 시간 제한에 걸릴 수 있다.
// 응답의 remaining이 0이 될 때까지 다시 부르면 이어서 받는다.
//
// 필요한 비밀값 (supabase secrets set):
//   COLLECT_SECRET   이 함수를 부를 때 쓰는 임의의 긴 문자열
//   DATA_GO_KR_KEY   공공데이터포털 일반 인증키 (Decoding)
//   ECOS_API_KEY     한국은행 ECOS 인증키
// SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY는 Supabase가 자동으로 넣어 준다.

import {
  addDays,
  ECOS_PAGE_SIZE,
  ecosUrl,
  FSC_ENDPOINTS,
  FSC_PAGE_SIZE,
  fscUrl,
  parseEcos,
  parseFsc,
  parseJson,
  type PriceRow,
  SourceError,
} from "./sources.ts";

type Instrument = {
  symbol: string;
  market: "KR" | "US" | "FX";
  kind: "stock" | "etf" | "fx";
  code: string;
  backfill_from: string;
};

/** 공급자: 종목 하나의 [from, today] 구간 종가를 받는다. null이면 아직 공급자가 없다. */
type Fetcher = (inst: Instrument, from: Date, today: Date) => Promise<PriceRow[]>;

/** 시간 제한(무료 플랜 150초) 전에 멈추고 응답한다. */
const TIME_BUDGET_MS = 100_000;

/** 공급자가 지난 며칠 값을 고치는 경우가 있어 마지막 수집일보다 조금 앞부터 다시 받는다. */
const OVERLAP_DAYS = 7;

const env = (name: string): string => {
  const v = Deno.env.get(name);
  if (!v) throw new Error(`비밀값 ${name}이(가) 없어요.`);
  return v;
};

// ── Supabase REST ─────────────────────────────────────────────

function rest(path: string, init: RequestInit = {}): Promise<Response> {
  const key = env("SUPABASE_SERVICE_ROLE_KEY");
  const headers = new Headers(init.headers);
  headers.set("apikey", key);
  if (!key.startsWith("sb_")) headers.set("Authorization", `Bearer ${key}`);
  headers.set("Content-Type", "application/json");
  return fetch(`${env("SUPABASE_URL")}/rest/v1/${path}`, { ...init, headers });
}

async function restJson<T>(path: string, init?: RequestInit): Promise<T> {
  const res = await rest(path, init);
  const text = await res.text();
  if (!res.ok) throw new Error(`DB 오류 ${res.status} ${path}: ${text.slice(0, 300)}`);
  return (text ? JSON.parse(text) : null) as T;
}

async function upsertPrices(symbol: string, source: string, rows: PriceRow[]) {
  const now = new Date().toISOString();
  for (let i = 0; i < rows.length; i += 1000) {
    const chunk = rows.slice(i, i + 1000).map((r) => ({
      symbol,
      date: r.date,
      close: r.close,
      base: r.base,
      source,
      updated_at: now,
    }));
    await restJson("daily_prices?on_conflict=symbol,date", {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates,return=minimal" },
      body: JSON.stringify(chunk),
    });
  }
}

// ── 공급자 ─────────────────────────────────────────────

async function getJson(url: string): Promise<unknown> {
  const res = await fetch(url, { signal: AbortSignal.timeout(30_000) });
  const text = await res.text();
  if (!res.ok) throw new SourceError(`HTTP ${res.status}: ${text.slice(0, 200)}`);
  return parseJson(text);
}

/** 국내: 금융위원회 주식시세정보 / 증권상품시세정보(ETF). 수정 종가가 아니라 기준가도 저장한다. */
const fetchKr: Fetcher = async (inst, from, today) => {
  const endpoint = inst.kind === "etf" ? FSC_ENDPOINTS.etf : FSC_ENDPOINTS.stock;
  const toExclusive = addDays(today.toISOString().slice(0, 10), 1);
  const rows: PriceRow[] = [];
  for (let page = 1; ; page++) {
    const json = await getJson(
      fscUrl({
        endpoint,
        serviceKey: env("DATA_GO_KR_KEY"),
        code: inst.code,
        from,
        toExclusive,
        page,
      }),
    );
    const { rows: got, totalCount } = parseFsc(json, inst.code);
    rows.push(...got);
    if (page * FSC_PAGE_SIZE >= totalCount) break;
  }
  return rows;
};

/** 환율: 한국은행 ECOS 원/달러 매매기준율. */
const fetchFx: Fetcher = async (_inst, from, today) => {
  const rows: PriceRow[] = [];
  for (let start = 1; ; start += ECOS_PAGE_SIZE) {
    const json = await getJson(
      ecosUrl({
        apiKey: env("ECOS_API_KEY"),
        from,
        to: today,
        start,
        end: start + ECOS_PAGE_SIZE - 1,
      }),
    );
    const { rows: got, totalCount } = parseEcos(json);
    rows.push(...got);
    if (start + ECOS_PAGE_SIZE - 1 >= totalCount) break;
  }
  return rows;
};

/**
 * 미국: 아직 공급자 미정. 상업용 라이선스가 있는 EOD 공급자를 정하면 여기에 구현한다.
 * 공급자가 수정 종가(adjusted close)를 주면 base는 null로 저장한다.
 */
const fetchUs: Fetcher | null = null;

const SOURCES: Record<Instrument["market"], { name: string; fetch: Fetcher | null }> = {
  KR: { name: "fsc", fetch: fetchKr },
  FX: { name: "ecos", fetch: fetchFx },
  US: { name: "us", fetch: fetchUs },
};

// ── 실행 ─────────────────────────────────────────────

/** 오늘 날짜 (한국 시간). */
function todayKst(): Date {
  const kst = new Date(Date.now() + 9 * 3600_000);
  return new Date(`${kst.toISOString().slice(0, 10)}T00:00:00Z`);
}

async function collect(only?: string[]) {
  const started = Date.now();
  const today = todayKst();

  const instruments = await restJson<Instrument[]>(
    "instruments?select=symbol,market,kind,code,backfill_from&active=is.true",
  );
  const latest = await restJson<{ symbol: string; last_date: string | null }[]>(
    "rpc/latest_price_dates",
    { method: "POST", body: "{}" },
  );
  const lastBySymbol = new Map(latest.map((r) => [r.symbol, r.last_date]));

  // 한 번도 안 받은 종목 → 오래전에 받은 종목 순.
  const queue = instruments
    .filter((i) => !only || only.includes(i.symbol))
    .filter((i) => SOURCES[i.market].fetch !== null)
    .sort((a, b) =>
      (lastBySymbol.get(a.symbol) ?? "").localeCompare(lastBySymbol.get(b.symbol) ?? "")
    );
  const skipped = instruments
    .filter((i) => SOURCES[i.market].fetch === null)
    .map((i) => i.symbol);

  const done: { symbol: string; rows: number }[] = [];
  const errors: { symbol: string; error: string }[] = [];
  let remaining = 0;

  for (const inst of queue) {
    if (Date.now() - started > TIME_BUDGET_MS) {
      remaining++;
      continue;
    }
    const last = lastBySymbol.get(inst.symbol);
    const from = last ? addDays(last, -OVERLAP_DAYS) : new Date(`${inst.backfill_from}T00:00:00Z`);
    const source = SOURCES[inst.market];
    try {
      const rows = await source.fetch!(inst, from, today);
      await upsertPrices(inst.symbol, source.name, rows);
      done.push({ symbol: inst.symbol, rows: rows.length });
    } catch (e) {
      errors.push({ symbol: inst.symbol, error: String(e instanceof Error ? e.message : e) });
    }
  }

  return {
    ok: errors.length === 0,
    remaining,
    done,
    errors,
    skipped_no_provider: skipped,
    elapsed_ms: Date.now() - started,
  };
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("POST only", { status: 405 });
  const secret = req.headers.get("x-collect-secret");
  if (!secret || secret !== env("COLLECT_SECRET")) {
    return new Response("unauthorized", { status: 401 });
  }
  let only: string[] | undefined;
  try {
    const body = await req.json();
    if (Array.isArray(body?.symbols)) only = body.symbols.map(String);
  } catch {
    // 본문 없음 → 전체
  }

  const run = await restJson<{ id: number }[]>("collect_runs", {
    method: "POST",
    headers: { Prefer: "return=representation" },
    body: JSON.stringify({}),
  });
  const runId = run[0].id;
  let summary: Awaited<ReturnType<typeof collect>> | { ok: false; error: string };
  try {
    summary = await collect(only);
  } catch (e) {
    summary = { ok: false, error: String(e instanceof Error ? e.message : e) };
  }
  await restJson(`collect_runs?id=eq.${runId}`, {
    method: "PATCH",
    body: JSON.stringify({
      finished_at: new Date().toISOString(),
      ok: summary.ok,
      summary,
    }),
  });
  return Response.json(summary, { status: summary.ok ? 200 : 500 });
});
