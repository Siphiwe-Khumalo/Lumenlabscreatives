import type { Category, CategoryId } from '@/types/catalog';

export const categories: Category[] = [
  {
    id: 'software-development',
    name: 'Software Development',
    shortName: 'Software',
    codeLabel: '// software',
    description: 'Write code, build websites and apps, and learn how real projects are put together.',
    tone: 'software',
  },
  {
    id: 'cybersecurity',
    name: 'Cybersecurity',
    shortName: 'Security',
    codeLabel: '// security',
    description: 'Understand threats, protect systems and think like a defender from your first lesson.',
    tone: 'security',
  },
  {
    id: 'networking',
    name: 'Networking',
    shortName: 'Networking',
    codeLabel: '// networking',
    description: 'See how devices talk to each other, from home Wi-Fi to the protocols behind the internet.',
    tone: 'networking',
  },
  {
    id: 'cloud-computing',
    name: 'Cloud Computing',
    shortName: 'Cloud',
    codeLabel: '// cloud',
    description: 'Learn how modern apps are hosted, scaled and deployed on cloud infrastructure.',
    tone: 'cloud',
  },
  {
    id: 'it-fundamentals',
    name: 'IT Fundamentals',
    shortName: 'IT Basics',
    codeLabel: '// it-basics',
    description: 'Build a solid base: hardware, operating systems, troubleshooting and everyday IT support.',
    tone: 'it',
  },
];

const byId = new Map(categories.map((c) => [c.id, c]));

export function getCategory(id: CategoryId): Category {
  const category = byId.get(id);
  if (!category) throw new Error(`Unknown category: ${id}`);
  return category;
}

export function isCategoryId(value: string): value is CategoryId {
  return byId.has(value as CategoryId);
}
