-- 하루 한 번 수집 스케줄. 마이그레이션이 아니라 SQL Editor에서 한 번만 직접 실행한다.
-- (비밀값이 들어가므로 저장소에 실제 값을 커밋하지 말 것)
--
-- 금융위원회 시세는 기준일 다음 영업일 오후 1시(KST) 이후에 갱신된다.
-- 올라오는 대로 최대한 빨리 받도록 평일 13:00~18:30 KST(04:00~09:30 UTC)에 30분마다 부른다.
-- (하루 12회 × 약 40종목 ≈ 500건. 공공데이터포털 개발계정 하루 10,000건 한도 안)
-- 이미 받은 날짜는 덮어쓰기만 하므로 여러 번 불러도 안전하고,
-- 처음 전체 기간을 받을 때 시간 제한으로 남은 종목도 이어서 받는다.

create extension if not exists pg_cron;
create extension if not exists pg_net;

-- 1) 비밀값을 Vault에 저장 (<...>를 실제 값으로 바꿔서 실행)
select vault.create_secret('https://<project-ref>.supabase.co', 'project_url');
select vault.create_secret('<COLLECT_SECRET과 같은 값>', 'collect_secret');

-- 2) 스케줄 등록
select cron.schedule(
  'collect-daily',
  '*/30 4-9 * * 1-5',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/collect-daily',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-collect-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'collect_secret')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 150000
  );
  $$
);

-- 확인:
--   select * from cron.job;
--   select * from public.collect_runs order by id desc limit 10;
-- 해제:
--   select cron.unschedule('collect-daily');
