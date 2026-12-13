// 데이터 공급자별 요청 URL과 응답 해석.
// 네트워크·Deno API를 쓰지 않는 순수 함수만 둔다 (node --test로도 돌릴 수 있게).

/** 저장할 일별 종가 한 건. */
export type PriceRow = {
  /** YYYY-MM-DD */
  date: string;
  close: number;
  /** 거래소 기준가 (= 종가 - 전일 대비). 수정 종가면 null. */
  base: number | null;
};

export class SourceError extends Error {}

/** Date → 'YYYYMMDD' (UTC 기준). */
export function compact(d: Date): string {
  return d.toISOString().slice(0, 10).replaceAll("-", "");
}

/** 'YYYYMMDD' → 'YYYY-MM-DD' */
export function dashed(ymd: string): string {
  if (!/^\d{8}$/.test(ymd)) throw new SourceError(`날짜 형식 오류: ${ymd}`);
  return `${ymd.slice(0, 4)}-${ymd.slice(4, 6)}-${ymd.slice(6, 8)}`;
}

/** 'YYYY-MM-DD' + n일 → Date (UTC) */
export function addDays(isoDate: string, n: number): Date {
  const d = new Date(`${isoDate}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d;
}

/** "1,234.5" 같은 문자열 숫자 → number. 비어 있으면 null. */
function num(v: unknown): number | null {
  if (v === null || v === undefined) return null;
  const s = String(v).replaceAll(",", "").trim();
  if (s === "" || s === "-") return null;
  const n = Number(s);
  return Number.isFinite(n) ? n : null;
}

/** 응답이 JSON이 아니면 (공공데이터포털은 인증 오류를 XML로 준다) 앞부분을 보여 주며 실패. */
export function parseJson(text: string): unknown {
  try {
    return JSON.parse(text);
  } catch {
    throw new SourceError(`JSON이 아닌 응답: ${text.slice(0, 200)}`);
  }
}

// ── 금융위원회 시세정보 (공공데이터포털) ─────────────────────────────

export const FSC_ENDPOINTS = {
  stock:
    "https://apis.data.go.kr/1160100/GetStockSecuritiesInfoService_V2/getStockPriceInfo_V2",
  etf:
    "https://apis.data.go.kr/1160100/GetSecuritiesProductInfoService_V2/getETFPriceInfo_V2",
} as const;

export const FSC_PAGE_SIZE = 1000;

/**
 * 금융위원회 시세 요청 URL.
 * beginBasDt는 '이상', endBasDt는 '미만' 조건이다.
 * serviceKey는 공공데이터포털의 '일반 인증키(Decoding)'를 넣는다 (여기서 인코딩한다).
 */
export function fscUrl(opts: {
  endpoint: string;
  serviceKey: string;
  code: string;
  from: Date;
  toExclusive: Date;
  page: number;
}): string {
  const q = new URLSearchParams({
    serviceKey: opts.serviceKey,
    resultType: "json",
    numOfRows: String(FSC_PAGE_SIZE),
    pageNo: String(opts.page),
    likeSrtnCd: opts.code,
    beginBasDt: compact(opts.from),
    endBasDt: compact(opts.toExclusive),
  });
  return `${opts.endpoint}?${q}`;
}

/** 'A005930' / '005930' → '005930' */
function shortCode(v: unknown): string {
  const s = String(v ?? "").trim();
  return s.length === 7 && /^[A-Z]/.test(s) ? s.slice(1) : s;
}

/** 금융위원회 시세 응답 → 해당 종목 행 + 전체 건수. */
export function parseFsc(
  json: unknown,
  code: string,
): { rows: PriceRow[]; totalCount: number } {
  // deno-lint-ignore no-explicit-any
  const res = (json as any)?.response;
  const header = res?.header;
  if (!header) throw new SourceError("금융위원회 응답 형식 오류");
  if (header.resultCode !== "00") {
    throw new SourceError(
      `금융위원회 오류 ${header.resultCode}: ${header.resultMsg}`,
    );
  }
  const body = res.body ?? {};
  const raw = body.items?.item ?? [];
  // 한 건이면 배열이 아니라 객체로 온다.
  const items: unknown[] = Array.isArray(raw) ? raw : [raw];
  const rows: PriceRow[] = [];
  for (const it of items) {
    // deno-lint-ignore no-explicit-any
    const r = it as any;
    // likeSrtnCd는 부분 일치라 다른 종목이 섞일 수 있다.
    if (shortCode(r?.srtnCd) !== code) continue;
    const close = num(r.clpr);
    if (close === null || close <= 0) continue; // 거래정지 등
    const vs = num(r.vs);
    const base = vs === null ? null : close - vs;
    rows.push({
      date: dashed(String(r.basDt)),
      close,
      base: base !== null && base > 0 ? base : null,
    });
  }
  return { rows, totalCount: Number(body.totalCount ?? 0) };
}

// ── 한국은행 ECOS: 원/달러 매매기준율 ─────────────────────────────

/** 731Y001 주요국 통화의 대원화환율 (일별) / 0000001 원/미국달러(매매기준율) */
export const ECOS_USDKRW = { stat: "731Y001", item: "0000001" } as const;

export const ECOS_PAGE_SIZE = 10000;

export function ecosUrl(opts: {
  apiKey: string;
  from: Date;
  to: Date;
  start: number;
  end: number;
}): string {
  const parts = [
    "https://ecos.bok.or.kr/api/StatisticSearch",
    encodeURIComponent(opts.apiKey),
    "json",
    "kr",
    opts.start,
    opts.end,
    ECOS_USDKRW.stat,
    "D",
    compact(opts.from),
    compact(opts.to),
    ECOS_USDKRW.item,
  ];
  return parts.join("/");
}

/** ECOS 응답 → 환율 행 + 전체 건수. 데이터가 없으면 빈 목록. */
export function parseEcos(
  json: unknown,
): { rows: PriceRow[]; totalCount: number } {
  // deno-lint-ignore no-explicit-any
  const j = json as any;
  if (j?.RESULT) {
    // INFO-200: 해당하는 데이터가 없음
    if (j.RESULT.CODE === "INFO-200") return { rows: [], totalCount: 0 };
    throw new SourceError(`ECOS 오류 ${j.RESULT.CODE}: ${j.RESULT.MESSAGE}`);
  }
  const s = j?.StatisticSearch;
  if (!s) throw new SourceError("ECOS 응답 형식 오류");
  const rows: PriceRow[] = [];
  for (const r of s.row ?? []) {
    const v = num(r.DATA_VALUE);
    if (v === null || v <= 0) continue;
    rows.push({ date: dashed(String(r.TIME)), close: v, base: null });
  }
  return { rows, totalCount: Number(s.list_total_count ?? 0) };
}
