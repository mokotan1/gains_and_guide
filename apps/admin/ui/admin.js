const svgNamespace = "http://www.w3.org/2000/svg";
const paths = {
  dashboard: "M3 3h7v7H3z M14 3h7v7h-7z M3 14h7v7H3z M14 14h7v7h-7z",
  users: "M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2 M22 21v-2a4 4 0 0 0-3-3.9 M13 7a4 4 0 1 1-8 0 4 4 0 0 1 8 0 M16 3.1a4 4 0 0 1 0 7.8",
  inbox: "M3 13l3-8h12l3 8v6H3z M3 13h5l2 3h4l2-3h5",
  food: "M4 4v6a3 3 0 0 0 6 0V4 M7 4v17 M19 21V4c-4 2-5 8-5 10h5",
  errors: "M3 12h4l3-7 4 14 3-7h4",
  bell: "M18 8a6 6 0 0 0-12 0c0 7-3 7-3 9h18c0-2-3-2-3-9 M10 21h4",
  history: "M3 12a9 9 0 1 1 3 7 M3 5v7h7 M12 7v5l3 2",
  refresh: "M20 7v5h-5 M4 17v-5h5 M5 8a8 8 0 0 1 13-2l2 3 M19 16a8 8 0 0 1-13 2l-2-3",
  arrow: "M9 18l6-6-6-6",
};

const pages = {
  overview: ["대시보드", "파일럿의 사용 현황과 처리할 일을 확인하세요.", "dashboard"],
  members: ["사용자 관리", "사용자를 검색하고 계정 상태를 관리하세요.", "users"],
  tickets: ["요청함", "계정 삭제 요청과 테스터 피드백을 처리하세요.", "inbox"],
  food: ["식품 DB", "최근 24시간 동안 결과가 없었던 바코드와 검색어를 확인하세요.", "food"],
  errors: ["오류 모니터링", "최근 24시간 동안 API 응답 실패와 서버 오류를 확인하세요.", "errors"],
  notices: ["공지사항", "점검, 업데이트, 버그 수정 소식을 작성하고 공개하세요.", "bell"],
  audit: ["처리 기록", "관리 작업의 담당자와 처리 시각을 확인하세요.", "history"],
};

const navigation = document.querySelector("#navigation");
const breadcrumb = document.querySelector("#breadcrumb");
const pageHeader = document.querySelector("#page-header");
const content = document.querySelector("#content");
const notice = document.querySelector("#notice");
const editor = document.querySelector("#editor");
const scope = document.querySelector(".scope");
const countFormat = new Intl.NumberFormat("ko-KR");
const percentFormat = new Intl.NumberFormat("ko-KR", {style: "percent", maximumFractionDigits: 1});
const stampFormat = new Intl.DateTimeFormat("ko-KR", {
  timeZone: "Asia/Seoul", dateStyle: "medium", timeStyle: "short",
});

let snapshot;
let loading = false;
let loadError;
let saving = false;
let mutationVersion = 0;
let memberQuery = "";
let memberIndex = 0;
let ticketFilter = "open";
let missFilter = "all";

function node(tag, className, ...children) {
  const element = document.createElement(tag);
  if (className) element.className = className;
  element.append(...children);
  return element;
}

function icon(name) {
  const svg = document.createElementNS(svgNamespace, "svg");
  for (const [key, value] of Object.entries({
    viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", "stroke-width": "1.75",
    "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": "true",
  })) svg.setAttribute(key, value);
  const path = document.createElementNS(svgNamespace, "path");
  path.setAttribute("d", paths[name]);
  svg.append(path);
  return svg;
}

function link(hash, label, className, glyph) {
  const anchor = node("a", className, ...(glyph ? [icon(glyph), label] : [label]));
  anchor.href = "#" + hash;
  return anchor;
}

function button(label, action, className = "", glyph) {
  const element = node("button", "button " + className, ...(glyph ? [icon(glyph), label] : [label]));
  element.type = "button";
  if (action) element.addEventListener("click", action);
  return element;
}

function count(value) {
  return value == null ? "—" : countFormat.format(value);
}

function percent(part, total) {
  return total ? percentFormat.format(part / total) : "—";
}

function stamp(value) {
  const date = new Date(value);
  return value && !Number.isNaN(date.getTime()) ? stampFormat.format(date) : "—";
}

function state(message, type = "") {
  const element = node("p", "state " + type, message);
  element.setAttribute("role", type === "error" ? "alert" : "status");
  return element;
}

function setNotice(message = "", error = false) {
  notice.className = error ? "error" : "";
  notice.textContent = message;
  notice.hidden = !message;
}

function panel(title, glyph, children, options = {}) {
  const heading = node("h2", "", ...(glyph ? [icon(glyph), title] : [title]));
  return node("section", "panel " + (options.className ?? ""),
    node("div", "panel-heading", heading, ...(options.side ? [options.side] : [])),
    ...children);
}

function metrics(entries) {
  const items = entries.map(([label, value, note]) => node("div", "metric",
    node("dt", "metric-label", label),
    node("dd", "metric-value", value),
    ...(note ? [node("dd", "metric-note", note)] : [])));
  return node("dl", "metrics", ...items);
}

function chart(entries, label) {
  const lines = entries.map(({title, value, max, detail, text}) => {
    const progress = node("progress");
    progress.max = Math.max(1, max);
    progress.value = value;
    progress.setAttribute("aria-label", title);
    progress.setAttribute("aria-valuetext", detail ?? text);
    return node("div", "chart-line",
      node("div", "chart-label", node("span", "", title), node("strong", "", text)),
      progress, ...(detail ? [node("span", "subtle", detail)] : []));
  });
  const element = node("div", "chart", ...lines);
  element.setAttribute("role", "group");
  element.setAttribute("aria-label", label);
  return element;
}

function table(label, columns, rows, empty) {
  if (!rows.length) return state(empty);
  const headers = columns.map(title => {
    const th = node("th", "", title);
    th.scope = "col";
    return th;
  });
  const body = rows.map(row => node("tr", "", ...row.map(value => node("td", "", value))));
  const element = node("table", "", node("thead", "", node("tr", "", ...headers)), node("tbody", "", ...body));
  element.setAttribute("aria-label", label);
  const wrap = node("div", "table-wrap", element);
  wrap.setAttribute("role", "region");
  wrap.setAttribute("aria-label", label);
  wrap.tabIndex = 0;
  return wrap;
}

function badge(label, style = "") {
  return node("span", "badge " + style, label);
}

function accountStatus(status) {
  const [label, style] = {
    active: ["활성", "good"], suspended: ["정지", "pending"], deleted: ["삭제됨", "danger"],
  }[status] ?? [status];
  return badge(label, style);
}

function details(fields) {
  return node("dl", "details", ...fields.flatMap(([label, value]) => [
    node("dt", "", label), node("dd", "", value),
  ]));
}

function getPage() {
  const [key, part] = location.hash.slice(1).split("/");
  let id;
  try { id = part ? decodeURIComponent(part) : undefined; } catch { id = undefined; }
  return {key: Object.hasOwn(pages, key) ? key : "overview", id};
}

function renderChrome(key) {
  const [title, description] = pages[key];
  for (const anchor of navigation.querySelectorAll("a")) {
    if (anchor.hash === "#" + key) anchor.setAttribute("aria-current", "page");
    else anchor.removeAttribute("aria-current");
  }
  document.title = title + " | Gains & Guide";
  breadcrumb.textContent = "운영 콘솔 / " + title;
  scope.replaceChildren(node("span", "scope-dot"), snapshot?.demo ? "합성 데이터" : "웹 파일럿");
  if (snapshot?.actor) scope.title = "담당자 " + snapshot.actor;
  else scope.removeAttribute("title");
  const reload = button("새로고침", refresh, "", "refresh");
  reload.disabled = loading || saving;
  const actions = node("div", "actions", reload);
  if (key === "notices" && snapshot) actions.append(button("공지 작성", () => editNotice(), "primary"));
  pageHeader.replaceChildren(node("div", "", node("h1", "", title), node("p", "", description)), actions);
}

function render() {
  const {key, id} = getPage();
  renderChrome(key);
  content.setAttribute("aria-busy", String(loading));
  if (!snapshot) {
    content.replaceChildren(loadError
      ? state(loadError + " 새로고침을 눌러 다시 시도하세요.", "error")
      : state("운영 데이터를 불러오는 중입니다."));
    return;
  }
  const views = {
    overview, members: () => members(id), tickets, food, errors, notices, audit,
  };
  content.replaceChildren(views[key]());
}

async function request(path, options) {
  let response;
  try {
    response = await fetch(path, {cache: "no-store", ...options});
  } catch {
    throw new Error("서버에 연결할 수 없습니다.");
  }
  if (!response.ok) {
    const body = await response.json().catch(() => null);
    const fallback = response.status === 401 || response.status === 403
      ? "관리자 인증 또는 접근 권한을 확인하세요."
      : "서버에서 요청을 처리하지 못했습니다.";
    throw new Error(typeof body?.error === "string" && body.error ? body.error : fallback);
  }
  try {
    return await response.json();
  } catch {
    throw new Error("서버 응답을 읽을 수 없습니다.");
  }
}

async function refresh() {
  if (loading || saving) return;
  loading = true;
  loadError = undefined;
  setNotice();
  renderChrome(getPage().key);
  content.setAttribute("aria-busy", "true");
  const version = mutationVersion;
  try {
    const loaded = await request("/api/dashboard");
    if (version === mutationVersion) snapshot = loaded;
  } catch (error) {
    if (version === mutationVersion) {
      loadError = error.message;
      if (snapshot) setNotice(loadError, true);
    }
  } finally {
    loading = false;
    render();
  }
}

function overview() {
  const {today, users, activity, retention, misses, api, tickets: ticketList} = snapshot;
  const daily = activity.find(entry => entry.date === today);
  const maxDau = Math.max(1, ...activity.map(entry => entry.dau));
  const providerLines = users.providers.map(({name, count: value}) => ({
    title: name, value, max: users.total,
    text: percent(value, users.total), detail: count(value) + "명",
  }));
  const cohorts = [["D1 · 가입 다음 날", retention.d1], ["D7 · 가입 7일 뒤", retention.d7]];
  const cohortLines = cohorts.map(([title, cohort]) => ({
    title, value: cohort.returned, max: cohort.eligible, text: percent(cohort.returned, cohort.eligible),
    detail: cohort.eligible ? count(cohort.eligible) + "명 중 " + count(cohort.returned) + "명 재방문" : "집계 가능한 가입자 없음",
  }));
  const open = ticketList.filter(ticket => ticket.status === "open");
  const queue = [["계정 삭제 요청", "deletion"], ["테스터 피드백 / 문의", "feedback"]].map(([title, type]) => {
    const anchor = link("tickets/" + type, title);
    anchor.append(badge(count(open.filter(ticket => ticket.type === type).length) + "건", "pending"), icon("arrow"));
    return node("li", "", anchor);
  });
  const missCount = type => misses.filter(miss => miss.type === type).reduce((sum, miss) => sum + miss.count, 0);
  return node("div", "dashboard",
    panel("오늘 기록 활동", "errors", [
      metrics([
        ["활동 사용자 (DAU)", count(daily?.dau), "오늘 기록을 남긴 사용자"],
        ["식단 기록", count(daily?.meals)],
        ["운동 기록", count(daily?.workouts)],
        ["가입 후 미기록", percent(users.inactive, users.total), count(users.inactive) + "명"],
      ]),
    ], {className: "pulse", side: node("span", "period", today + " KST")}),
    node("div", "grid",
      panel("가입 현황", "users", [
        metrics([["전체 가입자", count(users.total)], ["오늘 신규", count(users.today)], ["이번 주 신규", count(users.week)]]),
        providerLines.length ? chart(providerLines, "로그인 방식별 가입 비율") : node("p", "subtle chart", "집계된 로그인 방식이 없습니다."),
      ], {side: link("members", "사용자 관리")}),
      panel("재방문율", "history", [
        node("p", "subtle", "집계일이 지난 가입자 중 해당 날짜에 기록을 남긴 비율"),
        chart(cohortLines, "기록 기준 재방문율"),
      ]),
    ),
    node("div", "grid",
      panel("처리 대기", "inbox", [node("ul", "queue-list", ...queue)], {side: link("tickets", "요청함 보기")}),
      panel("최근 24시간 운영 상태", "errors", [
        metrics([
          ["서버 오류", count(api.errors.length)],
          ["API 응답 실패율", percent(api.failures, api.requests)],
          ["바코드 결과 없음", count(missCount("barcode"))],
          ["검색 결과 없음", count(missCount("search"))],
        ]),
        node("div", "row-actions panel-links", link("errors", "오류 모니터링", "button small"), link("food", "식품 DB", "button small")),
      ]),
    ),
    panel("최근 7일 기록 활동", "dashboard", [
      activity.length ? chart(activity.map(({date, dau, meals, workouts}) => ({
        title: date.slice(5).replace("-", "."), value: dau, max: maxDau,
        text: "활동 " + count(dau) + "명",
        detail: "식단 " + count(meals) + "건 · 운동 " + count(workouts) + "건",
      })), "날짜별 활동 사용자와 기록 건수") : state("집계된 활동이 없습니다."),
    ]),
  );
}
function field(label, control) {
  return node("label", "field", node("span", "", label), control);
}

function select(options, current, change) {
  const control = node("select", "");
  for (const [value, label] of options) {
    const option = node("option", "", label);
    option.value = value;
    control.append(option);
  }
  control.value = current;
  control.addEventListener("change", () => change(control.value));
  return control;
}

function members(id) {
  if (id) return memberDetail(snapshot.members.find(member => member.id === id));
  const search = node("input");
  search.type = "search";
  search.value = memberQuery;
  search.placeholder = "이름 또는 ID 입력";
  const searchButton = button("검색", null, "primary");
  searchButton.type = "submit";
  const form = node("form", "toolbar", field("별칭 또는 사용자 ID", search), searchButton);
  form.addEventListener("submit", event => {
    event.preventDefault();
    memberQuery = search.value.trim();
    memberIndex = 0;
    render();
    content.querySelector("input").focus();
  });

  const normalized = memberQuery.toLocaleLowerCase("ko-KR");
  const matches = snapshot.members.filter(member =>
    member.alias.toLocaleLowerCase("ko-KR").includes(normalized) || member.id.toLowerCase().includes(normalized));
  const pageSize = 25;
  const pageCount = Math.max(1, Math.ceil(matches.length / pageSize));
  memberIndex = Math.min(pageCount - 1, memberIndex);
  const rows = matches.slice(memberIndex * pageSize, (memberIndex + 1) * pageSize).map(member => [
    member.alias, member.provider, stamp(member.joinedAt), stamp(member.lastSeenAt), accountStatus(member.status),
    link("members/" + encodeURIComponent(member.id), "상세 보기", "button small"),
  ]);
  const previous = button("이전", () => { memberIndex--; render(); content.querySelector(".pager").focus(); }, "small");
  const next = button("다음", () => { memberIndex++; render(); content.querySelector(".pager").focus(); }, "small");
  previous.disabled = memberIndex === 0;
  next.disabled = memberIndex + 1 >= pageCount;
  const pager = node("div", "pager", previous, node("span", "subtle", (memberIndex + 1) + " / " + pageCount), next);
  pager.tabIndex = -1;
  return panel("사용자 목록", "users", [
    form, table("사용자 목록", ["별칭", "로그인", "가입일", "마지막 접속", "상태", "관리"], rows,
      memberQuery ? "검색 조건에 맞는 사용자가 없습니다." : "등록된 사용자가 없습니다."),
    ...(pageCount > 1 ? [pager] : []),
  ], {side: node("span", "subtle", count(matches.length) + "명")});
}

function memberDetail(member) {
  const back = link("members", "사용자 목록으로", "button small");
  if (!member) return panel("사용자 상세", "users", [state("사용자를 찾을 수 없습니다.")], {side: back});
  const actions = node("div", "row-actions panel-links");
  if (member.status !== "deleted") {
    const suspended = member.status === "suspended";
    actions.append(
      button(suspended ? "정지 해제" : "계정 정지", () => confirmAccount(member, suspended ? "restore" : "suspend")),
      button("계정 삭제", () => confirmAccount(member, "delete"), "danger"),
    );
  }
  return panel("사용자 상세", "users", [
    details([
      ["별칭", member.alias], ["사용자 ID", member.id], ["로그인 방식", member.provider],
      ["가입일", stamp(member.joinedAt)], ["마지막 접속", stamp(member.lastSeenAt)],
      ["식단 기록", count(member.meals) + "건"], ["운동 기록", count(member.workouts) + "건"],
      ["계정 상태", accountStatus(member.status)],
    ]),
    actions,
  ], {side: back});
}

function tickets() {
  const {id} = getPage();
  const type = id === "deletion" || id === "feedback" ? id : "";
  const form = node("div", "toolbar",
    field("요청 유형", select([["all", "전체"], ["deletion", "계정 삭제 요청"], ["feedback", "테스터 피드백 / 문의"]],
      type || "all", value => {
        location.hash = value === "all" ? "tickets" : "tickets/" + value;
      })),
    field("처리 상태", select([["open", "처리 대기"], ["resolved", "처리 완료"], ["all", "전체"]],
      ticketFilter, value => {
        ticketFilter = value;
        render();
        content.querySelectorAll("select")[1].focus();
      })),
  );
  const list = snapshot.tickets.filter(ticket =>
    (!type || ticket.type === type) && (ticketFilter === "all" || ticket.status === ticketFilter));
  const byId = new Map(snapshot.members.map(member => [member.id, member]));
  const rows = list.map(ticket => {
    const member = byId.get(ticket.memberId);
    const pending = ticket.status === "open";
    const actions = node("div", "row-actions");
    if (member) actions.append(link("members/" + encodeURIComponent(member.id), "상세 보기", "button small"));
    if (pending && ticket.type === "feedback") actions.append(button("처리 완료", () => confirmTicket(ticket), "small"));
    if (pending && ticket.type === "deletion" && member?.status && member.status !== "deleted") {
      actions.append(button("계정 삭제", () => confirmAccount(member, "delete"), "small"));
    }
    return [
      ticket.type === "deletion" ? "계정 삭제" : "피드백 / 문의",
      member?.alias ?? ticket.memberId,
      ticket.message || "—", stamp(ticket.createdAt),
      pending ? badge("대기", "pending") : badge("완료", "good"),
      actions,
    ];
  });
  return panel("요청 목록", "inbox", [
    form, table("요청 목록", ["유형", "요청자", "내용", "접수", "상태", "관리"], rows, "조건에 맞는 요청이 없습니다."),
  ], {side: node("span", "subtle", count(rows.length) + "건")});
}

function food() {
  const totals = {barcode: 0, search: 0};
  for (const item of snapshot.misses) totals[item.type] += item.count;
  const filter = node("div", "toolbar",
    field("조회 유형", select([["all", "전체"], ["barcode", "바코드"], ["search", "검색어"]], missFilter, value => {
      missFilter = value;
      render();
      content.querySelector("select").focus();
    })));
  const rows = snapshot.misses.filter(item => missFilter === "all" || item.type === missFilter)
    .sort((left, right) => right.count - left.count)
    .map(item => [item.type === "barcode" ? "바코드" : "검색어", item.query || "—", count(item.count)]);
  return node("div", "page-stack",
    panel("결과 없음 합계", "food", [
      metrics([["바코드", count(totals.barcode)], ["검색어", count(totals.search)]]),
    ]),
    panel("미검색 항목", "food", [
      filter, table("결과 없음 목록", ["유형", "바코드 또는 검색어", "횟수"], rows, "조건에 맞는 항목이 없습니다."),
    ]),
  );
}

function errors() {
  const {api} = snapshot;
  return node("div", "page-stack",
    panel("API 응답", "errors", [
      metrics([
        ["전체 응답", count(api.requests)], ["실패 응답", count(api.failures)],
        ["실패율", percent(api.failures, api.requests)], ["서버 오류", count(api.errors.length)],
      ]),
    ]),
    panel("서버 오류 목록", "history", [
      table("서버 오류 목록", ["발생 시각 (KST)", "경로", "HTTP 상태"],
        api.errors.map(error => [stamp(error.at), error.endpoint, badge(count(error.status), "danger")]),
        "최근 24시간 동안 기록된 서버 오류가 없습니다."),
    ]),
  );
}

function notices() {
  const rows = snapshot.notices.map(entry => [
    entry.title, entry.published ? badge("공개", "good") : badge("비공개"),
    stamp(entry.updatedAt),
    node("div", "row-actions", button("보기", () => viewNotice(entry), "small"), button("수정", () => editNotice(entry), "small")),
  ]);
  return panel("공지 목록", "bell", [
    table("공지 목록", ["제목", "상태", "수정 시각 (KST)", "관리"], rows, "작성된 공지가 없습니다. 공지 작성에서 추가하세요."),
  ]);
}

function audit() {
  const actionNames = {
    suspend: "계정 정지", restore: "정지 해제", delete: "계정 삭제", resolve: "문의 처리", notice: "공지 저장",
  };
  return panel("관리 작업 내역", "history", [
    table("관리 작업 내역", ["시각 (KST)", "담당자", "작업", "대상"],
      snapshot.audit.map(entry => [stamp(entry.at), entry.actor, actionNames[entry.action] ?? entry.action, entry.target]),
      "기록된 관리 작업이 없습니다."),
  ]);
}

function openEditor(title, ...children) {
  const heading = node("h2", "", title);
  heading.id = "editor-title";
  editor.replaceChildren(heading, ...children);
  if (!editor.open) editor.showModal();
  editor.querySelector("[autofocus]")?.focus();
}

function mutationForm(title, description, label, buildAction, options = {}) {
  const form = node("form", "");
  const errorMessage = state("", "error");
  errorMessage.hidden = true;
  const cancel = button("취소", () => editor.close());
  cancel.autofocus = !options.fields?.length;
  const submit = button(label, null, options.danger ? "danger" : "primary");
  submit.type = "submit";
  form.append(...(description ? [node("p", "subtle", description)] : []), ...(options.fields ?? []),
    errorMessage, node("div", "actions", cancel, submit));
  form.addEventListener("submit", async event => {
    event.preventDefault();
    if (saving) return;
    const action = buildAction();
    if (!action) return;
    saving = true;
    mutationVersion++;
    submit.disabled = true;
    cancel.disabled = true;
    errorMessage.hidden = true;
    try {
      snapshot = await request("/api/actions", {
        method: "POST", headers: {"Content-Type": "application/json"}, body: JSON.stringify(action),
      });
      editor.close();
      setNotice(options.success ?? (label + " 처리했습니다."));
      render();
      if (!document.activeElement?.closest("main")) document.querySelector("main").focus();
    } catch (error) {
      errorMessage.textContent = error.message;
      errorMessage.hidden = false;
    } finally {
      saving = false;
      submit.disabled = false;
      cancel.disabled = false;
      renderChrome(getPage().key);
    }
  });
  openEditor(title, form);
}

function confirmAccount(member, kind) {
  const [label, consequence, success] = {
    suspend: ["계정 정지", "이 사용자의 계정을 정지할까요?", "계정을 정지했습니다."],
    restore: ["정지 해제", "이 사용자의 계정 정지를 해제할까요?", "계정 정지를 해제했습니다."],
    delete: ["계정 삭제", "이 사용자의 계정 삭제를 처리합니다. 실행한 뒤에는 되돌릴 수 없습니다.", "계정 삭제를 처리했습니다."],
  }[kind];
  const confirmation = node("input", "");
  confirmation.type = "checkbox";
  confirmation.required = true;
  mutationForm(label, member.alias + " (" + member.id + ") · " + consequence, label,
    () => ({kind, id: member.id}), {
      fields: kind === "delete" ? [field("계정 삭제를 확인했습니다", confirmation)] : [],
      danger: kind === "delete",
      success,
    });
}

function confirmTicket(ticket) {
  mutationForm("문의 처리", "이 문의를 처리 완료로 표시할까요?", "처리 완료",
    () => ({kind: "resolve", id: ticket.id}), {success: "문의를 처리 완료로 표시했습니다."});
}

function viewNotice(entry) {
  const close = button("닫기", () => editor.close());
  close.autofocus = true;
  openEditor(entry.title, node("div", "dialog-body",
    details([
      ["공개 상태", entry.published ? "공개" : "비공개"],
      ["수정 시각", stamp(entry.updatedAt)], ["본문", entry.body],
    ]),
    node("div", "actions", close)));
}

function editNotice(entry) {
  const title = node("input", "");
  title.required = true;
  title.maxLength = 100;
  title.value = entry?.title ?? "";
  title.autofocus = true;
  const body = node("textarea", "");
  body.required = true;
  body.maxLength = 3000;
  body.rows = 7;
  body.value = entry?.body ?? "";
  const published = node("input", "");
  published.type = "checkbox";
  published.checked = entry?.published ?? false;
  for (const control of [title, body]) {
    control.addEventListener("input", () => control.setCustomValidity(""));
  }
  mutationForm(entry ? "공지 수정" : "공지 작성", "", "공지 저장", () => {
    for (const control of [title, body]) {
      if (!control.value.trim()) {
        control.setCustomValidity("공백 외에 내용을 입력하세요.");
        control.reportValidity();
        return;
      }
    }
    return {kind: "notice", id: entry?.id, title: title.value.trim(), body: body.value.trim(), published: published.checked};
  }, {
    fields: [field("제목", title), field("본문", body), field("공개", published)],
    success: "공지를 저장했습니다.",
  });
}

for (const [key, [title, , glyph]] of Object.entries(pages)) {
  navigation.append(link(key, title, "nav-link", glyph));
}
window.addEventListener("hashchange", () => {
  if (editor.open && !saving) editor.close();
  setNotice();
  render();
  document.querySelector("main").focus();
});
document.querySelector(".skip").addEventListener("click", event => {
  event.preventDefault();
  document.querySelector("main").focus();
});
editor.addEventListener("cancel", event => {
  if (saving) event.preventDefault();
});
render();
refresh();
