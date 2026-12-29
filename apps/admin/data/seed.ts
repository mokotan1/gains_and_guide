// Fixtures contain identifiers, counts and timestamps for invented accounts only.
export const seed = `
  insert into admin_accounts (id, alias, provider, joined_at, last_seen_at)
  select id, alias, provider,
    least(now_at, (kst_day - age + time '09:00') at time zone 'Asia/Seoul'),
    case when seen is not null then least(now_at, (kst_day - seen + time '14:00') at time zone 'Asia/Seoul') end
  from demo_clock cross join (values
    ('demo-aria', '아리아', '구글', 15, 0), ('demo-bora', '보라', '카카오', 12, 1),
    ('demo-chan', '찬', '구글', 8, 0), ('demo-du', '두리', '애플', 7, 0),
    ('demo-eun', '은솔', '카카오', 6, 2), ('demo-ha', '하람', '구글', 4, 0),
    ('demo-jin', '진', '구글', 3, null), ('demo-min', '민서', '카카오', 2, 1),
    ('demo-re', '레나', '애플', 1, 0), ('demo-sol', '솔', '카카오', 0, 0),
    ('demo-yul', '율', '구글', 0, null), ('demo-on', '온유', '애플', 18, null)
  ) as fixtures(id, alias, provider, age, seen);

  insert into admin_record_events (user_id, kind, created_at)
  select user_id, kind, least(now_at, (kst_day - age + time '14:00') at time zone 'Asia/Seoul')
  from demo_clock cross join (values
    ('demo-aria','food',14,1), ('demo-aria','food',8,1), ('demo-aria','food',6,3),
    ('demo-aria','workout',3,1), ('demo-aria','food',0,2), ('demo-aria','workout',0,1),
    ('demo-bora','workout',11,1), ('demo-bora','food',5,2), ('demo-bora','food',1,3),
    ('demo-chan','workout',7,1), ('demo-chan','workout',1,1), ('demo-chan','food',0,1),
    ('demo-du','food',6,1), ('demo-du','workout',0,1), ('demo-eun','food',4,2),
    ('demo-eun','workout',2,1), ('demo-ha','food',3,2), ('demo-ha','food',2,2),
    ('demo-ha','workout',0,1), ('demo-min','workout',1,1), ('demo-re','food',0,1),
    ('demo-sol','food',0,1)
  ) as fixtures(user_id, kind, age, occurrences)
  cross join lateral generate_series(1, occurrences);

  insert into admin_food_misses (kind, value, created_at)
  select kind, value, now_at - age * interval '1 hour'
  from demo_clock cross join (values
    ('barcode','8800000000010',1,6), ('barcode','8800000000027',3,3),
    ('search','데모 통밀 또띠아',4,9), ('search','데모 무가당 두유',6,5),
    ('search','데모 검은콩 파스타',10,2), ('search','지난 관측 창 예시',25,1)
  ) as fixtures(kind, value, age, occurrences)
  cross join lateral generate_series(1, occurrences);

  insert into admin_api_events (route, status, created_at)
  select route, status, now_at - age * interval '1 minute'
  from demo_clock cross join (values
    ('/api/foods/search',200,5,87), ('/api/records',200,8,144),
    ('/api/foods/search',429,12,2), ('/api/foods/barcode',503,23,1),
    ('/api/records',500,54,1), ('/api/records',502,135,1), ('/api/records',500,1500,1)
  ) as fixtures(route, status, age, occurrences)
  cross join lateral generate_series(1, occurrences);

  insert into admin_requests (id, kind, user_id, message, created_at)
  select id, kind, user_id, message, now_at - age * interval '1 hour'
  from demo_clock cross join (values
    ('demo-request-1', 'deletion', 'demo-on', '테스트 계정 삭제를 요청합니다.', 3),
    ('demo-request-2', 'feedback', 'demo-eun', '검색 결과가 없을 때 제안할 수 있으면 좋겠어요.', 8),
    ('demo-request-3', 'feedback', 'demo-re', '운동 기록에서 최근 항목을 다시 선택하고 싶어요.', 14)
  ) as fixtures(id, kind, user_id, message, age);

  insert into admin_announcements (id, title, body, status, created_at, updated_at)
  select id, title, body, status, now_at - age * interval '1 day', now_at - age * interval '1 day'
  from demo_clock cross join (values
    ('demo-notice-1','파일럿 테스트 안내','기록과 검색을 사용해 보고 의견을 남겨 주세요.','published',4),
    ('demo-notice-2','정기 점검 안내','점검 시간이 확정되면 다시 안내하겠습니다.','draft',1)
  ) as fixtures(id, title, body, status, age);
`;
