import { CircleCheck, CircleDashed, CircleDot } from 'lucide-react';
import { Badge } from './Badge';
import type { ProgressStatus } from '@/lib/progress';

export function StatusBadge({ status }: { status: ProgressStatus }) {
  if (status === 'completed') return <Badge tone="brand" icon={<CircleCheck aria-hidden="true" />}>Completed</Badge>;
  if (status === 'in-progress') return <Badge tone="it" icon={<CircleDot aria-hidden="true" />}>In progress</Badge>;
  return <Badge icon={<CircleDashed aria-hidden="true" />}>Not started</Badge>;
}
