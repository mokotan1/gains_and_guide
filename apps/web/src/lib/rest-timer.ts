const preference = 'gains-guide.rest-duration';

export type RestState = {
  duration: number;
  deadline: number | null;
  remainingMs: number;
};

function validDuration(seconds: number) {
  return Number.isInteger(seconds) && seconds > 0 && seconds <= 5999;
}

export function freshRest(duration: number): RestState {
  return { duration, deadline: null, remainingMs: duration * 1000 };
}

export function atTime(timer: RestState, now: number): RestState {
  if (timer.deadline === null) return timer;
  const remainingMs = Math.max(0, Math.min(timer.duration * 1000, timer.deadline - now));
  return { ...timer, remainingMs, deadline: remainingMs ? timer.deadline : null };
}

export function resumeRest(timer: RestState, now: number): RestState {
  const remainingMs = timer.remainingMs || timer.duration * 1000;
  return { ...timer, remainingMs, deadline: now + remainingMs };
}

export function restoreRest(key: string): RestState {
  let duration = 90;
  try {
    const seconds = Number(localStorage.getItem(preference));
    if (validDuration(seconds)) duration = seconds;
    const raw = localStorage.getItem(key);
    if (raw) {
      const saved: RestState = JSON.parse(raw);
      const now = Date.now();
      if (validDuration(saved?.duration) && Number.isSafeInteger(saved.remainingMs) &&
          saved.remainingMs > 0 && saved.remainingMs <= saved.duration * 1000 &&
          (saved.deadline === null || (Number.isSafeInteger(saved.deadline) && saved.deadline > 0 &&
            saved.deadline <= now + saved.duration * 1000))) {
        return atTime(saved, now);
      }
    }
  } catch {
    // Unavailable or corrupt storage should not disable the timer.
  }
  return freshRest(duration);
}

export function saveRest(key: string, timer: RestState, selected = false) {
  try {
    if (!timer.remainingMs || (selected && timer.deadline === null)) {
      localStorage.removeItem(key);
    } else {
      localStorage.setItem(key, JSON.stringify(timer));
    }
    if (selected) localStorage.setItem(preference, String(timer.duration));
  } catch {
    // Keep running in memory if the browser blocks storage.
  }
}

export function clearExpiredRest(key: string) {
  try {
    const raw = localStorage.getItem(key);
    // Another tab may have started or paused a different timer.
    const deadline = raw && JSON.parse(raw)?.deadline;
    if (Number.isSafeInteger(deadline) && deadline > 0 && deadline <= Date.now()) {
      localStorage.removeItem(key);
    }
  } catch {
    // Expiration also works in memory.
  }
}
