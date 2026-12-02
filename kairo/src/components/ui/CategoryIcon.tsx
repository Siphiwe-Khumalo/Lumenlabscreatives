import { Cloud, Code2, MonitorCog, Network, ShieldCheck, type LucideProps } from 'lucide-react';
import type { CategoryId } from '@/types/catalog';

const icons: Record<CategoryId, (props: LucideProps) => React.ReactNode> = {
  'software-development': Code2,
  cybersecurity: ShieldCheck,
  networking: Network,
  'cloud-computing': Cloud,
  'it-fundamentals': MonitorCog,
};

export function CategoryIcon({ id, ...props }: { id: CategoryId } & LucideProps) {
  const Icon = icons[id];
  return <Icon aria-hidden="true" {...props} />;
}
