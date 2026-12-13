-- 원본 시세를 앱(anon)에 직접 내주지 않는다.
--
-- 금융위원회 시세(공공누리 제4유형)는 "상업적 목적 여부와 상관 없이 제3자 무단 제공 및 재배포"가 금지된다.
-- 그래서 앱이 daily_prices를 읽거나 종목 전체 시세를 한 번에 받는 길을 막고,
-- 앱은 다음 세 함수로 화면에 필요한 값만 받는다.
--   trading_days(symbol)                    날짜 고르기용 거래일 (가격 없음)
--   investment_window(symbol, buy, result)  계산 결과: 매수·평가 기준가, 기간 중 가치 배율(최대 300점), 최고·최저
--   fx_series()                             원/달러 환율 (한국은행 ECOS)

-- ── 원본 테이블 잠금 ─────────────────────────────────────
drop policy if exists "prices are readable" on public.daily_prices;
revoke all on table public.daily_prices from anon, authenticated;

drop function if exists public.price_series(text);

-- ── 거래일 목록 ────────────────────────────────────────
-- 형식: {"d":[yyyymmdd…]}  (종목·ETF만. 시세가 없으면 빈 배열)
create function public.trading_days(p_symbol text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'd', coalesce(jsonb_agg(to_char(p.date, 'YYYYMMDD')::int order by p.date), '[]'::jsonb)
  )
  from public.daily_prices p
  join public.instruments i on i.symbol = p.symbol
  where p.symbol = p_symbol
    and i.market in ('KR', 'US');
$$;

revoke execute on function public.trading_days(text) from public;
grant execute on function public.trading_days(text) to anon, authenticated, service_role;

-- ── 계산 결과 ─────────────────────────────────────────
-- 산 날(p_buy, 쉬는 날이면 다음 거래일)부터 확인할 날(p_result, 쉬는 날이면 직전 거래일)까지.
--
-- 국내 시세는 수정주가가 아니라서 기준가로 권리 변동(분할·병합·무상증자 등)을 보정한다.
-- 거래소는 권리락일 기준가를 '전일 종가 ÷ 비율'로 낮추므로, '전일 종가 ÷ 당일 기준가'가 1이 아닌 날
-- 그 이전 종가를 모두 그 비율로 나눈다 (최근 거래일 주식 수 기준). 기준가가 없으면 이미 수정 종가로 본다.
--
-- 형식:
-- {"bd":산날,"rd":확인할날,"bp":산날 기준가,"rp":확인할날 기준가,
--  "d":[날짜…],"g":[산날 대비 배율…],            -- 최대 300점 (처음·끝 포함)
--  "hd":최고일,"hg":최고 배율,"ld":최저일,"lg":최저 배율}
-- 날짜는 yyyymmdd 정수. 계산할 수 없으면(데이터 없음·날짜 순서 오류) null.
create function public.investment_window(p_symbol text, p_buy date, p_result date)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_buy date;
  v_result date;
  v_out jsonb;
  -- 차트에 그릴 최대 점 수.
  c_max_points constant int := 300;
begin
  if p_symbol is null or p_buy is null or p_result is null then
    return null;
  end if;
  if not exists (
    select 1 from public.instruments i
    where i.symbol = p_symbol and i.market in ('KR', 'US')
  ) then
    return null;
  end if;

  select min(p.date) into v_buy
  from public.daily_prices p
  where p.symbol = p_symbol and p.date >= p_buy;

  select max(p.date) into v_result
  from public.daily_prices p
  where p.symbol = p_symbol and p.date <= p_result;

  if v_buy is null or v_result is null or v_result <= v_buy then
    return null;
  end if;

  with raw as (
    -- 산 날부터 최근 거래일까지 (그 뒤 권리 변동도 반영해야 하므로 끝까지 읽는다).
    select
      p.date,
      p.close::float8 as close,
      p.base::float8 as base,
      lag(p.close::float8) over (order by p.date) as prev_close
    from public.daily_prices p
    where p.symbol = p_symbol and p.date >= v_buy
  ),
  ratio as (
    select
      date,
      close,
      case
        when base is not null and base > 0 and prev_close is not null
             and abs(prev_close / base - 1) > 0.001
        then prev_close / base
        else 1
      end as r
    from raw
  ),
  adjusted as (
    -- 그날 '뒤'에 있었던 권리 변동 비율을 모두 곱한 값으로 나눈다.
    select
      date,
      close / exp(coalesce(
        sum(ln(r)) over (order by date desc rows between unbounded preceding and 1 preceding),
        0
      )) as adj
    from ratio
  ),
  win as (
    select
      date,
      adj,
      adj / first_value(adj) over (order by date) as g,
      row_number() over (order by date) - 1 as rn,
      count(*) over () as n
    from adjusted
    where date between v_buy and v_result
  ),
  pts as (
    -- 점이 많으면 구간마다 첫 점만 남긴다. 마지막 점은 항상 남긴다.
    select date, g
    from win
    where n <= c_max_points
       or rn = n - 1
       or rn = 0
       or floor(rn * c_max_points::float8 / n) <> floor((rn - 1) * c_max_points::float8 / n)
  ),
  hi as (select date, g from win order by g desc, date limit 1),
  lo as (select date, g from win order by g asc, date limit 1)
  select jsonb_build_object(
    'bd', to_char(v_buy, 'YYYYMMDD')::int,
    'rd', to_char(v_result, 'YYYYMMDD')::int,
    'bp', (select round(adj::numeric, 4) from win where date = v_buy),
    'rp', (select round(adj::numeric, 4) from win where date = v_result),
    'd', (select jsonb_agg(to_char(date, 'YYYYMMDD')::int order by date) from pts),
    'g', (select jsonb_agg(round(g::numeric, 6) order by date) from pts),
    'hd', (select to_char(date, 'YYYYMMDD')::int from hi),
    'hg', (select round(g::numeric, 6) from hi),
    'ld', (select to_char(date, 'YYYYMMDD')::int from lo),
    'lg', (select round(g::numeric, 6) from lo)
  ) into v_out;

  return v_out;
end;
$$;

revoke execute on function public.investment_window(text, date, date) from public;
grant execute on function public.investment_window(text, date, date) to anon, authenticated, service_role;

-- ── 환율 ─────────────────────────────────────────────
-- 원/달러 매매기준율 (한국은행 ECOS). 형식: {"d":[yyyymmdd…],"c":[환율…]}
create function public.fx_series()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'd', coalesce(jsonb_agg(to_char(p.date, 'YYYYMMDD')::int order by p.date), '[]'::jsonb),
    'c', coalesce(jsonb_agg(p.close order by p.date), '[]'::jsonb)
  )
  from public.daily_prices p
  where p.symbol = 'FX:USDKRW';
$$;

revoke execute on function public.fx_series() from public;
grant execute on function public.fx_series() to anon, authenticated, service_role;
