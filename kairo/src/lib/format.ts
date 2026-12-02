import type { Access, LessonType } from '@/types/catalog';

/** 95 -> "1 h 35 min", 45 -> "45 min", 120 -> "2 h". */
export function formatDuration(totalMinutes: number): string {
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;
  if (hours === 0) return `${minutes} min`;
  if (minutes === 0) return `${hours} h`;
  return `${hours} h ${minutes} min`;
}

/** Rounded, card-friendly duration: "About 4 hours". */
export function formatApproxHours(totalMinutes: number): string {
  if (totalMinutes < 60) return `${totalMinutes} min`;
  const halfHours = Math.round(totalMinutes / 30) / 2;
  return `${halfHours} ${halfHours === 1 ? 'hour' : 'hours'}`;
}

export function pluralise(count: number, singular: string, plural = `${singular}s`): string {
  return `${count} ${count === 1 ? singular : plural}`;
}

export const accessLabel: Record<Access, string> = { free: 'Free', premium: 'Premium' };

export const lessonTypeLabel: Record<LessonType, string> = {
  video: 'Video',
  reading: 'Reading',
  exercise: 'Hands-on exercise',
  quiz: 'Quiz',
  project: 'Project',
};

const dateFormat = new Intl.DateTimeFormat('en-ZA', { day: 'numeric', month: 'long', year: 'numeric' });

/** "14 May 2026" */
export function formatDate(iso: string): string {
  return dateFormat.format(new Date(iso));
}

/** "Today", "Yesterday", "3 days ago", then a date. */
export function formatDaysAgo(iso: string, now = new Date()): string {
  const midnight = (d: Date) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
  const days = Math.round((midnight(now) - midnight(new Date(iso))) / 86_400_000);
  if (days <= 0) return 'Today';
  if (days === 1) return 'Yesterday';
  return days < 14 ? `${days} days ago` : formatDate(iso);
}
