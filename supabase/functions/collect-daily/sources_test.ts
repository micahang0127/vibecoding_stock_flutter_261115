// 실행: node --test supabase/functions/collect-daily/sources_test.ts   (Node 22.6+)
//   또는 deno test supabase/functions/collect-daily/
import assert from "node:assert/strict";
import { test } from "node:test";

import {
  addDays,
  ecosUrl,
  FSC_ENDPOINTS,
  fscUrl,
  parseEcos,
  parseFsc,
  parseJson,
  SourceError,
} from "./sources.ts";

const fsc = (items: unknown, totalCount = 1, resultCode = "00") => ({
  response: {
    header: { resultCode, resultMsg: resultCode === "00" ? "NORMAL SERVICE." : "ERR" },
    body: { numOfRows: 1000, pageNo: 1, totalCount, items: { item: items } },
  },
});

test("fscUrl: 기간·종목·인증키를 넣고 endBasDt는 미만 조건", () => {
  const url = new URL(
    fscUrl({
      endpoint: FSC_ENDPOINTS.stock,
      serviceKey: "abc+/=",
      code: "005930",
      from: new Date("2024-01-02T00:00:00Z"),
      toExclusive: addDays("2024-01-31", 1),
      page: 2,
    }),
  );
  assert.equal(url.searchParams.get("serviceKey"), "abc+/="); // 인코딩 후 원래 값으로 복원
  assert.equal(url.searchParams.get("likeSrtnCd"), "005930");
  assert.equal(url.searchParams.get("beginBasDt"), "20240102");
  assert.equal(url.searchParams.get("endBasDt"), "20240201");
  assert.equal(url.searchParams.get("pageNo"), "2");
  assert.equal(url.searchParams.get("resultType"), "json");
});

test("parseFsc: 기준가 = 종가 - 전일 대비, 다른 종목은 거른다", () => {
  const { rows, totalCount } = parseFsc(
    fsc(
      [
        { basDt: "20180504", srtnCd: "005930", clpr: "51900", vs: "-1100" },
        { basDt: "20180504", srtnCd: "005935", clpr: "45000", vs: "0" },
        { basDt: "20180503", srtnCd: "A005930", clpr: "2650000", vs: "50000" },
      ],
      3,
    ),
    "005930",
  );
  assert.equal(totalCount, 3);
  assert.deepEqual(rows, [
    { date: "2018-05-04", close: 51900, base: 53000 },
    { date: "2018-05-03", close: 2650000, base: 2600000 },
  ]);
});

test("parseFsc: 한 건이면 객체로 와도 읽고, 빈 결과도 처리", () => {
  const one = parseFsc(fsc({ basDt: "20240102", srtnCd: "069500", clpr: "35000", vs: "" }), "069500");
  assert.deepEqual(one.rows, [{ date: "2024-01-02", close: 35000, base: null }]);

  const empty = parseFsc(
    { response: { header: { resultCode: "00" }, body: { totalCount: 0, items: "" } } },
    "069500",
  );
  assert.deepEqual(empty, { rows: [], totalCount: 0 });
});

test("parseFsc: 오류 코드면 실패", () => {
  assert.throws(() => parseFsc(fsc([], 0, "30"), "005930"), SourceError);
});

test("parseJson: 공공데이터포털 XML 오류 응답은 앞부분을 보여 주며 실패", () => {
  assert.throws(
    () => parseJson("<OpenAPI_ServiceResponse><cmmMsgHeader>SERVICE_KEY_IS_NOT_REGISTERED_ERROR"),
    /SERVICE_KEY_IS_NOT_REGISTERED_ERROR/,
  );
});

test("ecosUrl: 통계코드·주기·기간·항목 순서", () => {
  assert.equal(
    ecosUrl({
      apiKey: "KEY",
      from: new Date("1990-01-01T00:00:00Z"),
      to: new Date("2026-12-13T00:00:00Z"),
      start: 1,
      end: 10000,
    }),
    "https://ecos.bok.or.kr/api/StatisticSearch/KEY/json/kr/1/10000/731Y001/D/19900101/20261213/0000001",
  );
});

test("parseEcos: 쉼표 숫자도 읽고, 데이터 없음(INFO-200)은 빈 목록", () => {
  const { rows, totalCount } = parseEcos({
    StatisticSearch: {
      list_total_count: 2,
      row: [
        { TIME: "20240102", DATA_VALUE: "1,300.5" },
        { TIME: "20240103", DATA_VALUE: "1310" },
      ],
    },
  });
  assert.equal(totalCount, 2);
  assert.deepEqual(rows, [
    { date: "2024-01-02", close: 1300.5, base: null },
    { date: "2024-01-03", close: 1310, base: null },
  ]);
  assert.deepEqual(parseEcos({ RESULT: { CODE: "INFO-200", MESSAGE: "해당하는 데이터가 없습니다." } }), {
    rows: [],
    totalCount: 0,
  });
  assert.throws(() => parseEcos({ RESULT: { CODE: "INFO-100", MESSAGE: "인증키가 유효하지 않습니다." } }), SourceError);
});
