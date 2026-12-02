import type { Instructor } from '@/types/catalog';

/**
 * PLACEHOLDER instructor profiles.
 * None of these are real people. Replace them with confirmed instructors
 * (and set isPlaceholder: false) before launch.
 */
const placeholderBio =
  'This is a placeholder profile. KAIRO will introduce the confirmed instructor for this course before it launches.';

export const instructors: Instructor[] = [
  { id: 'tba-software', name: 'Instructor to be announced', role: 'Software Development', bio: placeholderBio, isPlaceholder: true },
  { id: 'tba-security', name: 'Instructor to be announced', role: 'Cybersecurity', bio: placeholderBio, isPlaceholder: true },
  { id: 'tba-networking', name: 'Instructor to be announced', role: 'Networking', bio: placeholderBio, isPlaceholder: true },
  { id: 'tba-cloud', name: 'Instructor to be announced', role: 'Cloud Computing', bio: placeholderBio, isPlaceholder: true },
  { id: 'tba-it', name: 'Instructor to be announced', role: 'IT Fundamentals', bio: placeholderBio, isPlaceholder: true },
];

const byId = new Map(instructors.map((i) => [i.id, i]));

export function getInstructor(id: string): Instructor {
  const instructor = byId.get(id);
  if (!instructor) throw new Error(`Unknown instructor: ${id}`);
  return instructor;
}
