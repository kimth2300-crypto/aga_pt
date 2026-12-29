// 운동·식단·명언 콘텐츠 불러오기.
// 맥·아이패드 앱과 같은 JSON 파일을 그대로 쓴다 (출처·확인일이 들어 있는 그 파일).

const FILES = {
  exercises: ["exercises_push", "exercises_pull", "exercises_legs", "exercises_home"],
  templates: "templates",
  homeTemplates: "templates_home",
  cardio: "cardio",
  quotes: "quotes",
  stretching: "stretches",
};

let cached = null;

async function json(name) {
  const res = await fetch(`content/${name}.json`, { cache: "no-cache" });
  if (!res.ok) throw new Error(`${name}.json 을 불러오지 못했습니다 (${res.status})`);
  return res.json();
}

export async function loadLibrary() {
  if (cached) return cached;
  const [exerciseFiles, templates, homeTemplates, cardio, quotes, stretching] = await Promise.all([
    Promise.all(FILES.exercises.map(json)),
    json(FILES.templates),
    json(FILES.homeTemplates),
    json(FILES.cardio),
    json(FILES.quotes),
    json(FILES.stretching),
  ]);
  const exercises = exerciseFiles.flatMap((f) => f.exercises);
  cached = {
    exercises,
    byId: Object.fromEntries(exercises.map((e) => [e.id, e])),
    templates,
    homeTemplates,
    cardio: cardio.protocols,
    quotes: quotes.quotes,
    stretching,
  };
  return cached;
}

export function exercise(lib, id) {
  return lib.byId[id] ?? null;
}

export function cardioById(lib, id) {
  return lib.cardio.find((c) => c.id === id) ?? null;
}

/** 날짜마다 돌아가는 오늘의 명언 */
export function quoteOfDay(lib, dayKey) {
  if (!lib.quotes.length) return null;
  const n = [...dayKey].reduce((a, c) => a + c.charCodeAt(0), 0);
  return lib.quotes[n % lib.quotes.length];
}

/** 그날 분할의 마무리 스트레칭 (아픈 부위는 뺀다) */
export function stretchRoutine(lib, split, excludedPainTags = []) {
  const group = lib.stretching.splits.find((s) => s.split === split);
  const byId = Object.fromEntries(lib.stretching.stretches.map((s) => [s.id, s]));
  return (group?.stretchIds ?? [])
    .map((id) => byId[id])
    .filter((s) => s && !s.painTags.some((t) => excludedPainTags.includes(t)));
}

export function stretchNote(lib, split) {
  return lib.stretching.splits.find((s) => s.split === split)?.noteKo ?? "";
}
