import { useSyncExternalStore } from 'react';
import { useOutletContext } from 'react-router';
import { studentStore, type StudentSnapshot } from '@/services/studentStore';
import type { StudentState } from '@/types/learning';

/** Demo session, including when it is closed. */
export function useDemoSession(): StudentSnapshot {
  return useSyncExternalStore(studentStore.subscribe, studentStore.getSnapshot);
}

/** The active student, or null when no demo is open. For pages that visitors can see too. */
export function useActiveStudent(): StudentState | null {
  const { active, student } = useDemoSession();
  return active ? student : null;
}

/** The active student, for pages inside the <RequireDemo> route. */
export function useStudent(): StudentState {
  return useOutletContext<StudentState>();
}
