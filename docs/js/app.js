// 핏코치 웹앱 — 화면과 조작.
import * as C from "./core.js";
import { loadLibrary, exercise, cardioById, quoteOfDay, stretchRoutine, stretchNote } from "./content.js";
import {
  store, loadProfile, saveProfile, allSessions, getSession, saveSession,
  countsAsWorkout, doneSetCount, totalSetCount, isStarted, isAllDone,
  exportAll, importAll, importFromAppSync,
} from "./store.js";

const main = document.getElementById("main");
const nav = document.getElementById("nav");
const toastEl = document.getElementById("toast");

const state = {
  lib: null,
  profile: null,
  sessions: [],
  today: C.dayKey(),
  tab: location.hash.replace("#", "") || "home",
  rest: null, // {endsAt, label}
};

// MARK: - 공통

function toast(msg) {
  toastEl.textContent = msg;
  toastEl.hidden = false;
  clearTimeout(toast.t);
  toast.t = setTimeout(() => (toastEl.hidden = true), 2600);
}

const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const num = (v, d = 1) => (v == null ? "" : Number(v).toFixed(d).replace(/\.0+$/, ""));

function options() {
  return {
    equipment: state.profile.equipment,
    excludedPainTags: state.profile.painTags,
    version: C.GENERATOR_VERSION,
  };
}

function routine() {
  return new C.Routine(state.lib);
}

/** 실제로 한 날들 (분할 순서 계산용) */
function history() {
  return state.sessions.filter(countsAsWorkout).map((s) => ({ day: s.dayKey, split: s.split }));
}

function assignmentFor(day, ignoreRest = false) {
  return C.assignment(day, ignoreRest ? [] : state.profile.restWeekdays, history());
}

async function reloadSessions() {
  state.sessions = await allSessions();
}

// MARK: - 세션 만들기·고치기

function buildSession(day, split, rotationIndex, mode, short) {
  const plan = routine().plan(split, rotationIndex, options(), mode, short);
  return {
    dayKey: day,
    split,
    rotationIndex,
    mode,
    isShort: short,
    cardioId: plan.cardioId,
    cardioDone: false,
    completedAt: null,
    dayStatus: "none",
    stretchDone: false,
    userEdited: false,
    exercises: plan.exercises.map((p) => ({
      exerciseId: p.exerciseId,
      slotId: p.slotId,
      order: p.order,
      perSide: p.perSide,
      isFallback: p.isFallback,
      swapOffset: 0,
      repsMin: p.repsMin,
      repsMax: p.repsMax,
      restSec: p.restSec,
      targetRIR: p.targetRIR,
      warmupSets: p.warmupSets,
      sets: Array.from({ length: p.sets }, (_, i) => ({
        index: i,
        weightKg: startingWeight(p.exerciseId, day),
        reps: null,
        isDone: false,
        doneAt: null,
      })),
    })),
  };
}

async function ensureSession(day, ignoreRest = false) {
  const existing = await getSession(day);
  if (existing) return existing;
  const a = assignmentFor(day, ignoreRest);
  if (a.kind !== "train") return null;
  const s = buildSession(day, a.split, a.rotationIndex, "gym", false);
  await saveSession(s);
  await reloadSessions();
  return s;
}

/** 시작 전인 오늘 루틴의 분할이 기록과 어긋났으면 바로잡는다 */
async function refreshIfStale(s) {
  if (isStarted(s) || s.dayStatus !== "none") return s;
  const a = assignmentFor(s.dayKey, true);
  if (a.kind !== "train" || (a.split === s.split && a.rotationIndex === s.rotationIndex)) return s;
  const fresh = buildSession(s.dayKey, a.split, a.rotationIndex, s.mode, s.isShort);
  fresh.exercises.push(...s.exercises.filter((e) => e.slotId === "extra"));
  await saveSession(fresh);
  await reloadSessions();
  return fresh;
}

/** 지난 기록에서 오늘 시작 무게 */
function startingWeight(exerciseId, beforeDay) {
  const log = lastLog(exerciseId, beforeDay);
  if (!log) return null;
  const a = C.advise(log.sets, log.repsMax, exercise(state.lib, exerciseId)?.loadIncrementKg);
  const suggested = C.suggestedWeight(a);
  if (suggested != null) return suggested;
  const used = log.sets.filter((s) => s.isDone && s.weightKg != null).map((s) => s.weightKg);
  return used.length ? Math.max(...used) : null;
}

function lastLog(exerciseId, beforeDay) {
  const hits = [];
  for (const s of state.sessions) {
    if (s.dayKey >= beforeDay) continue;
    for (const e of s.exercises) {
      if (e.exerciseId === exerciseId && e.sets.some((x) => x.isDone)) hits.push({ day: s.dayKey, ...e });
    }
  }
  hits.sort((a, b) => (a.day < b.day ? -1 : 1));
  return hits[hits.length - 1] ?? null;
}

async function mutate(s, fn) {
  fn(s);
  s.userEdited = true;
  s.completedAt = isAllDone(s) ? s.completedAt ?? new Date().toISOString() : null;
  await saveSession(s);
  await reloadSessions();
  render();
}

// MARK: - 주간 집계

function weekSessions(startKey) {
  const end = C.addDays(startKey, 6);
  return state.sessions.filter((s) => s.dayKey >= startKey && s.dayKey <= end);
}

function weeklyDoneItems(startKey) {
  return weekSessions(startKey).flatMap((s) =>
    s.exercises.map((e) => ({
      primaryMuscles: exercise(state.lib, e.exerciseId)?.primaryMuscles ?? [],
      doneSets: e.sets.filter((x) => x.isDone).length,
    }))
  );
}

function weekProgress() {
  const start = C.weekStart(state.today);
  const done = C.weeklySets(weeklyDoneItems(start));
  return { start, rows: C.setProgress(done, state.profile.weeklySetTarget) };
}

// MARK: - 화면: 홈

function viewHome() {
  const hour = new Date().getHours();
  const hello = hour < 12 ? "좋은 아침이에요!" : hour < 18 ? "좋은 오후예요!" : "좋은 저녁이에요!";
  const q = quoteOfDay(state.lib, state.today);
  const wp = weekProgress();
  const total = wp.rows.reduce((a, r) => a + r.target, 0);
  const got = wp.rows.reduce((a, r) => a + Math.min(r.done, r.target), 0);
  const pct = total ? Math.round((got / total) * 100) : 0;
  const streak = streakDays();
  const a = assignmentFor(state.today);
  const todayText = a.kind === "rest" ? "오늘은 휴식일" : `${C.SPLIT_NAME_KO[a.split]} · ${a.rotationIndex + 1}회차`;

  return `
  <div class="wrap">
    <div class="hero">
      <h2>${hello}</h2>
      <p>${C.formatDateKo(state.today)} · 오늘도 한 걸음씩</p>
    </div>

    <section class="card">
      <h3><i class="ico">🎯</i>이번 주 세트 목표</h3>
      <div class="row between" style="margin-bottom:10px">
        <b style="font-size:20px">${pct}% 달성</b>
        <span class="small muted">월요일에 새로 시작</span>
      </div>
      ${wp.rows
        .map(
          (r) => `
        <div style="margin-bottom:9px">
          <div class="row between small"><span>${r.nameKo}</span>
            <span style="color:${r.done >= r.target ? "var(--green)" : "var(--muted)"}">${r.done}/${r.target}세트</span></div>
          <div class="bar ${r.done >= r.target ? "done" : ""}"><i style="width:${Math.round(r.ratio * 100)}%"></i></div>
        </div>`
        )
        .join("")}
      <details><summary>이 목표의 근거</summary>
        <p>${esc(C.WEEKLY_SETS_NOTE)}</p>
        <p class="small">${esc(C.WEEKLY_SETS_SOURCE)}</p>
      </details>
    </section>

    <section class="card">
      <h3><i class="ico">🏋️</i>오늘 운동</h3>
      <div class="row between">
        <div><b style="font-size:18px">${todayText}</b></div>
        <button class="btn primary" data-go="workout">오늘 운동 보기</button>
      </div>
    </section>

    <section class="card">
      <h3><i class="ico">🔥</i>꾸준함</h3>
      <div class="row">
        <div class="stat"><b>${streak}일</b><span>연속 운동</span></div>
        <div class="stat"><b>${weekSessions(wp.start).filter(countsAsWorkout).length}회</b><span>이번 주 운동</span></div>
        <div class="stat"><b>${state.sessions.filter(countsAsWorkout).length}회</b><span>총 운동</span></div>
      </div>
    </section>

    ${q ? `<section class="card"><h3><i class="ico">❝</i>오늘의 명언</h3>
      <p style="margin:0 0 6px"><b>${esc(q.textKo)}</b></p>
      <p class="small muted" style="margin:0">— ${esc(q.author ?? "작자 미상")}${q.sourceName ? ` · ${esc(q.sourceName)}` : ""}</p>
    </section>` : ""}
  </div>`;
}

function streakDays() {
  const done = new Set(state.sessions.filter(countsAsWorkout).map((s) => s.dayKey));
  let n = 0;
  let d = state.today;
  // 오늘 아직 안 했으면 어제부터 센다. 휴식일은 끊지 않는다.
  if (!done.has(d)) d = C.addDays(d, -1);
  for (let i = 0; i < 400; i++) {
    if (done.has(d)) n++;
    else if (!state.profile.restWeekdays.includes(C.weekday(d))) break;
    d = C.addDays(d, -1);
  }
  return n;
}

// MARK: - 화면: 오늘 운동

async function viewWorkout() {
  let s = await getSession(state.today);
  if (s) s = await refreshIfStale(s);
  const a = assignmentFor(state.today);

  if (!s && a.kind === "rest") {
    return `
    <div class="wrap">
      <h2 class="title">오늘 운동</h2>
      <section class="card" style="text-align:center">
        <p style="font-size:34px;margin:6px 0">🛏️</p>
        <h3 style="display:block;margin:0 0 6px">오늘은 휴식일</h3>
        <p class="muted small">근육은 쉬는 동안 회복합니다. 가벼운 걷기와 스트레칭만 하세요.</p>
        <div class="row wrapped" style="justify-content:center;margin-top:12px">
          <button class="btn" data-act="train-anyway">그래도 오늘 운동하기</button>
          <button class="btn ghost" data-act="add-extra">오늘 한 운동 기록하기</button>
        </div>
      </section>
    </div>`;
  }
  if (!s) {
    s = await ensureSession(state.today);
    if (!s) return `<div class="wrap"><section class="card">오늘 루틴을 만들 수 없습니다.</section></div>`;
  }

  const done = doneSetCount(s) + (s.cardioDone ? 1 : 0);
  const total = totalSetCount(s) + (s.cardioId ? 1 : 0);
  const mins = Math.round(routine().estimateSeconds(s.exercises, s.mode) / 60);
  const cardio = s.cardioId ? cardioById(state.lib, s.cardioId) : null;
  const locked = isStarted(s);
  const stretches = stretchRoutine(state.lib, s.split, state.profile.painTags);

  return `
  <div class="wrap wide">
    <div class="hero">
      <div class="row wrapped" style="gap:8px">
        <h2 style="margin:0">${C.SPLIT_NAME_KO[s.split]}</h2>
        ${s.mode === "home" ? `<span class="pill">맨몸운동</span>` : ""}
        ${s.isShort ? `<span class="pill">짧은 버전</span>` : ""}
      </div>
      <p>${s.rotationIndex + 1}회차 · 근력 약 ${mins}분${cardio ? " + 유산소" : ""} · ${done}/${total} 체크</p>
      <div class="bar" style="margin-top:10px;background:rgba(255,255,255,.35)"><i style="width:${total ? (done / total) * 100 : 0}%;background:#fff"></i></div>
    </div>

    <section class="card">
      <h3><i class="ico">🔄</i>오늘 상황에 맞추기</h3>
      <div class="row wrapped">
        ${s.mode === "gym"
          ? `<button class="btn" data-act="mode-home" ${locked ? "disabled" : ""}>맨몸운동으로 대체</button>`
          : `<button class="btn" data-act="mode-gym" ${locked ? "disabled" : ""}>헬스장 루틴으로 되돌리기</button>`}
        ${s.isShort
          ? `<button class="btn" data-act="full" ${locked ? "disabled" : ""}>전체 버전으로</button>`
          : `<button class="btn" data-act="short" ${locked ? "disabled" : ""}>짧은 버전</button>`}
        <button class="btn ghost" data-act="add-extra">+ 오늘 한 운동 추가</button>
      </div>
      <p class="small muted" style="margin:10px 0 0">
        ${locked ? "세트를 체크한 뒤에는 루틴 종류를 바꿀 수 없어요 (오늘 기록을 지키기 위해)." : "오늘 하루만 바뀌고, 내일부터는 원래 순서대로 이어집니다."}
      </p>
      ${s.mode === "home" && s.split === "pull"
        ? `<p class="small muted">집에 철봉·밴드가 없어 등을 '당기는' 저항 운동을 할 수 없어, 오늘은 등·어깨 안정화와 코어 운동으로 대신합니다.</p>`
        : ""}
    </section>

    <div class="grid2">
      ${[...s.exercises].sort((a, b) => a.order - b.order).map((e, i) => exerciseCard(e, i, s)).join("")}
    </div>

    ${cardio ? cardioCard(cardio, s) : ""}

    ${stretches.length ? `
    <section class="card">
      <h3><i class="ico">🧘</i>마무리 스트레칭</h3>
      <p class="small muted" style="margin:-4px 0 10px">${esc(stretchNote(state.lib, s.split))}</p>
      ${stretches.map((st) => `
        <div class="row between" style="margin-bottom:7px">
          <div>
            <b style="font-size:15px">${esc(st.nameKo)}</b>
            <div class="small muted">${esc(st.targetKo)} · ${st.holdSecondsMin}–${st.holdSecondsMax}초 × ${st.repsMin}–${st.repsMax}회${st.perSide ? " (한쪽씩)" : ""}</div>
          </div>
          <button class="btn ghost small" data-stretch="${esc(st.id)}">보기</button>
        </div>`).join("")}
      <button class="btn ${s.stretchDone ? "on" : ""} block" data-act="stretch" style="margin-top:8px">
        ${s.stretchDone ? "오늘 스트레칭 완료 ✓" : "오늘 스트레칭 완료로 표시"}
      </button>
      <details style="margin-top:8px"><summary>왜 하나요?</summary><p>${esc(state.lib.stretching.guideKo)}</p></details>
    </section>` : ""}

    <section class="card">
      <h3><i class="ico">📝</i>오늘 기록</h3>
      <div class="row wrapped">
        <button class="btn ${s.dayStatus === "didWorkout" ? "on" : ""}" data-act="did">운동함 (기록 생략)</button>
        <button class="btn ${s.dayStatus === "rested" ? "warn" : ""}" data-act="rested">쉬었음</button>
      </div>
      <p class="small muted" style="margin:10px 0 0">세트를 체크하지 못한 날에 눌러 두면, 운동한 날과 쉰 날이 구분돼 주간 집계가 정확해집니다.</p>
    </section>

    ${state.rest ? restBar() : ""}
  </div>`;
}

function exerciseCard(e, idx, s) {
  const ex = exercise(state.lib, e.exerciseId);
  if (!ex) return "";
  const guide = C.effortGuide(ex, e.targetRIR);
  const amount = guide.kind === "holdUntilForm"
    ? `${ex.hold.minSeconds}–${ex.hold.maxSeconds}초`
    : guide.kind === "toFailure" ? "가능한 만큼" : `${e.repsMin}–${e.repsMax}회`;
  const tail = guide.kind === "leaveReps" ? ` · 마지막에 ${guide.reps}회 여유`
    : guide.kind === "toFailure" ? " · 자세가 무너지기 직전까지" : "";
  const isHold = !!ex.hold;
  const bodyweight = ex.equipment.every((q) => q === "bodyweight");
  const advice = adviceText(e, ex);
  const canSwap = !e.sets.some((x) => x.isDone) && routine().candidates(s.split, e.slotId, options(), s.mode).length > 1;

  return `
  <section class="card">
    <div class="row between">
      <h4>${esc(ex.nameKo)}</h4>
      <div class="row" style="gap:6px">
        ${canSwap ? `<button class="btn ghost small" data-swap="${idx}" title="같은 부위의 다른 운동으로 교체">교체</button>` : ""}
        ${e.slotId === "extra" && !e.sets.some((x) => x.isDone) ? `<button class="btn ghost small" data-del="${idx}">지우기</button>` : ""}
        <button class="btn ghost small" data-detail="${esc(ex.id)}">자세히</button>
      </div>
    </div>
    <div class="small muted">${e.sets.length}세트 × ${amount}${e.perSide ? " (한쪽씩)" : ""} · 휴식 ${e.restSec}초${tail}${e.slotId === "extra" ? " · 직접 추가" : ""}${e.isFallback ? " · 장비 대체" : ""}</div>
    ${e.warmupSets ? `<div class="small muted">먼저 가벼운 무게로 워밍업 ${e.warmupSets}세트</div>` : ""}
    ${advice ? `<div class="small" style="background:var(--tint);border-radius:12px;padding:9px 12px;margin-top:9px">${advice}</div>` : ""}
    <div class="sets">
      ${e.sets.map((set, si) => `
        <div class="set">
          <span class="small muted">${si + 1}세트</span>
          ${bodyweight ? `<span class="bw">맨몸</span>`
            : `<input type="number" inputmode="decimal" step="0.5" placeholder="무게" value="${set.weightKg ?? ""}" data-w="${idx}.${si}">`}
          <input type="number" inputmode="numeric" placeholder="${isHold ? "초" : "횟수"}" value="${set.reps ?? ""}" data-r="${idx}.${si}">
          <button class="check ${set.isDone ? "on" : ""}" data-set="${idx}.${si}" aria-label="${set.isDone ? "완료 취소" : "세트 완료"}">✓</button>
        </div>`).join("")}
    </div>
  </section>`;
}

function adviceText(e, ex) {
  const log = lastLog(e.exerciseId, e.dayKey ?? state.today);
  const guide = C.effortGuide(ex, e.targetRIR);
  if (!log) {
    if (guide.kind === "toFailure") return "<b>첫 기록 · 더 못 할 때까지</b><br>무게를 올릴 수 없는 운동이라 횟수를 정해 두지 않습니다. 자세가 무너지기 직전까지 하고 그 횟수를 적으세요.";
    if (guide.kind === "holdUntilForm") return "<b>첫 기록</b><br>자세가 무너지기 시작하면 멈추고 버틴 시간을 적으세요.";
    return `<b>첫 기록</b><br>마지막 세트에 ${guide.reps}회 정도 여유가 남는 무게로 시작하세요.`;
  }
  const a = C.advise(log.sets, e.repsMax, ex.loadIncrementKg);
  if (a.kind === "increase") return `<b>오늘 ${num(a.toKg)}kg 도전 · +${num(a.toKg - a.fromKg)}kg</b><br>지난번 ${num(a.fromKg)}kg로 모든 세트를 채웠어요.`;
  if (a.kind === "rangeCompleted") {
    return guide.kind === "toFailure"
      ? `<b>지난번 ${a.reps}회 · 오늘은 한 개라도 더</b><br>무게를 올릴 수 없으니 횟수로 늘립니다.`
      : `<b>지난번 모든 세트 ${a.reps}회 달성</b><br>같은 반복 수를 자세가 무너지지 않게 유지하세요.`;
  }
  if (a.kind === "addReps") {
    const head = a.weightKg ? `${num(a.weightKg)}kg 유지` : "같은 방법으로";
    return `<b>${head} · 모든 세트 ${a.targetReps}회 목표</b><br>지난번 가장 적게 한 세트 ${a.lowestReps}회.`;
  }
  return "";
}

function cardioCard(c, s) {
  return `
  <section class="card">
    <h3><i class="ico">🏃</i>유산소 · ${Math.round(C.totalSeconds(c) / 60)}분 — ${esc(c.nameKo)}</h3>
    ${c.steps.map((st) => `<div class="row between small"><span>${esc(st.labelKo)}</span>
      <span class="muted">${st.seconds >= 60 ? `${Math.floor(st.seconds / 60)}분${st.seconds % 60 ? ` ${st.seconds % 60}초` : ""}` : `${st.seconds}초`}${st.repeats > 1 ? ` × ${st.repeats}` : ""} · ${esc(st.intensityKo ?? "")}</span></div>`).join("")}
    <button class="btn ${s.cardioDone ? "on" : ""} block" data-act="cardio" style="margin-top:10px">
      ${s.cardioDone ? "유산소 완료 ✓" : "유산소 완료로 표시"}
    </button>
    <details style="margin-top:8px"><summary>하는 방법 · 강도 · 근거</summary>
      ${(c.howToKo ?? []).map((h) => `<p>${esc(h)}</p>`).join("")}
      ${c.intensityGuideKo ? `<p>${esc(c.intensityGuideKo)}</p>` : ""}
      ${(c.cautionKo ?? []).map((h) => `<p>⚠️ ${esc(h)}</p>`).join("")}
      ${(c.sources ?? []).map((s2) => `<p class="small">${esc(s2.name)}</p>`).join("")}
    </details>
  </section>`;
}

function restBar() {
  const left = Math.max(0, Math.round((state.rest.endsAt - Date.now()) / 1000));
  return `<div class="rest">
    <b>${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}</b>
    <div style="flex:1"><div class="small muted">휴식 · ${esc(state.rest.label)}</div></div>
    <button class="btn ghost" data-act="rest-stop">끄기</button>
  </div>`;
}

// MARK: - 화면: 기록

function viewHistory() {
  const rows = [...state.sessions].reverse();
  if (!rows.length) return `<div class="wrap"><h2 class="title">기록</h2><section class="card muted">아직 운동 기록이 없습니다.</section></div>`;
  return `
  <div class="wrap">
    <h2 class="title">기록</h2>
    <section class="card">
      ${rows.map((s) => {
        const done = doneSetCount(s);
        const total = totalSetCount(s);
        const marks = [
          s.completedAt ? `<span class="pill green">완료</span>` : "",
          s.dayStatus === "didWorkout" ? `<span class="pill green">운동함</span>` : "",
          s.dayStatus === "rested" ? `<span class="pill orange">쉬었음</span>` : "",
          s.mode === "home" ? `<span class="pill">맨몸</span>` : "",
          s.isShort ? `<span class="pill">짧은 버전</span>` : "",
          s.stretchDone ? `<span class="pill">스트레칭</span>` : "",
        ].join(" ");
        return `<div class="row between" style="padding:9px 0;border-bottom:1px solid #eef2f9">
          <div><b>${C.formatDateKo(s.dayKey)}</b>
            <div class="small muted">${C.SPLIT_SHORT_KO[s.split]} · ${s.rotationIndex + 1}회차 · 세트 ${done}/${total}</div></div>
          <div class="row wrapped" style="gap:4px;justify-content:flex-end">${marks}</div>
        </div>`;
      }).join("")}
    </section>
  </div>`;
}

// MARK: - 화면: 설정

function viewSettings() {
  const p = state.profile;
  const days = ["일", "월", "화", "수", "목", "금", "토"];
  return `
  <div class="wrap">
    <h2 class="title">설정</h2>

    <section class="card">
      <h3><i class="ico">🎯</i>주간 세트 목표</h3>
      <div class="row">
        <input class="search" style="margin:0;max-width:120px" type="number" min="6" max="30" value="${p.weeklySetTarget}" data-set-target>
        <span class="small muted">근육군당 주간 세트 (권장 12–20)</span>
      </div>
    </section>

    <section class="card">
      <h3><i class="ico">🛌</i>쉬는 요일</h3>
      <div class="row wrapped">
        ${days.map((d, i) => `<button class="btn ${p.restWeekdays.includes(i + 1) ? "on" : ""}" data-rest-day="${i + 1}">${d}</button>`).join("")}
      </div>
    </section>

    <section class="card">
      <h3><i class="ico">🤕</i>불편한 부위</h3>
      <div class="row wrapped">
        ${[["shoulder", "어깨"], ["elbow", "팔꿈치"], ["wrist", "손목"], ["neck", "목"], ["lower_back", "허리"], ["hip", "고관절"], ["knee", "무릎"], ["ankle", "발목"]]
          .map(([tag, ko]) => `<button class="btn ${p.painTags.includes(tag) ? "on" : ""}" data-pain="${tag}">${ko}</button>`).join("")}
      </div>
      <p class="small muted" style="margin:10px 0 0">체크한 부위에 부담이 가는 운동을 빼고 추천합니다. 통증이 계속되면 운동을 멈추고 전문가와 상담하세요.</p>
    </section>

    <section class="card">
      <h3><i class="ico">💾</i>기록 지키기</h3>
      <p class="small muted" style="margin:-4px 0 10px">기록은 이 브라우저 안에 저장됩니다. 홈 화면에 추가해 두면 Safari가 데이터를 지우지 않습니다(WebKit 공식). 기기를 바꾸거나 고장에 대비해 가끔 파일로 내보내세요.</p>
      <div class="row wrapped">
        <button class="btn" data-act="export">기록 내보내기</button>
        <button class="btn" data-act="import">기록 가져오기</button>
        <button class="btn" data-act="import-app">맥·아이패드 앱에서 가져오기</button>
      </div>
      <input type="file" accept="application/json,.json" hidden data-file>
    </section>

    <section class="card">
      <h3><i class="ico">📲</i>홈 화면에 추가</h3>
      <p class="small muted" style="margin:0">사파리에서 공유 → <b>홈 화면에 추가</b>를 누르면 앱처럼 열리고, 기록도 안전하게 보관됩니다. 설치 기한이 없어 다시 깔 필요가 없습니다.</p>
    </section>
  </div>`;
}

// MARK: - 상세 보기

function showExerciseDetail(id) {
  const e = exercise(state.lib, id);
  if (!e) return;
  const guide = C.effortGuide(e, 2);
  openSheet(`
    <h3>${esc(e.nameKo)}</h3>
    <p class="small muted">${esc(e.primaryMuscles.map((m) => m.ko).join(" · "))}${e.secondaryMuscles?.length ? ` · (보조) ${esc(e.secondaryMuscles.map((m) => m.ko).join(" · "))}` : ""}</p>
    <p class="small"><b>어디에 느껴야 하나</b><br>${esc(e.feelItKo)}</p>
    <p class="small"><b>어디까지</b><br>${esc(guide.detail)}</p>
    ${e.setupKo?.length ? `<p class="small"><b>준비</b></p><ol class="steps">${e.setupKo.map((x) => `<li>${esc(x)}</li>`).join("")}</ol>` : ""}
    <p class="small"><b>하는 법</b></p>
    <ol class="steps">${e.stepsKo.map((x) => `<li>${esc(x)}</li>`).join("")}</ol>
    ${e.breathingKo ? `<p class="small"><b>호흡</b><br>${esc(e.breathingKo)}</p>` : ""}
    ${e.mistakesKo?.length ? `<p class="small"><b>흔한 실수</b></p><ol class="steps">${e.mistakesKo.map((x) => `<li>${esc(x)}</li>`).join("")}</ol>` : ""}
    ${e.safetyKo?.length ? `<p class="small"><b>안전</b></p><ol class="steps">${e.safetyKo.map((x) => `<li>${esc(x)}</li>`).join("")}</ol>` : ""}
    ${(e.media ?? []).map((m) => m.url
      ? `<p class="small"><a href="${esc(m.url)}" target="_blank" rel="noopener">${esc(m.title)}</a></p>`
      : `<p class="small"><a href="https://www.youtube.com/results?search_query=${encodeURIComponent(m.searchQuery ?? e.nameEn)}" target="_blank" rel="noopener">${esc(m.title)}</a></p>`).join("")}
    ${(e.sources ?? []).map((s) => `<p class="small muted">${esc(s.name)}${s.note ? ` — ${esc(s.note)}` : ""}</p>`).join("")}
    ${e.verifiedAt ? `<p class="small muted">확인일 ${esc(e.verifiedAt)}</p>` : ""}
  `);
}

function showStretchDetail(id) {
  const st = state.lib.stretching.stretches.find((x) => x.id === id);
  if (!st) return;
  openSheet(`
    <h3>${esc(st.nameKo)}</h3>
    <p class="small muted">${esc(st.targetKo)} · 준비물 ${esc(st.equipmentKo)} · ${st.holdSecondsMin}–${st.holdSecondsMax}초 × ${st.repsMin}–${st.repsMax}회</p>
    <ol class="steps">${st.stepsKo.map((x) => `<li>${esc(x)}</li>`).join("")}</ol>
    ${st.cautionKo.map((x) => `<p class="small">⚠️ ${esc(x)}</p>`).join("")}
    <p class="small muted">${esc(st.source.name)}</p>
  `);
}

function openSheet(html, after) {
  const dlg = document.createElement("dialog");
  dlg.innerHTML = `<div class="sheet">${html}<div class="row" style="justify-content:flex-end;margin-top:14px">
    <button class="btn" data-close>닫기</button></div></div>`;
  document.body.appendChild(dlg);
  dlg.addEventListener("click", (ev) => {
    if (ev.target.closest("[data-close]") || ev.target === dlg) dlg.close();
  });
  dlg.addEventListener("close", () => dlg.remove());
  dlg.showModal();
  after?.(dlg);
  return dlg;
}

function showAddExercise() {
  const list = [...state.lib.exercises].sort((a, b) => a.nameKo.localeCompare(b.nameKo, "ko"));
  const dlg = openSheet(`
    <h3>오늘 한 운동 추가</h3>
    <p class="small muted">루틴에 없는 운동(집에서 한 철봉 풀업 등)도 이번 주 세트 수에 들어갑니다.</p>
    <div class="row" style="margin-bottom:8px"><span class="small">세트 수</span>
      <input class="search" style="margin:0;max-width:90px" type="number" min="1" max="10" value="3" data-sets></div>
    <input class="search" placeholder="운동 이름 (예: 풀업)" data-q>
    <div class="pickList" data-list></div>
  `);
  const listEl = dlg.querySelector("[data-list]");
  const q = dlg.querySelector("[data-q]");
  const draw = () => {
    const t = q.value.trim();
    const hits = (t ? list.filter((e) => e.nameKo.includes(t) || e.nameEn.toLowerCase().includes(t.toLowerCase())) : list).slice(0, 40);
    listEl.innerHTML = hits.map((e) => `<button data-pick="${esc(e.id)}"><b>${esc(e.nameKo)}</b>
      <div class="small muted">${esc(e.primaryMuscles.map((m) => m.ko).join(" · "))}</div></button>`).join("");
  };
  draw();
  q.addEventListener("input", draw);
  listEl.addEventListener("click", async (ev) => {
    const b = ev.target.closest("[data-pick]");
    if (!b) return;
    const sets = Math.max(1, Number(dlg.querySelector("[data-sets]").value) || 3);
    dlg.close();
    await addExtra(b.dataset.pick, sets);
  });
}

async function addExtra(exerciseId, sets) {
  const ex = exercise(state.lib, exerciseId);
  if (!ex) return;
  let s = (await getSession(state.today)) ?? (await ensureSession(state.today, true));
  if (!s) return;
  const order = Math.max(-1, ...s.exercises.map((e) => e.order)) + 1;
  s.exercises.push({
    exerciseId,
    slotId: "extra",
    order,
    perSide: ex.perSide,
    isFallback: false,
    swapOffset: 0,
    repsMin: ex.hold?.minSeconds ?? 1,
    repsMax: ex.hold?.maxSeconds ?? 30,
    restSec: 90,
    targetRIR: 1,
    warmupSets: 0,
    sets: Array.from({ length: sets }, (_, i) => ({
      index: i, weightKg: startingWeight(exerciseId, state.today), reps: null, isDone: false, doneAt: null,
    })),
  });
  s.userEdited = true;
  await saveSession(s);
  await reloadSessions();
  toast(`${ex.nameKo} 추가됨`);
  render();
}

// MARK: - 조작

async function onClick(ev) {
  const t = ev.target;
  const go = t.closest("[data-go]");
  if (go) return switchTab(go.dataset.go);

  const detail = t.closest("[data-detail]");
  if (detail) return showExerciseDetail(detail.dataset.detail);
  const stretch = t.closest("[data-stretch]");
  if (stretch) return showStretchDetail(stretch.dataset.stretch);

  const setBtn = t.closest("[data-set]");
  if (setBtn) return toggleSet(setBtn.dataset.set);
  const swap = t.closest("[data-swap]");
  if (swap) return swapExercise(Number(swap.dataset.swap));
  const del = t.closest("[data-del]");
  if (del) return deleteExtra(Number(del.dataset.del));

  const restDay = t.closest("[data-rest-day]");
  if (restDay) {
    const d = Number(restDay.dataset.restDay);
    const cur = state.profile.restWeekdays;
    state.profile.restWeekdays = cur.includes(d) ? cur.filter((x) => x !== d) : [...cur, d].sort();
    await saveProfile(state.profile);
    return render();
  }
  const pain = t.closest("[data-pain]");
  if (pain) {
    const tag = pain.dataset.pain;
    const cur = state.profile.painTags;
    state.profile.painTags = cur.includes(tag) ? cur.filter((x) => x !== tag) : [...cur, tag];
    await saveProfile(state.profile);
    return render();
  }

  const act = t.closest("[data-act]")?.dataset.act;
  if (!act) return;
  const s = await getSession(state.today);

  switch (act) {
    case "train-anyway": await ensureSession(state.today, true); return render();
    case "add-extra": return showAddExercise();
    case "mode-home": return rebuild(s, "home", s.isShort);
    case "mode-gym": return rebuild(s, "gym", s.isShort);
    case "short": return rebuild(s, s.mode, true);
    case "full": return rebuild(s, s.mode, false);
    case "cardio": return mutate(s, (x) => (x.cardioDone = !x.cardioDone));
    case "stretch": return mutate(s, (x) => (x.stretchDone = !x.stretchDone));
    case "did": return mutate(s, (x) => (x.dayStatus = x.dayStatus === "didWorkout" ? "none" : "didWorkout"));
    case "rested": return mutate(s, (x) => (x.dayStatus = x.dayStatus === "rested" ? "none" : "rested"));
    case "rest-stop": state.rest = null; return render();
    case "export": return doExport();
    case "import": return pickFile("web");
    case "import-app": return pickFile("app");
  }
}

async function rebuild(s, mode, short) {
  if (!s || isStarted(s)) return;
  const fresh = buildSession(s.dayKey, s.split, s.rotationIndex, mode, short);
  fresh.userEdited = true;
  fresh.dayStatus = s.dayStatus;
  fresh.stretchDone = s.stretchDone;
  fresh.exercises.push(...s.exercises.filter((e) => e.slotId === "extra"));
  await saveSession(fresh);
  await reloadSessions();
  render();
}

async function toggleSet(ref) {
  const [ei, si] = ref.split(".").map(Number);
  const s = await getSession(state.today);
  const e = [...s.exercises].sort((a, b) => a.order - b.order)[ei];
  const set = e.sets[si];
  set.isDone = !set.isDone;
  set.doneAt = set.isDone ? new Date().toISOString() : null;
  if (set.isDone && !isAllDone(s)) {
    state.rest = { endsAt: Date.now() + e.restSec * 1000, label: exercise(state.lib, e.exerciseId)?.nameKo ?? "" };
  }
  await mutate(s, () => {});
}

async function swapExercise(ei) {
  const s = await getSession(state.today);
  const e = [...s.exercises].sort((a, b) => a.order - b.order)[ei];
  const slot = routine().template(s.split, s.mode)?.slots.find((x) => x.id === e.slotId);
  if (!slot) return;
  const n = routine().candidates(s.split, e.slotId, options(), s.mode).length;
  if (n < 2) return;
  e.swapOffset = (e.swapOffset + 1) % n;
  const p = routine().pick(s.split, slot, s.rotationIndex, options(), s.mode, e.swapOffset);
  if (!p) return;
  e.exerciseId = p.exercise.id;
  e.perSide = p.exercise.perSide;
  e.isFallback = p.isFallback;
  e.sets.forEach((x) => { x.weightKg = startingWeight(p.exercise.id, s.dayKey); x.reps = null; });
  await mutate(s, () => {});
}

async function deleteExtra(ei) {
  const s = await getSession(state.today);
  const sorted = [...s.exercises].sort((a, b) => a.order - b.order);
  const e = sorted[ei];
  if (e.slotId !== "extra") return;
  s.exercises = s.exercises.filter((x) => x !== e);
  await mutate(s, () => {});
}

function onInput(ev) {
  const w = ev.target.dataset.w;
  const r = ev.target.dataset.r;
  if (!w && !r) return;
  const [ei, si] = (w ?? r).split(".").map(Number);
  getSession(state.today).then(async (s) => {
    const e = [...s.exercises].sort((a, b) => a.order - b.order)[ei];
    const v = ev.target.value === "" ? null : Number(ev.target.value);
    if (w) e.sets[si].weightKg = v;
    else e.sets[si].reps = v;
    s.userEdited = true;
    await saveSession(s);
    await reloadSessions();
  });
}

// MARK: - 내보내기 · 가져오기

async function doExport() {
  const data = await exportAll();
  const blob = new Blob([JSON.stringify(data, null, 1)], { type: "application/json" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = `핏코치-기록-${state.today}.json`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);
  toast("기록을 파일로 내려받았어요");
}

function pickFile(kind) {
  const input = document.querySelector("[data-file]");
  if (!input) return;
  input.onchange = async () => {
    const file = input.files?.[0];
    input.value = "";
    if (!file) return;
    try {
      const data = JSON.parse(await file.text());
      if (kind === "app" || data.records) {
        const r = await importFromAppSync(data);
        toast(`앱 기록 ${r.sessions}일, 인바디 ${r.inbody}건을 가져왔어요`);
      } else {
        const n = await importAll(data);
        toast(`기록 ${n}일을 가져왔어요`);
      }
      state.profile = await loadProfile();
      await reloadSessions();
      render();
    } catch (e) {
      toast(`파일을 읽지 못했어요: ${e.message}`);
    }
  };
  input.click();
}

// MARK: - 그리기

function switchTab(tab) {
  state.tab = tab;
  location.hash = tab;
  [...nav.children].forEach((b) => b.classList.toggle("on", b.dataset.tab === tab));
  render();
}

async function render() {
  const html =
    state.tab === "workout" ? await viewWorkout()
    : state.tab === "history" ? viewHistory()
    : state.tab === "settings" ? viewSettings()
    : viewHome();
  main.innerHTML = html;
  main.scrollTop = 0;
}

function tickRest() {
  if (!state.rest) return;
  if (Date.now() >= state.rest.endsAt) {
    state.rest = null;
    toast("휴식 끝 — 다음 세트!");
    if (state.tab === "workout") render();
    return;
  }
  const bar = document.querySelector(".rest b");
  if (bar) {
    const left = Math.max(0, Math.round((state.rest.endsAt - Date.now()) / 1000));
    bar.textContent = `${Math.floor(left / 60)}:${String(left % 60).padStart(2, "0")}`;
  } else if (state.tab === "workout") {
    render();
  }
}

async function boot() {
  try {
    [state.lib, state.profile] = await Promise.all([loadLibrary(), loadProfile()]);
    await reloadSessions();
  } catch (e) {
    main.innerHTML = `<div class="wrap"><section class="card"><h3>불러오지 못했습니다</h3><p class="small">${esc(e.message)}</p></section></div>`;
    return;
  }
  [...nav.children].forEach((b) => b.classList.toggle("on", b.dataset.tab === state.tab));
  nav.addEventListener("click", (ev) => {
    const b = ev.target.closest("[data-tab]");
    if (b) switchTab(b.dataset.tab);
  });
  document.addEventListener("click", onClick);
  document.addEventListener("change", onInput);
  document.addEventListener("input", (ev) => {
    const t = ev.target.closest("[data-set-target]");
    if (!t) return;
    const v = Math.max(6, Math.min(30, Number(t.value) || 12));
    state.profile.weeklySetTarget = v;
    saveProfile(state.profile);
  });
  window.addEventListener("hashchange", () => switchTab(location.hash.replace("#", "") || "home"));
  // 날짜가 바뀌면(자정 넘김) 오늘을 다시 잡는다
  setInterval(() => {
    const now = C.dayKey();
    if (now !== state.today) { state.today = now; render(); }
    tickRest();
  }, 1000);
  await render();
  if ("serviceWorker" in navigator) navigator.serviceWorker.register("sw.js").catch(() => {});
}

boot();
