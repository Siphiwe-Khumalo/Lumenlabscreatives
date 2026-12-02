/**
 * Where student state is kept. This is the only module that touches browser
 * storage. Phase 3: write another StudentRepository backed by the API and
 * pass it to the store in studentStore.ts.
 */
import type { StudentState } from '@/types/learning';

export interface StoredSession {
  /** False after "Exit demo": progress is kept but the demo is closed. */
  active: boolean;
  student: StudentState | null;
}

export interface StudentRepository {
  load(): StoredSession;
  /** Returns false when the data could not be saved. */
  save(session: StoredSession): boolean;
  /** Calls back when another tab changes the data. */
  onExternalChange(callback: () => void): void;
}

const STORAGE_KEY = 'kairo.demo-student.v1';
const EMPTY: StoredSession = { active: false, student: null };

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

/** Rejects data from another version, hand edits or partial writes. */
function isStudentState(value: unknown): value is StudentState {
  if (!isRecord(value) || value.version !== 1 || !isRecord(value.profile)) return false;
  return (
    typeof value.profile.name === 'string' &&
    typeof value.profile.joinedAt === 'string' &&
    ['enrolments', 'lessons', 'quizzes', 'exercises'].every((k) => isRecord(value[k]) && Object.values(value[k]).every(isRecord)) &&
    Array.isArray(value.certificates) &&
    value.certificates.every(isRecord)
  );
}

export const localStudentRepository: StudentRepository = {
  load() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      const parsed: unknown = raw ? JSON.parse(raw) : null;
      if (!isRecord(parsed) || !isStudentState(parsed.student)) return EMPTY;
      return { active: parsed.active === true, student: parsed.student };
    } catch {
      return EMPTY;
    }
  },
  save(session) {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(session));
      return true;
    } catch {
      return false;
    }
  },
  onExternalChange(callback) {
    window.addEventListener('storage', (event) => {
      if (event.key === STORAGE_KEY || event.key === null) callback();
    });
  },
};
