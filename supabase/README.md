# 시세 백엔드 (Supabase)

시세·환율을 모아 두고(평일 오후 30분마다 새 종가 확인), 수익 계산도 서버에서 한다. 앱에는 공개 키만 들어간다.
**앱은 원본 시세를 받지 않는다.** `daily_prices`는 앱(anon)이 읽을 수 없고, 앱은 아래 세 함수만 부른다.

```
[공공데이터포털 금융위원회] ─┐                                          ┌─ trading_days(종목)          거래일 (가격 없음)
[한국은행 ECOS]            ─┼─> collect-daily ──> daily_prices ──┼─ investment_window(종목,산날,확인할날)  ──> 앱
[미국 공급자 (미정)]        ─┘   (pg_cron, 평일 30분마다)  (앱 접근 불가) └─ fx_series()                  원/달러        (anon 키)
```

| 함수 | 앱이 받는 것 |
| --- | --- |
| `trading_days(p_symbol)` | 거래일 목록. 날짜 고르기·쉬는 날 보정용 |
| `investment_window(p_symbol, p_buy, p_result)` | 산 날·확인할 날(쉬는 날 보정), 두 날의 기준가, 산 날 대비 배율(최대 300점), 기간 중 최고·최저. 분할 등 권리 변동 보정은 서버가 한다 |
| `fx_series()` | 원/달러 매매기준율 (ECOS) |

금액·통화 환산 같은 단순 계산은 앱이 한다. 그래서 금액을 바꿔도 서버를 다시 부르지 않는다.

| 데이터 | 출처 | 비고 |
| --- | --- | --- |
| 국내 주식 | 금융위원회_주식시세정보 (`getStockPriceInfo_V2`) | 수정주가 아님 → 기준가로 분할 등 보정, 배당 미반영 |
| 국내 ETF | 금융위원회_증권상품시세정보 (`getETFPriceInfo_V2`) | 〃 |
| 원/달러 | 한국은행 ECOS `731Y001` / `0000001` (매매기준율) | |
| 미국 주식 | **미정** | `index.ts`의 `fetchUs` 자리에 구현 |

> ⚠️ **라이선스 확인 전에는 출시하지 말 것.** 금융위원회 시세는 공공누리 제4유형(출처표시·상업적 이용금지·변경금지)이다.
> 공공데이터포털 안내문(2026-12-13 확인)에는 이렇게 적혀 있다:
> - "상업적 목적 여부와 상관 없이 **제3자 무단 제공 및 재배포가 엄격히 금지**됩니다." 광고가 없어도 적용된다.
> - 상업적으로 쓰려면 KRX Data Marketplace에서 **유료로 구매**해야 한다. "가공을 통한 독창적 저작물"과 "방문·가입을 통한 간접 수익"은
>   **구매한 뒤에** 허용되는 용도다. 무료 API에 대한 예외가 아니다.
> - 문의: 한국거래소 데이터사업부 krxdata@krx.co.kr / 금융위원회 금융공공데이터팀
>
> 2026-12-13에 원본 시세를 바로 내주던 길(`daily_prices` 읽기, `price_series()`)을 막고 계산 결과만 내주도록 바꿨다
> (`20261213000200_server_calculation.sql`). 다만 화면에 보이는 값(두 날의 가격, 기간 중 평가 금액 차트)도 시세에서 나온 값이다.
> 이걸 보여 주는 것이 허용되는지는 위 문의처에 서면으로 확인한다.

## 파일

```
supabase/
  config.toml                         # collect-daily는 JWT 검사 끔 (비밀 헤더로 확인)
  migrations/
    20261213000000_market_data.sql    # 테이블·RLS
    20261213000200_server_calculation.sql # 원본 시세 잠금, trading_days·investment_window·fx_series
    20261213000100_seed_instruments.sql # 수집 대상 86종목 + 환율
  functions/collect-daily/
    index.ts                          # 수집 함수
    sources.ts                        # 공급자 URL·응답 해석 (순수 함수)
    sources_test.ts                   # node --test 로 실행
  schedule.sql                        # pg_cron 등록 (SQL Editor에서 한 번 실행)
```

## 처음 설정

1. **API 키 발급**
   - 공공데이터포털(data.go.kr)에서 `금융위원회_주식시세정보`, `금융위원회_증권상품시세정보`를 활용신청한다.
     승인되면 마이페이지의 **일반 인증키(Decoding)** 를 쓴다.
   - 한국은행 ECOS(ecos.bok.or.kr/api)에서 인증키를 신청한다.

2. **Supabase 프로젝트 연결과 배포** (Supabase CLI 필요: `brew install supabase/tap/supabase`)
   ```bash
   supabase login
   supabase link --project-ref <project-ref>
   supabase db push                      # 마이그레이션 적용

   supabase secrets set \
     COLLECT_SECRET=$(openssl rand -hex 32) \
     DATA_GO_KR_KEY='<공공데이터포털 Decoding 키>' \
     ECOS_API_KEY='<ECOS 키>'
   supabase functions deploy collect-daily
   ```
   `COLLECT_SECRET` 값은 3·4번에서 다시 쓰니 따로 적어 둔다.

3. **전체 기간 처음 받기.** 한 번에 100초까지만 일하고 멈춘다. 응답의 `remaining`이 0이 될 때까지 반복한다.
   ```bash
   curl -X POST https://<project-ref>.supabase.co/functions/v1/collect-daily \
     -H "x-collect-secret: <COLLECT_SECRET>"
   ```
   응답의 `errors`에 인증키·엔드포인트 오류가 나오면 그 메시지를 보고 고친다.

4. **자동 수집.** 평일 13:00~18:30 KST에 30분마다 새 종가를 확인한다. `schedule.sql`의 `<...>`를 채워 SQL Editor에서 실행한다.

5. **앱 빌드.** 프로젝트 URL과 공개 키(Project Settings → API의 anon 또는 publishable 키)를 넣는다.
   ```bash
   flutter run --dart-define=SUPABASE_URL=https://<project-ref>.supabase.co \
               --dart-define=SUPABASE_ANON_KEY=<anon 또는 sb_publishable_ 키>
   ```
   - 개발·출시 빌드 모두 Supabase만 쓴다. `--dart-define`이 없으면 시세를 불러오지 못한다.
   - 미국 종목은 공급자를 붙이기 전까지 "시세를 찾지 못했어요"가 뜬다.

## 국내 시세 보정 방식

금융위원회 시세는 수정주가가 아니다. 그래서 `daily_prices.base`에 그날 기준가(`종가 - 전일 대비`)를 함께 저장한다.
앱은 `전일 종가 ÷ 당일 기준가`가 1이 아닌 날을 권리 변동(분할·병합·무상증자 등)으로 보고, 그 이전 종가를 그 비율로 나눈다
(서버 `investment_window`).

- 이 방식은 금융위원회의 `vs`(전일 대비)가 **기준가 대비**라는 가정에 기대고 있다. 2026-12-13에 카카오 2021-04-15(5:1 분할)로 확인했다:
  전일 종가 558,000 → 당일 기준가 112,000(= 종가 120,500 - vs 8,500). 보정 비율은 4.98이다. 기준가를 호가 단위로 맞추기 때문에
  정확히 5가 아니고, 그만큼(약 0.4%) 과거 값이 어긋난다.
- 금융위원회 시세는 **2020-01-02부터** 있다. 그 이전 기간은 받아 오지 못한다.
- 데이터 중간에 빠진 날이 있으면 그날 보정이 틀어질 수 있다.
- 현금 배당은 반영하지 않는다.

## 미국 공급자 붙이기

1. `index.ts`의 `fetchUs`를 구현한다. 수정 종가를 주는 공급자면 `base: null`로 돌려준다.
2. 키는 `supabase secrets set`으로 넣고 다시 배포한다.
3. 거래일 목록은 `US:SPY` 시세로 만든다. SPY는 꼭 수집 대상에 있어야 한다.

## 테스트

```bash
# 서버 SQL: Docker가 있으면 supabase start 후 db reset으로 마이그레이션을 확인한다.
node --test supabase/functions/collect-daily/sources_test.ts   # Node 22.6+
flutter test
```
