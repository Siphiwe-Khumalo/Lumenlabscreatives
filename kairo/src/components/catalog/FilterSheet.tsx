import { useEffect, useRef, type ReactNode } from 'react';
import { X } from 'lucide-react';
import { Button } from '@/components/ui/Button';
import { pluralise } from '@/lib/format';
import styles from './FilterSheet.module.css';

interface FilterSheetProps {
  open: boolean;
  onClose: () => void;
  resultCount: number;
  onClear: () => void;
  canClear: boolean;
  children: ReactNode;
}

/** Mobile/tablet filter drawer. Filters apply live; the footer shows the result count. */
export function FilterSheet({ open, onClose, resultCount, onClear, canClear, children }: FilterSheetProps) {
  const ref = useRef<HTMLDialogElement>(null);

  useEffect(() => {
    const dialog = ref.current;
    if (!dialog) return;
    if (open && !dialog.open) {
      dialog.showModal();
      document.body.classList.add('is-locked');
    } else if (!open && dialog.open) {
      dialog.close();
    }
    if (!open) document.body.classList.remove('is-locked');
  }, [open]);

  return (
    <dialog
      ref={ref}
      className={styles.sheet}
      aria-labelledby="sheet-title"
      onClose={onClose}
      onClick={(e) => e.target === ref.current && onClose()}
    >
      <div className={styles.inner}>
        <div className={styles.header}>
          <h2 id="sheet-title" className={styles.title}>Filters</h2>
          <button type="button" className={styles.close} onClick={onClose} aria-label="Close filters">
            <X aria-hidden="true" />
          </button>
        </div>
        <div className={styles.body}>{children}</div>
        <div className={styles.footer}>
          <Button variant="secondary" onClick={onClear} disabled={!canClear}>Clear all</Button>
          <Button onClick={onClose}>Show {pluralise(resultCount, 'course')}</Button>
        </div>
      </div>
    </dialog>
  );
}
