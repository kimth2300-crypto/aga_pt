// 기록 저장. 브라우저 안(IndexedDB)에 둔다.
// 홈 화면에 추가한 웹앱은 Safari의 7일 데이터 삭제 대상에서 빠진다(WebKit 공식 문서).
// 그래도 기기 고장에 대비해 설정에서 내보내기를 할 수 있게 한다.

const DB_NAME = "fitcoach";
const DB_VERSION = 1;
const STORES = { sessions: "dayKey", inbody: "id", profile: "key", meta: "key" };

let dbPromise = null;

function open() {
  if (dbPromise) return dbPromise;
  dbPromise = new Promise((resolve, reject) => {
    const req = indexedDB.open(DB_NAME, DB_VERSION);
    req.onupgradeneeded = () => {
      const db = req.result;
      for (const [name, keyPath] of Object.entries(STORES)) {
        if (!db.objectStoreNames.contains(name)) db.createObjectStore(name, { keyPath });
      }
    };
    req.onsuccess = () => resolve(req.result);
    req.onerror = () => reject(req.error);
  });
  return dbPromise;
}

function tx(store, mode, fn) {
  return open().then(
    (db) =>
      new Promise((resolve, reject) => {
        const t = db.transaction(store, mode);
        const req = fn(t.objectStore(store));
        t.oncomplete = () => resolve(req?.result);
        t.onerror = () => reject(t.error);
        t.onabort = () => reject(t.error);
      })
  );
}

export const store = {
  get: (name, key) => tx(name, "readonly", (s) => s.get(key)),
  all: (name) => tx(name, "readonly", (s) => s.getAll()),
  put: (name, value) => tx(name, "readwrite", (s) => s.put(value)),
  delete: (name, key) => tx(name, "readwrite", (s) => s.delete(key)),
  async putAll(name, values) {
    const db = await open();
    return new Promise((resolve, reject) => {
      const t = db.transaction(name, "readwrite");
      const os = t.objectStore(name);
      values.forEach((v) => os.put(v));
      t.oncomplete = resolve;
      t.onerror = () => reject(t.error);
    });
  },
};

// MARK: - 프로필

export const DEFAULT_PROFILE = {
  key: "me",
  heightCm: 167,
  restWeekdays: [1], // 1 = 일요일
  equipment: [
    "barbell", "bench", "bench_press_station", "bike", "bodyweight", "cable", "dumbbell",
    "leg_curl_machine", "leg_extension_machine", "leg_press", "smith_machine", "treadmill",
  ],
  painTags: [],
  workoutHour: 19,
  workoutMinute: 0,
  weeklySetTarget: 12,
  createdAt: Date.now(),
};

export async function loadProfile() {
  const p = await store.get("profile", "me");
  if (p) return { ...DEFAULT_PROFILE, ...p };
  await store.put("profile", DEFAULT_PROFILE);
  return { ...DEFAULT_PROFILE };
}

export function saveProfile(p) {
  return store.put("profile", { ...p, key: "me" });
}

// MARK: - 세션

export function allSessions() {
  return store.all("sessions").then((xs) => xs.sort((a, b) => (a.dayKey < b.dayKey ? -1 : 1)));
}

export function getSession(day) {
  return store.get("sessions", day);
}

export function saveSession(s) {
  return store.put("sessions", s);
}

/** 세트를 체크했거나 '운동함'으로 표시한 날 (분할 순서·꾸준함 계산에 쓴다) */
export function countsAsWorkout(s) {
  return !!s.completedAt || s.dayStatus === "didWorkout" || doneSetCount(s) > 0;
}

export function doneSetCount(s) {
  return s.exercises.reduce((n, e) => n + e.sets.filter((x) => x.isDone).length, 0);
}

export function totalSetCount(s) {
  return s.exercises.reduce((n, e) => n + e.sets.length, 0);
}

export function isStarted(s) {
  return doneSetCount(s) > 0 || s.cardioDone;
}

export function isAllDone(s) {
  const total = totalSetCount(s) + (s.cardioId ? 1 : 0);
  const done = doneSetCount(s) + (s.cardioDone ? 1 : 0);
  return total > 0 && done === total;
}

// MARK: - 내보내기 · 가져오기

/** 기록 전체를 파일 하나로 (기기 바꿀 때·백업용) */
export async function exportAll() {
  const [sessions, inbody, profile] = await Promise.all([
    store.all("sessions"),
    store.all("inbody"),
    loadProfile(),
  ]);
  return {
    app: "fitcoach-web",
    schema: 1,
    exportedAt: new Date().toISOString(),
    profile,
    sessions,
    inbody,
  };
}

export async function importAll(data) {
  let added = 0;
  if (data?.profile) await saveProfile({ ...DEFAULT_PROFILE, ...data.profile });
  for (const s of data?.sessions ?? []) {
    if (!s.dayKey) continue;
    await saveSession(s);
    added++;
  }
  for (const r of data?.inbody ?? []) {
    if (r.id) await store.put("inbody", r);
  }
  return added;
}

/**
 * 맥·아이패드 앱이 iCloud 폴더에 쓰는 동기화 파일을 그대로 읽어 들인다.
 * (그 앱의 기록을 웹앱으로 옮기기 위한 것)
 */
export async function importFromAppSync(envelope) {
  const records = envelope?.records ?? [];
  let sessions = 0;
  let inbody = 0;
  for (const r of records) {
    if (r.deleted || !r.payload) continue;
    let p;
    try {
      p = JSON.parse(r.payload);
    } catch {
      continue;
    }
    if (r.kind === "session" && p.dayKey) {
      await saveSession(appSessionToWeb(p));
      sessions++;
    } else if (r.kind === "inbody") {
      await store.put("inbody", {
        id: r.key,
        date: appDateToISO(p.date),
        weightKg: p.weightKg,
        skeletalMuscleMassKg: p.skeletalMuscleMassKg ?? null,
        bodyFatPercent: p.bodyFatPercent ?? null,
        note: p.note ?? "",
      });
      inbody++;
    }
  }
  return { sessions, inbody };
}

/** 앱은 2001-01-01부터의 초로 날짜를 저장한다 */
function appDateToISO(seconds) {
  if (seconds == null) return null;
  return new Date((seconds + 978307200) * 1000).toISOString();
}

function appSessionToWeb(p) {
  return {
    dayKey: p.dayKey,
    split: p.splitRaw,
    rotationIndex: p.rotationIndex ?? 0,
    mode: p.modeRaw ?? "gym",
    isShort: p.isShort ?? false,
    cardioId: p.cardioId ?? null,
    cardioDone: p.cardioDone ?? false,
    completedAt: appDateToISO(p.completedAt),
    dayStatus: p.dayStatusRaw ?? "none",
    stretchDone: p.stretchDone ?? false,
    userEdited: p.edited ?? false,
    exercises: (p.exercises ?? []).map((e) => ({
      exerciseId: e.exerciseId,
      slotId: e.slotId,
      order: e.order,
      perSide: e.perSide ?? false,
      isFallback: e.isFallback ?? false,
      swapOffset: e.swapOffset ?? 0,
      repsMin: e.repsMin,
      repsMax: e.repsMax,
      restSec: e.restSec,
      targetRIR: e.targetRIR,
      warmupSets: e.warmupSets ?? 0,
      sets: (e.sets ?? []).map((s) => ({
        index: s.index,
        weightKg: s.weightKg ?? null,
        reps: s.reps ?? null,
        isDone: s.isDone ?? false,
        doneAt: appDateToISO(s.doneAt),
      })),
    })),
  };
}
