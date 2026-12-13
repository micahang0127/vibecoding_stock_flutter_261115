-- 시세·환율 저장소.
-- 쓰기는 수집 함수(collect-daily, service role)만 한다. 앱(anon)은 price_series 함수로 읽기만 한다.

-- 수집 대상 종목.
create table public.instruments (
  -- 앱과 공유하는 키: 'KR:005930', 'US:BRK.B', 'FX:USDKRW'
  symbol text primary key,
  market text not null check (market in ('KR', 'US', 'FX')),
  kind text not null check (kind in ('stock', 'etf', 'fx')),
  -- 데이터 공급자에 보낼 코드 (국내 6자리 단축코드, 미국 티커)
  code text not null,
  active boolean not null default true,
  -- 처음 수집할 때 이 날부터 받는다.
  backfill_from date not null default '1990-01-01',
  created_at timestamptz not null default now()
);

-- 일별 종가.
create table public.daily_prices (
  symbol text not null references public.instruments (symbol) on delete cascade,
  date date not null,
  -- 종목 통화 기준 종가. 공급자가 수정 종가를 주면 수정 종가.
  close numeric not null check (close > 0),
  -- 그날 거래소 기준가 (= 종가 - 전일 대비). 국내 시세처럼 수정 종가가 아닐 때만 넣는다.
  -- 앱이 '전일 종가 ÷ 기준가'로 분할·병합 등 권리 변동을 보정한다. 수정 종가면 null.
  base numeric check (base is null or base > 0),
  source text not null,
  updated_at timestamptz not null default now(),
  primary key (symbol, date)
);

-- 수집 실행 기록 (모니터링용).
create table public.collect_runs (
  id bigint generated always as identity primary key,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  ok boolean,
  summary jsonb
);

alter table public.instruments enable row level security;
alter table public.daily_prices enable row level security;
alter table public.collect_runs enable row level security;

-- 앱은 읽기만. (쓰기 정책이 없으므로 anon/authenticated는 쓸 수 없다)
create policy "instruments are readable" on public.instruments
  for select to anon, authenticated using (true);
create policy "prices are readable" on public.daily_prices
  for select to anon, authenticated using (true);
-- collect_runs는 정책이 없어 service role만 접근한다.

-- 앱이 부르는 함수: 한 종목의 전체 기간을 한 번에 압축된 JSON으로 돌려준다.
-- (테이블을 직접 읽으면 API 최대 행 수(기본 1000) 제한에 걸린다)
-- 형식: {"d":[yyyymmdd…],"c":[종가…],"b":[기준가 또는 null…]}
create function public.price_series(p_symbol text)
returns jsonb
language sql
stable
security invoker
set search_path = ''
as $$
  select jsonb_build_object(
    'd', coalesce(jsonb_agg(to_char(p.date, 'YYYYMMDD')::int order by p.date), '[]'::jsonb),
    'c', coalesce(jsonb_agg(p.close order by p.date), '[]'::jsonb),
    'b', coalesce(jsonb_agg(p.base order by p.date), '[]'::jsonb)
  )
  from public.daily_prices p
  where p.symbol = p_symbol;
$$;

revoke execute on function public.price_series(text) from public;
grant execute on function public.price_series(text) to anon, authenticated, service_role;

-- 수집 함수가 쓰는 함수: 종목별 마지막 수집일.
create function public.latest_price_dates()
returns table (symbol text, last_date date)
language sql
stable
security invoker
set search_path = ''
as $$
  select i.symbol, max(p.date)
  from public.instruments i
  left join public.daily_prices p on p.symbol = i.symbol
  group by i.symbol;
$$;

revoke execute on function public.latest_price_dates() from public, anon, authenticated;
grant execute on function public.latest_price_dates() to service_role;
