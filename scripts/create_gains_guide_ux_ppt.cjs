const fs = require('fs');
const path = require('path');
const sharp = require('sharp');
const pptxgen = require('pptxgenjs');

const root = process.cwd();
const workspace = path.join(root, 'outputs', 'manual-20260613-gains-guide-ppt', 'presentations', 'gains-guide-ux');
const assetDir = path.join(workspace, 'assets');
const screenshotDir = path.join(assetDir, 'screenshots');
const outputDir = path.join(workspace, 'output');
const finalPptx = path.join(outputDir, 'gains-guide-ux-gamification.pptx');

fs.mkdirSync(screenshotDir, { recursive: true });
fs.mkdirSync(outputDir, { recursive: true });

const C = {
  blue: '#2563EB',
  blue2: '#1D4ED8',
  bg: '#F3F4F6',
  pale: '#EEF4FF',
  ink: '#111827',
  sub: '#6B7280',
  line: '#E5E7EB',
  green: '#10B981',
  orange: '#F97316',
  red: '#EF4444',
  purple: '#7C3AED',
  yellow: '#F59E0B',
};

function esc(s) {
  return String(s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function wrap(text, max = 17) {
  const out = [];
  let line = '';
  for (const token of String(text).split(' ')) {
    if ((line + ' ' + token).trim().length > max && line) {
      out.push(line);
      line = token;
    } else {
      line = (line + ' ' + token).trim();
    }
  }
  if (line) out.push(line);
  return out;
}

function text(x, y, value, opts = {}) {
  const size = opts.size || 28;
  const weight = opts.weight || 500;
  const color = opts.color || C.ink;
  const anchor = opts.anchor ? ` text-anchor="${opts.anchor}"` : '';
  return `<text x="${x}" y="${y}" font-family="Malgun Gothic, Arial, sans-serif" font-size="${size}" font-weight="${weight}" fill="${color}"${anchor}>${esc(value)}</text>`;
}

function multiText(x, y, value, opts = {}) {
  const lines = Array.isArray(value) ? value : wrap(value, opts.max || 18);
  return lines.map((line, i) => text(x, y + i * (opts.line || 34), line, opts)).join('');
}

function rect(x, y, w, h, fill = '#fff', r = 24, stroke = 'none') {
  return `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${fill}" stroke="${stroke}" stroke-width="${stroke === 'none' ? 0 : 2}"/>`;
}

function pill(x, y, label, fill, color = C.ink, w = 150) {
  return `${rect(x, y, w, 44, fill, 22)}${text(x + w / 2, y + 29, label, { size: 20, weight: 700, color, anchor: 'middle' })}`;
}

function card(x, y, w, h, title, body, opts = {}) {
  let s = rect(x, y, w, h, opts.fill || '#fff', opts.r || 24, opts.stroke || 'none');
  if (opts.icon) s += text(x + 28, y + 44, opts.icon, { size: 28 });
  s += text(x + (opts.icon ? 72 : 28), y + 44, title, { size: opts.titleSize || 25, weight: 800, color: opts.titleColor || C.ink });
  if (body) s += multiText(x + 28, y + 84, body, { size: opts.bodySize || 20, color: opts.bodyColor || C.sub, max: opts.max || 24, line: 29 });
  return s;
}

function progress(x, y, w, pct, color = C.blue) {
  return `${rect(x, y, w, 10, '#E5E7EB', 5)}${rect(x, y, Math.max(8, w * pct), 10, color, 5)}`;
}

function appBar(title, right = '') {
  return `${rect(0, 0, 900, 118, '#fff', 0)}
    ${text(44, 72, title, { size: 28, weight: 800 })}
    ${right ? text(820, 72, right, { size: 24, weight: 700, color: C.blue, anchor: 'middle' }) : ''}`;
}

function bottomNav(active) {
  const items = [
    ['홈', '⌂'],
    ['루틴', '▣'],
    ['프로필', '○'],
  ];
  let s = `${rect(0, 1460, 900, 140, '#fff', 0)}<line x1="0" y1="1460" x2="900" y2="1460" stroke="${C.line}" stroke-width="2"/>`;
  items.forEach((it, i) => {
    const x = 150 + i * 300;
    const on = it[0] === active;
    s += text(x, 1510, it[1], { size: 28, weight: 800, color: on ? C.blue : '#9CA3AF', anchor: 'middle' });
    s += text(x, 1550, it[0], { size: 22, weight: 700, color: on ? C.blue : '#9CA3AF', anchor: 'middle' });
  });
  return s;
}

function listTile(x, y, title, sub, icon = '•', trail = '›') {
  return `${rect(x, y, 804, 112, '#fff', 18)}
    ${text(x + 38, y + 68, icon, { size: 30, color: C.blue, weight: 800 })}
    ${text(x + 92, y + 44, title, { size: 24, weight: 800 })}
    ${sub ? text(x + 92, y + 78, sub, { size: 18, color: C.sub }) : ''}
    ${text(x + 760, y + 68, trail, { size: 34, color: '#9CA3AF', anchor: 'middle' })}`;
}

function renderPhone(screen) {
  const body = screen.body || '';
  const bg = screen.bg || C.bg;
  return `<svg width="900" height="1600" viewBox="0 0 900 1600" xmlns="http://www.w3.org/2000/svg">
    <rect width="900" height="1600" fill="${bg}"/>
    <rect x="0" y="0" width="900" height="42" fill="${screen.status || bg}"/>
    ${text(46, 29, '9:41', { size: 18, weight: 800, color: screen.statusText || C.ink })}
    ${text(810, 29, 'LTE 100%', { size: 16, weight: 700, color: screen.statusText || C.ink })}
    ${body}
  </svg>`;
}

function screenSvg(type) {
  switch (type) {
    case 'splash':
      return renderPhone({ bg: C.blue, status: C.blue, statusText: '#fff', body:
        `${text(450, 570, '🏋', { size: 88, anchor: 'middle', color: '#fff' })}
         ${text(450, 672, 'Gains & Guide', { size: 44, weight: 900, color: '#fff', anchor: 'middle' })}
         ${progress(250, 770, 400, 0.75, '#fff')}
         ${text(450, 840, '백그라운드 타이머 준비 중...', { size: 24, color: '#DBEAFE', anchor: 'middle' })}` });
    case 'journey':
      return renderPhone({ body: `${appBar('사용자 여정')}
        ${card(48, 160, 804, 150, '1. 목표 입력', '목표·경험·빈도·장비를 선택해 초기 프로필을 완성합니다.', { icon: '①' })}
        ${card(48, 340, 804, 150, '2. 오늘 운동 수행', '추천 루틴과 직접 추가한 운동을 세트 단위로 기록합니다.', { icon: '②' })}
        ${card(48, 520, 804, 150, '3. AI 분석', 'CSV 기반 기록을 AI 코치가 읽고 증량·회복 가이드를 반환합니다.', { icon: '③' })}
        ${card(48, 700, 804, 150, '4. 리포트와 경쟁', '주간 리포트, 디로드, Big3 시즌 순위로 재방문 동기를 만듭니다.', { icon: '④' })}
        ${bottomNav('홈')}` });
    case 'onGoal':
      return renderPhone({ body: `${text(58, 88, 'Gains & Guide', { size: 24, weight: 800, color: C.blue })}${text(806, 88, '1 / 4', { size: 22, weight: 800, color: C.sub, anchor: 'middle' })}${progress(58, 120, 784, 0.25)}
        ${text(58, 220, '운동 목표가 무엇인가요?', { size: 36, weight: 900 })}
        ${card(58, 310, 784, 130, '근력 향상', '3대 운동과 점진적 과부하 중심', { icon: '💪', stroke: C.blue })}
        ${card(58, 470, 784, 130, '근육 증가', '볼륨과 자극 중심의 루틴 추천', { icon: '📈' })}
        ${card(58, 630, 784, 130, '체지방 감량', '유산소와 회복 지표를 함께 관리', { icon: '🔥' })}
        ${rect(58, 1440, 784, 96, C.blue, 24)}${text(450, 1500, '다음', { size: 27, weight: 800, color: '#fff', anchor: 'middle' })}` });
    case 'onLevel':
      return renderPhone({ body: `${text(58, 88, 'Gains & Guide', { size: 24, weight: 800, color: C.blue })}${text(806, 88, '2 / 4', { size: 22, weight: 800, color: C.sub, anchor: 'middle' })}${progress(58, 120, 784, 0.5)}
        ${text(58, 220, '운동 경험은 어느 정도인가요?', { size: 34, weight: 900 })}
        ${card(58, 310, 784, 130, '초보자', '기본 자세와 낮은 진입 장벽', { icon: '🌱' })}
        ${card(58, 470, 784, 130, '중급자', '중량 상승과 주간 볼륨 관리', { icon: '⚡', stroke: C.blue })}
        ${card(58, 630, 784, 130, '고급자', '고빈도 분할과 피로 관리', { icon: '🏆' })}
        ${rect(58, 1440, 370, 96, '#fff', 24, C.line)}${text(243, 1500, '이전', { size: 27, weight: 800, color: C.sub, anchor: 'middle' })}
        ${rect(472, 1440, 370, 96, C.blue, 24)}${text(657, 1500, '다음', { size: 27, weight: 800, color: '#fff', anchor: 'middle' })}` });
    case 'onFreq':
      return renderPhone({ body: `${text(58, 88, 'Gains & Guide', { size: 24, weight: 800, color: C.blue })}${text(806, 88, '3 / 4', { size: 22, weight: 800, color: C.sub, anchor: 'middle' })}${progress(58, 120, 784, 0.75)}
        ${text(58, 220, '일주일에 몇 번 운동하나요?', { size: 34, weight: 900 })}
        ${['2회','3회','4회','5회 이상'].map((v,i)=>card(58,310+i*142,784,112,v, i===1?'직장인 루틴 기준 추천 빈도':'', {icon:String(i+2), stroke:i===1?C.blue:'none'})).join('')}
        ${rect(58, 1440, 370, 96, '#fff', 24, C.line)}${text(243, 1500, '이전', { size: 27, weight: 800, color: C.sub, anchor: 'middle' })}
        ${rect(472, 1440, 370, 96, C.blue, 24)}${text(657, 1500, '다음', { size: 27, weight: 800, color: '#fff', anchor: 'middle' })}` });
    case 'onEquip':
      return renderPhone({ body: `${text(58, 88, 'Gains & Guide', { size: 24, weight: 800, color: C.blue })}${text(806, 88, '4 / 4', { size: 22, weight: 800, color: C.sub, anchor: 'middle' })}${progress(58, 120, 784, 1)}
        ${text(58, 220, '사용 가능한 장비를 골라주세요', { size: 34, weight: 900 })}
        ${pill(58, 310, '바벨', C.pale, C.blue, 176)}${pill(260, 310, '덤벨', C.pale, C.blue, 176)}${pill(462, 310, '머신', '#fff', C.ink, 176)}
        ${pill(58, 380, '랙', C.pale, C.blue, 176)}${pill(260, 380, '케이블', '#fff', C.ink, 176)}${pill(462, 380, '유산소', C.pale, C.blue, 196)}
        ${card(58, 520, 784, 160, 'AI 힌트', '선택한 장비를 기준으로 검색 결과와 추천 루틴의 현실성이 높아집니다.', { icon: '✨', fill: '#EFF6FF' })}
        ${rect(58, 1440, 370, 96, '#fff', 24, C.line)}${text(243, 1500, '이전', { size: 27, weight: 800, color: C.sub, anchor: 'middle' })}
        ${rect(472, 1440, 370, 96, C.blue, 24)}${text(657, 1500, '시작하기', { size: 27, weight: 800, color: '#fff', anchor: 'middle' })}` });
    case 'home':
      return renderPhone({ body: `${appBar('오늘의 운동', '리포트')}
        ${card(48, 150, 804, 120, '디로드 예측', '피로 신호 낮음 · 오늘은 정상 강도 추천', { icon: '🛡', fill: '#ECFDF5', titleColor: '#047857' })}
        ${card(48, 300, 804, 130, 'Stronglifts 5x5 - Workout A', '백 스쿼트 · 벤치 프레스 · 펜들레이 로우', { icon: 'A', stroke: C.blue })}
        ${card(48, 460, 804, 132, '백 스쿼트', '5세트 × 5회 / 80kg · RPE 입력 대기', { icon: '🏋' })}
        ${card(48, 620, 804, 132, '플랫 벤치 프레스', '5세트 × 5회 / 60kg', { icon: '🏋' })}
        ${card(48, 780, 804, 132, '펜들레이 로우', '5세트 × 5회 / 55kg', { icon: '🏋' })}
        ${rect(48, 960, 384, 82, '#fff', 22, C.line)}${text(240, 1012, '운동 추가', { size: 24, weight: 800, color: C.blue, anchor:'middle' })}
        ${rect(468, 960, 384, 82, C.blue, 22)}${text(660, 1012, '운동 저장', { size: 24, weight: 800, color:'#fff', anchor:'middle' })}
        ${bottomNav('홈')}` });
    case 'setDetail':
      return renderPhone({ body: `${appBar('백 스쿼트')}
        ${card(48, 150, 804, 120, '세트별 기록', '무게·횟수·RPE·완료 상태를 한 화면에서 조정', { icon: '✓', fill: '#fff' })}
        ${[1,2,3,4,5].map((n,i)=>`${rect(48, 310+i*128, 804, 104, '#fff', 18)}${text(82, 374+i*128, `${n}세트`, {size:23,weight:800})}${text(250, 374+i*128, '80kg', {size:23})}${text(410, 374+i*128, '5회', {size:23})}${pill(560, 340+i*128, i<3?'RPE 8':'대기', i<3?'#FEF3C7':'#F3F4F6', i<3?'#92400E':C.sub, 150)}`).join('')}
        ${rect(48, 1010, 804, 80, C.blue, 22)}${text(450, 1060, '완료 세트 저장', { size: 24, weight: 800, color:'#fff', anchor:'middle' })}` });
    case 'restTimer':
      return renderPhone({ body: `${appBar('휴식 타이머')}
        ${text(450, 360, '03:00', { size: 94, weight: 900, color: C.blue, anchor: 'middle' })}
        ${progress(180, 440, 540, 0.62, C.orange)}
        ${text(450, 510, '다음 세트까지 회복 시간을 고정합니다', { size: 25, color: C.sub, anchor:'middle' })}
        ${pill(150, 640, '90초', '#fff', C.ink, 170)}${pill(365, 640, '180초', C.pale, C.blue, 170)}${pill(580, 640, '300초', '#fff', C.ink, 170)}
        ${rect(180, 820, 540, 92, C.blue, 24)}${text(450, 878, '타이머 시작', { size: 28, weight: 800, color:'#fff', anchor:'middle' })}` });
    case 'exerciseSearch':
      return renderPhone({ body: `${rect(0, 110, 900, 1490, '#fff', 42)}
        ${text(58, 190, '운동 추가', { size: 32, weight: 900 })}
        ${rect(58, 240, 784, 76, '#F9FAFB', 18, C.line)}${text(96, 288, '스쿼트 검색', { size: 22, color: C.sub })}
        ${pill(58, 348, '전체', C.pale, C.blue, 120)}${pill(200, 348, '가슴', '#fff', C.ink, 120)}${pill(342, 348, '등', '#fff', C.ink, 120)}${pill(484, 348, '하체', C.pale, C.blue, 120)}
        ${listTile(48, 440, '백 스쿼트', '바벨 · 하체 · 중급', '🏋', '+')}
        ${listTile(48, 570, '프론트 스쿼트', '바벨 · 하체 · 고급', '🏋', '+')}
        ${listTile(48, 700, '레그 프레스', '머신 · 하체 · 초급', '▣', '+')}
        ${listTile(48, 830, '런닝머신', '유산소 · 시간 기반', '🏃', '+')}` });
    case 'aiCoach':
      return renderPhone({ body: `${appBar('AI 코치 분석')}
        ${card(48, 150, 804, 132, '데이터를 분석 중입니다...', '운동 기록 CSV를 기반으로 오늘 세션을 해석합니다.', { icon: '🤖', fill: '#EFF6FF' })}
        ${card(48, 320, 804, 290, 'AI 코치 분석 결과', '스쿼트는 목표 RPE 안에서 완료했습니다. 다음 세션은 +2.5kg 증량을 제안합니다. 벤치는 마지막 세트 피로가 높아 동일 중량 유지가 좋아요.', { icon: '✨', max: 28 })}
        ${card(48, 650, 804, 170, '증량 가이드', '백 스쿼트 +2.5kg · 벤치 유지 · 로우 +2.5kg', { icon: '📈', fill: '#ECFDF5' })}` });
    case 'settlement':
      return renderPhone({ body: `${appBar('운동 저장')}
        ${text(450, 260, '오늘 운동 완료', { size: 42, weight: 900, color: C.blue, anchor:'middle' })}
        ${card(48, 350, 804, 132, '저장 결과', '3개 운동 · 15세트 · 총 볼륨 5.8t', { icon: '✓', fill:'#ECFDF5' })}
        ${card(48, 520, 804, 132, '다음 루틴', '내일은 A/B 교대 규칙에 맞춰 Workout B가 준비됩니다.', { icon: '↻' })}
        ${card(48, 690, 804, 132, '유산소 제안', '오늘 유산소 기록이 있으면 별도 코치 분석을 받을 수 있습니다.', { icon: '♥' })}` });
    case 'programs':
      return renderPhone({ body: `${appBar('요일별 프로그램', '나의 루틴')}
        ${card(48, 150, 804, 220, 'Stronglifts 5x5 (Master Custom)', '초중급 스트렝스 · A/B 코스 자동 교대 · 기록 기반 중량 반영', { icon: '🏋', fill:'#FEF2F2', titleColor:'#B91C1C', max:28 })}
        ${card(48, 400, 804, 220, 'PPL 3분할 (월~토)', 'Push/Pull/Legs를 요일별로 자동 배치합니다.', { icon: '↻', fill:'#F5F3FF', titleColor:C.purple })}
        ${card(48, 650, 804, 220, '다이어트 유산소 루틴', '매일 실내 사이클과 런닝머신을 병행합니다.', { icon:'🏃', fill:'#FFF7ED', titleColor:C.orange })}
        ${bottomNav('루틴')}` });
    case 'routineList':
      return renderPhone({ body: `${appBar('나의 루틴', '+')}
        ${listTile(48, 150, '상체 운동 A', '월 · 목 / 벤치, 숄더프레스, 딥스', 'A')}
        ${listTile(48, 280, '하체 운동 B', '화 · 금 / 스쿼트, 레그프레스', 'B')}
        ${listTile(48, 410, '유산소 회복', '일 / 실내 사이클 30분', 'C')}
        ${card(48, 580, 804, 150, '빈 상태 UX', '루틴이 없을 때는 생성 버튼과 설명을 먼저 보여 줍니다.', { icon:'+' })}
        ${bottomNav('루틴')}` });
    case 'routineCreate':
      return renderPhone({ body: `${appBar('새 루틴 만들기')}
        ${card(48, 150, 804, 190, '루틴 정보', '루틴 이름: 상체 운동 A\n설명: 가슴/어깨 위주', { icon:'✎' })}
        ${card(48, 370, 804, 160, '운동하는 요일', '', { icon:'📅' })}
        ${pill(100, 450, '월', C.pale, C.blue, 86)}${pill(204, 450, '화', '#fff', C.ink, 86)}${pill(308, 450, '수', '#fff', C.ink, 86)}${pill(412, 450, '목', C.pale, C.blue, 86)}${pill(516, 450, '금', '#fff', C.ink, 86)}
        ${card(48, 560, 804, 230, '운동 목록', '벤치 프레스 · 4세트 × 8회 / 60kg\n숄더 프레스 · 3세트 × 10회 / 30kg', { icon:'≡' })}
        ${rect(48, 850, 804, 90, C.blue, 22)}${text(450, 907, '루틴 저장', { size: 26, weight: 800, color:'#fff', anchor:'middle' })}` });
    case 'weekly':
      return renderPhone({ body: `${appBar('주간 레포트', '↻')}
        ${text(52, 150, '6월 1일 ~ 6월 7일', { size: 22, color: C.sub })}
        ${pill(48, 184, '훈련 3회', C.pale, C.blue, 150)}${pill(220, 184, '볼륨 14.2t', C.pale, C.blue, 170)}${pill(416, 184, 'RPE 8.1', '#FEF3C7', '#92400E', 140)}
        ${card(48, 270, 804, 150, '이번 주 핵심', '스쿼트 볼륨은 안정적이고 벤치 피로가 누적되었습니다.', { icon:'🧭' })}
        ${card(48, 450, 804, 150, '성과', '데드리프트 1RM 추정치 +3.1%', { icon:'🏆', fill:'#ECFDF5' })}
        ${card(48, 630, 804, 150, '주의', 'ACWR이 높아 다음 주 상체 볼륨 조절 권장', { icon:'⚠', fill:'#FFF7ED' })}
        ${card(48, 810, 804, 150, '액션 아이템', '벤치 동일 중량 유지 · 수면/휴식 체크', { icon:'✓' })}` });
    case 'reportLoading':
      return renderPhone({ body: `${appBar('주간 레포트')}
        ${text(450, 520, '◌', { size: 92, weight: 900, color: C.blue, anchor: 'middle' })}
        ${text(450, 650, '레포트를 생성하고 있습니다...', { size: 28, weight: 800, color: C.ink, anchor:'middle' })}
        ${text(450, 705, '이번 주 훈련 기록과 유산소 데이터를 정리합니다', { size: 22, color: C.sub, anchor:'middle' })}
        ${card(96, 850, 708, 150, '상태 피드백', '대기 시간이 있는 분석 작업은 명확한 로딩 문구로 불안을 줄입니다.', { icon:'…', fill:'#EFF6FF' })}` });
    case 'weeklyAi':
      return renderPhone({ body: `${appBar('주간 레포트')}
        ${card(48, 150, 804, 170, '다음 주 루틴 추천', '상체 피로를 낮추고 하체 진행은 유지하는 3일 루틴을 제안합니다.', { icon:'🏋', fill:'#EFF6FF' })}
        ${card(48, 350, 804, 260, '추천 운동', '월: 스쿼트 5×5 / 벤치 3×5\n수: OHP 5×5 / 데드 1×5\n금: 스쿼트 5×5 / 로우 5×5', { icon:'📋' })}
        ${rect(48, 650, 804, 86, C.blue, 22)}${text(450, 704, '추천 루틴 적용', { size: 25, weight:800, color:'#fff', anchor:'middle' })}
        ${card(48, 780, 804, 160, 'AI 코치 코멘트', '이번 주는 피로를 줄이되 운동 빈도는 유지하는 것이 핵심입니다.', { icon:'✨' })}` });
    case 'deload':
      return renderPhone({ body: `${appBar('회복 관리')}
        ${card(48, 150, 804, 190, '피로 점수', '중간 위험 · 최근 RPE와 실패 세트 증가', { icon:'🛡', fill:'#FFF7ED', titleColor:C.orange })}
        ${text(90, 420, '피로 신호', { size: 28, weight: 900 })}
        ${progress(90, 460, 720, 0.68, C.orange)}
        ${card(48, 540, 804, 160, '디로드 제안', '상체 보조 운동 볼륨 20% 감소 · 메인 리프트는 동일 중량 유지', { icon:'↓' })}
        ${card(48, 730, 804, 160, 'UX 역할', '위험 경고가 아니라 다음 행동으로 연결되는 회복 가이드입니다.', { icon:'✓' })}` });
    case 'profile':
      return renderPhone({ body: `${appBar('신체 프로필')}
        ${listTile(48, 150, '시즌 3대 기록', '스쿼트·벤치·데드 시즌별 최고 기록', '🏆')}
        ${listTile(48, 280, '날짜별 운동 기록', '저장된 운동 세션 다시 보기', '↺')}
        ${listTile(48, 410, '건강 앱에서 유산소 동기화', '최근 7일 러닝·사이클·심박수', '♥')}
        ${card(48, 570, 804, 120, '몸무게 (kg)', '78.2', { icon:'⚖' })}
        ${card(48, 720, 804, 120, '골격근량 (kg)', '35.4', { icon:'▣' })}
        ${rect(48, 900, 804, 86, C.blue, 22)}${text(450, 954, '저장하기', { size: 25, weight:800, color:'#fff', anchor:'middle' })}
        ${bottomNav('프로필')}` });
    case 'history':
      return renderPhone({ body: `${appBar('운동 기록')}
        ${listTile(48, 150, '2026-06-12', '백 스쿼트 · 벤치 · 로우', '📅')}
        ${listTile(48, 280, '2026-06-10', 'OHP · 데드리프트', '📅')}
        ${listTile(48, 410, '2026-06-08', '백 스쿼트 · 벤치 · 로우', '📅')}
        ${card(48, 590, 804, 210, '상세 화면', '백 스쿼트 80kg × 5회 · 세트 5 · RPE 8\n벤치 60kg × 5회 · 세트 5 · RPE 9', { icon:'≡' })}` });
    case 'health':
      return renderPhone({ body: `${appBar('유산소 동기화')}
        ${card(48, 150, 804, 180, '건강 앱에서 가져오기', '최근 7일 러닝·사이클 등과 심박수 정보를 불러옵니다.', { icon:'♥', fill:'#FFF1F2', titleColor:'#BE123C' })}
        ${card(48, 370, 804, 140, '동기화 결과', '유산소 4건을 가져왔습니다.', { icon:'✓', fill:'#ECFDF5' })}
        ${card(48, 550, 804, 180, '분석 활용', '주간 리포트에서 유산소 일수, 총 시간, 심박 존을 함께 보여 줍니다.', { icon:'📈' })}` });
    case 'big3Join':
      return renderPhone({ body: `${appBar('시즌 3대 기록')}
        ${pill(90, 136, '내 기록', C.pale, C.blue, 300)}${pill(510, 136, '리더보드', '#fff', C.ink, 300)}
        ${card(48, 230, 804, 190, '2026 Summer Season', '리더보드에는 선택한 별칭만 표시됩니다.', { icon:'🏆' })}
        ${card(48, 450, 804, 190, '이번 시즌 기록을 남기려면 참가가 필요해요', '공개 별칭: iron_guide', { icon:'✎' })}
        ${rect(48, 690, 804, 88, C.blue, 22)}${text(450, 745, '시즌 참가하기', { size:25, weight:800, color:'#fff', anchor:'middle' })}` });
    case 'big3Submit':
      return renderPhone({ body: `${appBar('시즌 3대 기록')}
        ${card(48, 150, 804, 145, '시즌 최고 기록 (Epley 1RM)', '스쿼트 132.5kg · 벤치 92.5kg · 데드 165.0kg', { icon:'📊' })}
        ${card(48, 325, 804, 120, '내 시즌 순위', '내 순위 18위 · 전체 214명', { icon:'🏅', fill:'#EFF6FF', titleColor:C.blue })}
        ${card(48, 475, 804, 170, '스쿼트 기록 제출', '무게 120kg · 반복 5회', { icon:'🏋' })}
        ${card(48, 675, 804, 170, '벤치 기록 제출', '무게 85kg · 반복 5회', { icon:'🏋' })}
        ${card(48, 875, 804, 170, '데드 기록 제출', '무게 150kg · 반복 5회', { icon:'🏋' })}` });
    case 'leaderboard':
      return renderPhone({ body: `${appBar('시즌 3대 기록')}
        ${pill(90, 136, '내 기록', '#fff', C.ink, 300)}${pill(510, 136, '리더보드', C.pale, C.blue, 300)}
        ${listTile(48, 240, '1  power_lee', 'S 190.0 · B 130.0 · D 230.0', '1', '550.0')}
        ${listTile(48, 370, '2  squatpark', 'S 180.0 · B 125.0 · D 220.0', '2', '525.0')}
        ${listTile(48, 500, '3  guidekim', 'S 170.0 · B 120.0 · D 210.0', '3', '500.0')}
        ${rect(0, 1450, 900, 110, '#fff', 0)}${text(450, 1516, '내 순위 18위 · 전체 214명', {size:23, weight:800, color:C.blue, anchor:'middle'})}` });
    case 'privacy':
      return renderPhone({ body: `${appBar('공개 설정')}
        ${card(48, 150, 804, 180, '시즌 참가 중', '공개 별칭: guide_lifter', { icon:'✓', fill:'#ECFDF5' })}
        ${rect(48, 380, 804, 128, '#fff', 20)}${text(92, 430, '리더보드에 표시', {size:25, weight:800})}${text(92, 466, '끄면 기록은 유지되고 순위만 숨깁니다', {size:19, color:C.sub})}${rect(720, 414, 88, 44, C.blue, 24)}${rect(764, 418, 36, 36, '#fff', 18)}
        ${card(48, 550, 804, 190, '신뢰 UX', '경쟁 기능 안에서도 이메일·내부 ID를 노출하지 않고 선택권을 줍니다.', { icon:'🔒' })}` });
    case 'gamification':
      return renderPhone({ body: `${appBar('게이미피케이션 구조')}
        ${card(48, 150, 804, 140, '진행률', '온보딩 단계, 휴식 타이머, 피로 점수 바', { icon:'▰', fill:'#EFF6FF' })}
        ${card(48, 320, 804, 140, '성취', '주간 성과 카드, 목표 유산소 달성, 기록 저장 피드백', { icon:'🏆', fill:'#ECFDF5' })}
        ${card(48, 490, 804, 140, '경쟁', 'Big3 시즌 참가, 순위, 리더보드', { icon:'🏅', fill:'#FEF3C7' })}
        ${card(48, 660, 804, 140, '개인화', '목표·장비·기록 기반 루틴 추천', { icon:'✨', fill:'#F5F3FF' })}` });
    case 'uiSystem':
      return renderPhone({ body: `${appBar('UI 시스템')}
        ${card(48, 150, 804, 150, '카드 기반 정보 구조', '한 화면에서 운동, 경고, 리포트, 입력을 구분합니다.', { icon:'▣' })}
        ${card(48, 330, 804, 150, '블루 액션 컬러', '주요 CTA와 선택 상태를 일관되게 표시합니다.', { icon:'●', titleColor:C.blue })}
        ${card(48, 510, 804, 150, '상태 피드백', '스낵바, 로딩, 진행률, 비활성 버튼으로 결과를 알려 줍니다.', { icon:'✓' })}
        ${card(48, 690, 804, 150, '하단 탭 3개', '홈·루틴·프로필로 반복 사용 동선을 짧게 유지합니다.', { icon:'⌂' })}` });
    case 'uxPrinciples':
      return renderPhone({ body: `${appBar('UX 원칙')}
        ${card(48, 150, 804, 150, '운동 중 입력 부담 최소화', '세트 단위 기록과 기본값으로 빠른 입력을 지원합니다.', { icon:'1' })}
        ${card(48, 330, 804, 150, '분석은 다음 행동으로 연결', 'AI 코멘트가 증량, 유지, 디로드 같은 선택으로 이어집니다.', { icon:'2' })}
        ${card(48, 510, 804, 150, '초보자도 길을 잃지 않게', '온보딩과 프로그램 프리셋이 시작 장벽을 낮춥니다.', { icon:'3' })}
        ${card(48, 690, 804, 150, '경쟁은 선택형으로', '참가·공개 여부를 사용자가 직접 관리합니다.', { icon:'4' })}` });
    case 'roadmap':
      return renderPhone({ body: `${appBar('확장 방향')}
        ${card(48, 150, 804, 140, '배지/연속 기록', '주간 완료율과 연속 운동일로 습관 형성 강화', { icon:'🏅' })}
        ${card(48, 320, 804, 140, '시즌 미션', 'Big3 외에도 볼륨, 유산소, 회복 미션 제공', { icon:'🎯' })}
        ${card(48, 490, 804, 140, '친구/소그룹', '공개 리더보드보다 부담이 낮은 그룹 경쟁', { icon:'👥' })}
        ${card(48, 660, 804, 140, '코치 알림', '디로드와 루틴 조정을 적절한 시점에 제안', { icon:'🔔' })}` });
    case 'summary':
    default:
      return renderPhone({ body: `${appBar('Gains & Guide')}
        ${text(450, 250, '기록 → 분석 → 추천 → 경쟁', { size: 44, weight: 900, color:C.blue, anchor:'middle' })}
        ${card(48, 360, 804, 170, '서비스 핵심', '운동 기록을 단순 저장이 아니라 다음 루틴과 동기부여로 연결합니다.', { icon:'✓', fill:'#EFF6FF' })}
        ${card(48, 570, 804, 170, 'UX 핵심', '운동 중에는 빠르게, 운동 후에는 의미 있게 보여 줍니다.', { icon:'✓', fill:'#ECFDF5' })}
        ${card(48, 780, 804, 170, '게이미피케이션 핵심', '진행률·성취·순위·개인화를 균형 있게 사용합니다.', { icon:'✓', fill:'#FEF3C7' })}` });
  }
}

const slides = [
  ['splash', 'Gains & Guide UX/기능/게이미피케이션 분석', ['운동 기록 앱의 핵심 흐름을 화면 단위로 설명', '각 페이지마다 화면 캡처형 이미지를 1개씩 배치', '기능, UX 의도, 게이미피케이션 요소를 함께 정리'], '브랜드 신호와 로딩 진행률로 앱 진입 경험을 명확히 만든다.'],
  ['journey', '전체 사용자 여정', ['목표 입력에서 운동 수행, AI 분석, 주간 리포트, 시즌 경쟁으로 이어지는 폐쇄 루프', '단순 기록 앱이 아니라 다음 행동을 계속 제안하는 구조'], '기록이 보상과 추천으로 되돌아오는 루프가 재방문 동기가 된다.'],
  ['onGoal', '온보딩 1: 목표 선택', ['사용자는 근력 향상, 근육 증가, 체지방 감량 등 목적을 먼저 선택', '초기 선택값은 이후 루틴 추천과 코칭 문맥으로 연결'], '선택 카드와 진행률 바가 시작 단계를 작게 쪼개 진입 부담을 낮춘다.'],
  ['onLevel', '온보딩 2: 경험 수준', ['초보자/중급자/고급자 기준으로 운동 강도와 설명 수준을 조정', '선택된 카드는 강조 테두리로 즉시 피드백'], '사용자 수준을 명시하게 해서 개인화 기대감을 형성한다.'],
  ['onFreq', '온보딩 3: 운동 빈도', ['주간 운동 가능 횟수를 입력해 루틴 현실성을 높임', '특히 주 3회 직장인 루틴 같은 실제 사용 패턴을 반영'], '빈도 선택은 사용자가 스스로 약속을 세우는 가벼운 커밋먼트 장치다.'],
  ['onEquip', '온보딩 4: 장비 선택', ['사용 가능한 장비를 선택해 검색과 추천의 실패 확률을 낮춤', '마지막 단계 CTA는 시작하기로 전환'], '장비 선택은 “나에게 맞는 앱”이라는 개인화 보상을 만든다.'],
  ['home', '홈: 오늘의 운동 허브', ['오늘 수행할 루틴, 디로드 예측, 운동 저장 CTA가 한 화면에 모임', '하단 탭은 홈/루틴/프로필 3개로 반복 사용 동선을 단순화'], '오늘 해야 할 과제를 명확히 보여 주는 데일리 퀘스트 구조다.'],
  ['setDetail', '세트별 기록 UX', ['무게, 횟수, RPE, 완료 상태를 세트 단위로 기록', '기본값을 유지하면서 필요한 부분만 빠르게 수정 가능'], '세트를 체크해 나가는 과정 자체가 작은 완료 보상으로 작동한다.'],
  ['restTimer', '휴식 타이머', ['90초, 180초, 300초 등 휴식 시간을 고정해 세트 간 리듬을 유지', '진행률 바와 큰 숫자 타이머로 운동 중 시인성을 확보'], '카운트다운은 다음 행동을 기다리게 하는 즉각적 진행 피드백이다.'],
  ['exerciseSearch', '운동 검색/추가', ['검색창, 근육군 탭, 장비 필터로 운동을 빠르게 찾음', '웨이트와 유산소를 같은 선택 경험 안에 포함'], '탐색을 짧게 만들수록 운동 중 앱 이탈이 줄어든다.'],
  ['aiCoach', 'AI 코치 분석', ['운동 기록 CSV를 AI가 해석하고 증량/유지/회복 가이드를 반환', '분석 결과와 progression 데이터를 앱 상태에 반영'], '기록의 보상을 숫자 저장이 아니라 코칭 피드백으로 확장한다.'],
  ['settlement', '운동 완료/정산', ['저장 결과, 다음 루틴, 유산소 코치 제안을 한 번에 제공', '운동 후 바로 다음 방문 이유를 만들어 줌'], '완료 화면은 세션 종료 보상과 다음 퀘스트 안내를 겸한다.'],
  ['programs', '요일별 프로그램', ['Stronglifts 5x5, PPL, 유산소 루틴 등 프리셋 제공', '요일에 따라 자동으로 운동 목록을 전환'], '프리셋은 사용자가 “무엇을 할지” 고민하는 비용을 줄인다.'],
  ['routineList', '나의 루틴 목록', ['사용자가 직접 만든 루틴을 목록으로 관리', '생성, 선택, 삭제 같은 루틴 관리 흐름의 중심'], '내 루틴이 쌓이는 구조는 소유감과 장기 사용 동기를 만든다.'],
  ['routineCreate', '새 루틴 만들기', ['루틴 이름, 설명, 요일, 운동 목록을 한 화면에서 구성', '운동 추가와 순서 변경으로 개인 루틴 편집 가능'], '요일 칩과 운동 목록은 사용자의 계획을 시각적으로 고정한다.'],
  ['weekly', '주간 레포트', ['훈련 횟수, 볼륨, RPE, 유산소 시간을 배지로 요약', '성과, 경고, 액션 아이템을 카드 단위로 분리'], '주간 회고는 사용자가 성장하고 있다는 감각을 제공한다.'],
  ['reportLoading', '분석/생성 로딩 상태', ['주간 레포트 생성처럼 시간이 필요한 작업에는 전용 로딩 문구를 제공', '무엇을 처리 중인지 알려 사용자가 기다릴 이유를 이해하게 함'], '진행 중 상태를 보여 주면 보상 직전의 이탈을 줄이고 앱이 멈추지 않았다는 신뢰를 준다.'],
  ['weeklyAi', 'AI 루틴 추천/코멘트', ['주간 데이터 기반으로 다음 주 루틴과 코멘트를 생성', '추천 루틴을 바로 적용할 수 있어 분석이 행동으로 이어짐'], '분석 결과가 즉시 적용 가능한 보상으로 바뀐다.'],
  ['deload', '디로드/회복 관리', ['RPE, 피로 신호, 최근 진행 기록을 바탕으로 디로드 필요성을 안내', '위험 경고보다 다음 행동 제안을 중심으로 설계'], '과훈련 방지는 실패 패널티가 아니라 회복 미션으로 제시된다.'],
  ['profile', '신체 프로필', ['체중, 골격근량, 출생연도, 건강 앱 동기화 진입점 제공', 'Big3 기록과 운동 기록 조회로 확장'], '프로필은 개인화 데이터와 성취 데이터가 만나는 허브다.'],
  ['history', '날짜별 운동 기록', ['운동한 날짜 목록과 상세 세트 기록을 조회', '과거 기록이 progression과 리포트의 근거가 됨'], '히스토리는 누적 성취를 확인하는 저장소 역할을 한다.'],
  ['health', '건강 앱 유산소 동기화', ['최근 7일 러닝, 사이클, 심박수 데이터를 가져옴', '웨이트 중심 앱에 심폐/회복 관점을 추가'], '외부 건강 데이터가 앱 안의 성장 서사를 더 풍부하게 만든다.'],
  ['big3Join', 'Big3 시즌 참가', ['별칭 기반으로 시즌에 참여하고 개인정보 노출을 제한', '참가하기 CTA로 경쟁 기능의 진입점을 명확히 함'], '시즌 참여는 기록 활동을 경쟁형 챌린지로 바꾼다.'],
  ['big3Submit', 'Big3 기록 제출', ['스쿼트, 벤치, 데드리프트 무게와 반복수를 제출', 'Epley 1RM으로 시즌 최고 기록과 합산을 계산'], '개별 운동 기록이 점수화되어 명확한 성장 목표가 된다.'],
  ['leaderboard', '리더보드', ['순위, 별칭, 종목별 기록, 합산 기록을 리스트로 제공', '내 순위는 하단 고정 영역에서 계속 확인'], '사회적 비교를 통해 반복 제출과 기록 갱신을 유도한다.'],
  ['privacy', '경쟁 기능의 선택권', ['리더보드 공개 여부를 사용자가 직접 전환', '기록은 유지하면서 순위 노출만 숨길 수 있음'], '경쟁 피로를 줄이고 사용자가 통제감을 갖도록 만든다.'],
  ['gamification', '게이미피케이션 사용 방식', ['진행률, 성취, 경쟁, 개인화가 앱 전반에 분산되어 있음', '보상은 과장된 배지가 아니라 운동 행동과 직접 연결'], '핵심은 사용자를 오래 붙잡는 장식이 아니라 다음 운동을 하게 만드는 구조다.'],
  ['uiSystem', 'UI 시스템 설명', ['카드형 정보 구조, 블루 액션 컬러, 상태 피드백이 일관되게 반복', '운동 중에도 빠르게 스캔할 수 있는 밀도 유지'], '일관된 시각 언어가 앱의 신뢰도와 사용 속도를 높인다.'],
  ['uxPrinciples', 'UX 설계 원칙', ['입력 부담 최소화, 분석의 행동화, 초보자 지원, 선택형 경쟁', '운동 전/중/후의 서로 다른 맥락을 분리해 설계'], '운동 앱의 UX는 예쁜 화면보다 방해하지 않는 흐름이 중요하다.'],
  ['roadmap', '게이미피케이션 확장 아이디어', ['연속 기록, 시즌 미션, 친구 그룹, 코치 알림으로 확장 가능', '현재 구조와 충돌하지 않는 범위에서 동기부여 강화'], '향후 확장은 경쟁보다 습관 형성을 중심에 두는 것이 안전하다.'],
  ['summary', '최종 정리', ['Gains & Guide는 기록, 분석, 추천, 경쟁을 하나의 루프로 묶음', 'UX는 운동 중 입력을 줄이고 운동 후 의미 있는 피드백을 강화', '게이미피케이션은 진행률·성취·순위·개인화로 자연스럽게 사용됨'], '결론적으로 앱은 “오늘 기록”을 “다음 성장”으로 바꾸는 경험을 설계한다.'],
  ['home', '발표 마무리: 핵심 메시지', ['화면별 기능은 모두 운동 지속성을 높이는 방향으로 연결됨', 'AI 코칭과 시즌 경쟁은 차별화 포인트', 'PPT 설명에서는 각 화면의 역할과 사용자의 다음 행동을 중심으로 말하면 좋음'], '한 문장으로는 “운동을 기록하게 하고, 기록이 다시 운동하게 만드는 앱”이다.'],
];

async function writeScreenshots() {
  for (let i = 0; i < slides.length; i++) {
    const [type] = slides[i];
    const svg = screenSvg(type);
    const file = path.join(screenshotDir, `${String(i + 1).padStart(2, '0')}-${type}.png`);
    await sharp(Buffer.from(svg)).png().toFile(file);
    slides[i].push(file);
  }
}

function addSlide(pptx, index, slideSpec) {
  const [type, title, bullets, note, imagePath] = slideSpec;
  const slide = pptx.addSlide();
  slide.background = { color: 'F8FAFC' };
  slide.addShape(pptx.ShapeType.rect, { x: 0, y: 0, w: 13.333, h: 7.5, fill: { color: 'F8FAFC' }, line: { color: 'F8FAFC' } });
  slide.addText(`0${Math.ceil(index / 6)}`.slice(-2), { x: 0.35, y: 0.28, w: 0.55, h: 0.25, fontFace: 'Malgun Gothic', fontSize: 8, bold: true, color: '2563EB', margin: 0 });
  slide.addText('Gains & Guide UX Deck', { x: 0.92, y: 0.24, w: 2.2, h: 0.28, fontFace: 'Malgun Gothic', fontSize: 8.5, bold: true, color: '64748B', margin: 0 });
  slide.addText(String(index + 1).padStart(2, '0'), { x: 12.35, y: 0.25, w: 0.5, h: 0.25, fontFace: 'Aptos', fontSize: 9, bold: true, color: '94A3B8', margin: 0, align: 'right' });
  slide.addShape(pptx.ShapeType.roundRect, { x: 0.52, y: 0.7, w: 4.0, h: 6.25, rectRadius: 0.15, fill: { color: '111827' }, line: { color: '111827' } });
  slide.addImage({ path: imagePath, x: 0.68, y: 0.85, w: 3.68, h: 5.95 });
  slide.addText(title, { x: 5.05, y: 0.82, w: 7.55, h: 0.8, fontFace: 'Malgun Gothic', fontSize: 25, bold: true, color: '0F172A', breakLine: false, fit: 'shrink', margin: 0 });
  slide.addText('화면/기능 설명', { x: 5.08, y: 1.85, w: 1.7, h: 0.3, fontFace: 'Malgun Gothic', fontSize: 10, bold: true, color: '2563EB', margin: 0 });
  let y = 2.24;
  bullets.forEach((b) => {
    slide.addText('•', { x: 5.1, y, w: 0.18, h: 0.25, fontFace: 'Malgun Gothic', fontSize: 11, bold: true, color: '2563EB', margin: 0 });
    slide.addText(b, { x: 5.36, y: y - 0.01, w: 6.85, h: 0.5, fontFace: 'Malgun Gothic', fontSize: 13.2, color: '334155', fit: 'shrink', margin: 0.02, breakLine: false });
    y += 0.67;
  });
  slide.addShape(pptx.ShapeType.roundRect, { x: 5.05, y: 5.55, w: 7.55, h: 1.25, rectRadius: 0.08, fill: { color: 'EFF6FF' }, line: { color: 'BFDBFE' } });
  slide.addText('UX · 게이미피케이션 포인트', { x: 5.34, y: 5.76, w: 3.2, h: 0.25, fontFace: 'Malgun Gothic', fontSize: 10.5, bold: true, color: '1D4ED8', margin: 0 });
  slide.addText(note, { x: 5.34, y: 6.08, w: 6.95, h: 0.48, fontFace: 'Malgun Gothic', fontSize: 13.5, color: '1E293B', fit: 'shrink', margin: 0.02, breakLine: false });
}

async function main() {
  await writeScreenshots();
  const pptx = new pptxgen();
  pptx.layout = 'LAYOUT_WIDE';
  pptx.author = 'OpenAI Codex';
  pptx.subject = 'Gains & Guide 화면별 UX 및 게이미피케이션 분석';
  pptx.title = 'Gains & Guide UX/Gamification Deck';
  pptx.company = 'Gains & Guide';
  pptx.lang = 'ko-KR';
  pptx.theme = {
    headFontFace: 'Malgun Gothic',
    bodyFontFace: 'Malgun Gothic',
    lang: 'ko-KR',
  };
  slides.forEach((s, i) => addSlide(pptx, i, s));
  await pptx.writeFile({ fileName: finalPptx });
  console.log(finalPptx);
  console.log(`slides=${slides.length}`);
  console.log(`screenshots=${screenshotDir}`);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
