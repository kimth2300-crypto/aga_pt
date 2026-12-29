// 핏코치 웹앱 — 루틴 계산의 핵심.
// 맥·아이패드 앱(FitCore)의 Swift 코드를 그대로 옮긴 것이라 같은 날에는 같은 루틴이 나온다.

// MARK: - 날짜

export const WEEKDAY_KO = ["일", "월", "화", "수", "목", "금", "토"];

/** Date → "2026-12-29" (현지 시각 기준) */
export function dayKey(date = new Date()) {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, "0");
  const d = String(date.getDate()).padStart(2, "0");
  return `${y}-${m}-${d}`;
}

export function dayKeyToDate(key) {
  const [y, m, d] = key.split("-").map(Number);
  return new Date(y, m - 1, d);
}

export function addDays(key, days) {
  const d = dayKeyToDate(key);
  d.setDate(d.getDate() + days);
  return dayKey(d);
}

/** 1 = 일요일 … 7 = 토요일 (Swift Calendar와 같은 번호) */
export function weekday(key) {
  return dayKeyToDate(key).getDay() + 1;
}

export function weekdayNameKo(key) {
  return WEEKDAY_KO[dayKeyToDate(key).getDay()];
}

/** 그 주 월요일 */
export function weekStart(key) {
  const wd = weekday(key); // 1=일
  const back = wd === 1 ? 6 : wd - 2;
  return addDays(key, -back);
}

export function formatDateKo(key) {
  const d = dayKeyToDate(key);
  return `${d.getMonth() + 1}월 ${d.getDate()}일 (${WEEKDAY_KO[d.getDay()]})`;
}

// MARK: - 날짜 기반 난수 (FitCore.SeededRandom 과 같은 결과)

const FNV_OFFSET = 0xcbf29ce484222325n;
const FNV_PRIME = 0x00000100000001b3n;
const MASK64 = 0xffffffffffffffffn;

export function fnv1a64(s) {
  let h = FNV_OFFSET;
  for (const b of new TextEncoder().encode(s)) {
    h ^= BigInt(b);
    h = (h * FNV_PRIME) & MASK64;
  }
  return h;
}

class SplitMix64 {
  constructor(seed) {
    this.state = seed & MASK64;
  }
  next() {
    this.state = (this.state + 0x9e3779b97f4a7c15n) & MASK64;
    let z = this.state;
    z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & MASK64;
    z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & MASK64;
    return (z ^ (z >> 31n)) & MASK64;
  }
}

/** Fisher–Yates (Swift 쪽과 같은 순서) */
export function shuffled(items, seed) {
  const a = [...items];
  if (a.length <= 1) return a;
  const rng = new SplitMix64(seed);
  for (let i = a.length - 1; i > 0; i--) {
    const j = Number(rng.next() % BigInt(i + 1));
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}

// MARK: - 분할 순서

export const SPLITS = ["push", "pull", "legs"];
export const SPLIT_NAME_KO = { push: "밀기 (가슴·어깨·삼두)", pull: "당기기 (등·이두·후면어깨)", legs: "하체 (하체·코어)" };
export const SPLIT_SHORT_KO = { push: "밀기", pull: "당기기", legs: "하체" };

export function nextSplit(split) {
  return SPLITS[(SPLITS.indexOf(split) + 1) % SPLITS.length];
}

/**
 * 오늘 할 분할과 회차. "마지막으로 한 분할의 다음"이라 하루를 빠뜨려도 순서가 밀리지 않는다.
 * @param history [{day, split}] — 실제로 한 날만 (체크했거나 '운동함'으로 표시한 날)
 * @returns {kind:"rest"} | {kind:"train", split, rotationIndex}
 */
export function assignment(day, restWeekdays, history) {
  if (restWeekdays.includes(weekday(day))) return { kind: "rest" };
  const before = history.filter((h) => h.day < day).sort((a, b) => (a.day < b.day ? -1 : 1));
  const split = before.length ? nextSplit(before[before.length - 1].split) : "push";
  return { kind: "train", split, rotationIndex: before.filter((h) => h.split === split).length };
}

// MARK: - 루틴 만들기

export const GENERATOR_VERSION = 1;
export const SHORT_EXERCISE_COUNT = 3;

/** 주머니 경계에서 같은 운동이 연달아 나오지 않게 (FitCore.bagPermutation) */
function bagPermutation(ids, split, slotId, bag, version) {
  let perm = [];
  let prevLast = null;
  for (let b = 0; b <= Math.max(bag, 0); b++) {
    perm = shuffled(ids, fnv1a64(`v${version}|${split}|${slotId}|${b}`));
    if (prevLast !== null && perm.length >= 2 && perm[0] === prevLast) {
      [perm[0], perm[1]] = [perm[1], perm[0]];
    }
    prevLast = perm[perm.length - 1];
  }
  return perm;
}

export class Routine {
  /** @param library {exercises, byId, templates, homeTemplates, cardio, stretching} */
  constructor(library) {
    this.lib = library;
  }

  template(split, mode) {
    const file = mode === "home" ? this.lib.homeTemplates : this.lib.templates;
    return file.splits.find((s) => s.split === split) ?? null;
  }

  timing(mode) {
    return mode === "home" ? this.lib.homeTemplates : this.lib.templates;
  }

  isBodyweightOnly(e) {
    return e.equipment.every((q) => q === "bodyweight");
  }

  isAvailable(e, options, mode) {
    const painFree = !e.painTags.some((t) => options.excludedPainTags.includes(t));
    if (!painFree) return false;
    if (mode === "home") return this.isBodyweightOnly(e);
    return e.equipment.every((q) => q === "bodyweight" || options.equipment.includes(q));
  }

  candidates(split, slotId, options, mode) {
    if (mode === "home") {
      const slot = this.template(split, "home")?.slots.find((s) => s.id === slotId);
      return (slot?.candidateIds ?? [])
        .map((id) => this.lib.byId[id])
        .filter((e) => e && this.isAvailable(e, options, "home"))
        .sort((a, b) => (a.id < b.id ? -1 : 1));
    }
    return this.lib.exercises
      .filter((e) => e.split === split && e.slot === slotId && this.isAvailable(e, options, "gym"))
      .sort((a, b) => (a.id < b.id ? -1 : 1));
  }

  /** offset > 0 이면 "다른 운동으로 교체" */
  pick(split, slot, rotationIndex, options, mode, offset = 0) {
    const c = this.candidates(split, slot.id, options, mode);
    if (!c.length) {
      const f = slot.fallbackExerciseId ? this.lib.byId[slot.fallbackExerciseId] : null;
      return f ? { exercise: f, isFallback: true } : null;
    }
    const n = c.length;
    const perm = bagPermutation(c.map((e) => e.id), split, slot.id, Math.floor(rotationIndex / n), options.version ?? GENERATOR_VERSION);
    const id = perm[(((rotationIndex % n) + offset) % n + n) % n];
    return { exercise: c.find((e) => e.id === id), isFallback: false };
  }

  /** items 의 sets 는 숫자(계획)일 수도, 세트 목록(기록 중인 세션)일 수도 있다 */
  estimateSeconds(items, mode) {
    const t = this.timing(mode);
    return items.reduce((total, it) => {
      const count = Array.isArray(it.sets) ? it.sets.length : it.sets;
      const work = t.workSecondsPerSet * (it.perSide ? 2 : 1);
      return total + count * (work + it.restSec) + t.transitionSeconds + (it.warmupSets ?? 0) * t.warmupSetSeconds;
    }, 0);
  }

  /** 예산을 넘으면 우선순위가 낮은 슬롯부터 한 세트씩 줄인다 */
  fitToBudget(items, slots, mode) {
    const budget = this.timing(mode).strengthBudgetMinutes * 60;
    const priority = Object.fromEntries(slots.map((s) => [s.id, s.priority]));
    while (this.estimateSeconds(items, mode) > budget) {
      const trimmable = items.filter((it) => it.sets > it.minSets);
      if (!trimmable.length) break;
      trimmable.sort((a, b) => (priority[a.slotId] - priority[b.slotId]) || (b.order - a.order));
      trimmable[0].sets -= 1;
    }
    return items;
  }

  /** 짧은 버전: 우선순위가 높은 슬롯 몇 개만, 각 슬롯 최소 세트 */
  shortVersion(items, slots) {
    const priority = Object.fromEntries(slots.map((s) => [s.id, s.priority]));
    const keep = new Set(
      [...items]
        .sort((a, b) => (priority[b.slotId] - priority[a.slotId]) || (a.order - b.order))
        .slice(0, SHORT_EXERCISE_COUNT)
        .map((i) => i.slotId)
    );
    return items.filter((i) => keep.has(i.slotId)).map((i) => ({ ...i, sets: i.minSets }));
  }

  /**
   * 하루 루틴. 같은 (분할, 회차, 설정)이면 언제 불러도 결과가 같다.
   */
  plan(split, rotationIndex, options, mode = "gym", short = false) {
    const t = this.template(split, mode);
    if (!t) return { split, rotationIndex, mode, isShort: short, exercises: [], cardioId: null, estimatedStrengthSeconds: 0 };

    let items = [];
    t.slots.forEach((slot, i) => {
      const p = this.pick(split, slot, rotationIndex, options, mode);
      if (!p) return;
      const pr = slot.prescription;
      items.push({
        exerciseId: p.exercise.id,
        slotId: slot.id,
        order: i,
        perSide: p.exercise.perSide,
        isFallback: p.isFallback,
        sets: pr.sets,
        minSets: pr.minSets,
        repsMin: pr.repsMin,
        repsMax: pr.repsMax,
        restSec: pr.restSec,
        targetRIR: pr.targetRIR,
        warmupSets: pr.warmupSets,
      });
    });
    items = short ? this.shortVersion(items, t.slots) : this.fitToBudget(items, t.slots, mode);

    const usable = (ids) =>
      (ids ?? [])
        .map((id) => this.lib.cardio.find((c) => c.id === id))
        .filter((c) => c && (options.equipment.includes(c.equipment) || c.equipment === "bodyweight"));
    let choices;
    if (short) {
      const shortList = usable(t.shortCardioRotation);
      choices = shortList.length
        ? shortList
        : usable(t.cardioRotation).sort((a, b) => totalSeconds(a) - totalSeconds(b)).slice(0, 1);
    } else {
      choices = usable(t.cardioRotation);
    }

    return {
      split,
      rotationIndex,
      mode,
      isShort: short,
      exercises: items,
      cardioId: choices.length ? choices[rotationIndex % choices.length].id : null,
      estimatedStrengthSeconds: this.estimateSeconds(items, mode),
    };
  }
}

export function totalSeconds(cardio) {
  return cardio.steps.reduce((t, s) => t + s.seconds * (s.repeats ?? 1), 0);
}

// MARK: - 세트를 어디까지 할지 (FitCore.EffortGuide)

export const EFFORT = {
  toFailure: {
    short: "가능한 만큼 (더 못 할 때까지)",
    detail:
      "체중이 고정돼 무게를 올릴 수 없는 운동입니다. 횟수에 얽매이지 말고 더 못 할 때까지 하세요. " +
      "가벼운 부하에서는 실패에 가까이 가는 '노력 수준'이 총 세트 수보다 중요했습니다(Lasevicius 외 2022). " +
      "자세가 무너지면 거기서 멈추고, 그 횟수를 적으세요.",
  },
  holdUntilForm: {
    short: "자세가 유지되는 동안",
    detail: "버티는 운동입니다. 자세가 무너지기 시작하면 멈추고 버틴 시간을 적으세요.",
  },
};

export function effortGuide(exercise, targetRIR) {
  if (exercise.hold) return { kind: "holdUntilForm", ...EFFORT.holdUntilForm };
  if (exercise.effort === "toFailure") return { kind: "toFailure", ...EFFORT.toFailure };
  if (exercise.effort === "leaveReps") return leaveReps(targetRIR);
  return exercise.loadIncrementKg == null ? { kind: "toFailure", ...EFFORT.toFailure } : leaveReps(targetRIR);
}

function leaveReps(n) {
  return {
    kind: "leaveReps",
    reps: n,
    short: `마지막에 ${n}회 여유`,
    detail:
      `무게를 올릴 수 있는 운동입니다. 마지막 세트에 ${n}회 정도 더 할 수 있는 상태에서 멈추세요. ` +
      "실패까지 가도 근비대·근력 차이는 뚜렷하지 않았고 피로만 더 쌓였습니다(메타분석 다수).",
  };
}

export const EFFORT_SOURCE =
  "Lasevicius T 외. J Strength Cond Res 2022;36(2):346–351. / Grgic J 외. J Sport Health Sci 2022;11(2):202–211.";

// MARK: - 근육군별 주간 세트

export const MUSCLE_GROUPS = {
  chest: "가슴",
  shoulders: "어깨 앞·옆",
  rearDelts: "어깨 뒤",
  back: "등",
  triceps: "삼두",
  biceps: "이두",
  forearms: "전완·악력",
  core: "복부·코어",
  quads: "허벅지 앞",
  glutes: "엉덩이",
  hamstrings: "허벅지 뒤",
  calves: "종아리",
};

// 순서가 중요하다 ('후면 삼각근'을 '삼각근'보다 먼저)
const MUSCLE_RULES = [
  ["후면 삼각근", "rearDelts"], ["삼각근", "shoulders"], ["대흉근", "chest"],
  ["광배근", "back"], ["능형근", "back"], ["승모근", "back"],
  ["삼두", "triceps"], ["이두", "biceps"], ["상완근", "biceps"],
  ["전완", "forearms"], ["악력", "forearms"],
  ["복", "core"], ["코어", "core"],
  ["대퇴사두", "quads"], ["둔근", "glutes"], ["햄스트링", "hamstrings"],
  ["비복근", "calves"], ["가자미근", "calves"],
  ["척추기립근", "back"], ["견갑", "back"], ["엉덩이", "glutes"], ["어깨", "shoulders"], ["등", "back"],
];

export function muscleGroup(ko) {
  const hit = MUSCLE_RULES.find(([k]) => ko.includes(k));
  return hit ? hit[1] : null;
}

export function muscleGroups(primaryMuscles) {
  return [...new Set(primaryMuscles.map((m) => muscleGroup(m.ko)).filter(Boolean))];
}

/** 목표를 두는 큰 근육군 (주동근으로 세므로 삼두·이두 같은 보조 근육은 집계만) */
export const TRACKED_GROUPS = ["chest", "back", "shoulders", "quads", "hamstrings", "glutes"];
export const DEFAULT_WEEKLY_SETS = 12;

export const WEEKLY_SETS_NOTE =
  "근육군마다 주당 10세트 이상에서 근비대 효과가 커졌고(Schoenfeld 외 2017 메타회귀), 최근 리뷰들은 12–20세트를 실용 목표로 봅니다. " +
  "주 며칠에 나눠 하든 주간 세트 수가 같으면 결과 차이는 유의하지 않았습니다(Schoenfeld 외 2019, 25편 메타분석). " +
  "그래서 '주 몇 회 나갔는지'가 아니라 '이번 주 세트를 채웠는지'로 봅니다.";
export const WEEKLY_SETS_SOURCE =
  "Schoenfeld BJ, Ogborn D, Krieger JW. J Sports Sci 2017;35(11):1073–1082. / Schoenfeld BJ, Grgic J, Krieger J. J Sports Sci 2019;37(11):1286–1295.";

/** 완료한 세트를 근육군별로 모은다 */
export function weeklySets(doneItems) {
  const out = {};
  for (const it of doneItems) {
    if (!it.doneSets) continue;
    for (const g of muscleGroups(it.primaryMuscles)) out[g] = (out[g] ?? 0) + it.doneSets;
  }
  return out;
}

export function setProgress(done, target = DEFAULT_WEEKLY_SETS) {
  return TRACKED_GROUPS.map((g) => {
    const d = done[g] ?? 0;
    return { group: g, nameKo: MUSCLE_GROUPS[g], done: d, target, remaining: Math.max(0, target - d), ratio: Math.min(1, d / target) };
  }).sort((a, b) => b.remaining - a.remaining);
}

// MARK: - 다음 목표 (더블 프로그레션, ACSM 2009 진행 모델)

/**
 * @param lastSets [{weightKg, reps, done}]
 * @returns {kind:"firstTime"|"increase"|"addReps"|"rangeCompleted", ...}
 */
export function advise(lastSets, repsMax, incrementKg) {
  const done = lastSets.filter((s) => s.done && s.reps != null);
  if (!done.length) return { kind: "firstTime" };
  const weights = done.map((s) => s.weightKg).filter((w) => w != null);
  const top = weights.length ? Math.max(...weights) : null;
  const lowest = Math.min(...done.map((s) => s.reps ?? 0));
  const reachedTop = done.length === lastSets.length && lowest >= repsMax;
  if (reachedTop) {
    if (top && top > 0 && incrementKg && incrementKg > 0) {
      return { kind: "increase", fromKg: top, toKg: top + incrementKg, percent: (incrementKg / top) * 100 };
    }
    return { kind: "rangeCompleted", reps: lowest };
  }
  return { kind: "addReps", weightKg: top, lowestReps: lowest, targetReps: repsMax };
}

export function suggestedWeight(a) {
  if (a.kind === "increase") return a.toKg;
  if (a.kind === "addReps") return a.weightKg;
  return null;
}
