import { Search, X } from 'lucide-react';
import styles from './SearchInput.module.css';

interface SearchInputProps {
  id: string;
  value: string;
  onChange: (value: string) => void;
  label?: string;
  placeholder?: string;
}

export function SearchInput({ id, value, onChange, label = 'Search courses', placeholder = 'Search by course, skill or topic' }: SearchInputProps) {
  return (
    <div className={styles.wrap} role="search">
      <label htmlFor={id} className="visually-hidden">{label}</label>
      <Search className={styles.icon} aria-hidden="true" />
      <input
        id={id}
        type="search"
        className={styles.input}
        value={value}
        placeholder={placeholder}
        autoComplete="off"
        spellCheck={false}
        onChange={(e) => onChange(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === 'Escape' && value) {
            e.preventDefault();
            onChange('');
          }
        }}
      />
      {value && (
        <button type="button" className={styles.clear} onClick={() => onChange('')} aria-label="Clear search">
          <X aria-hidden="true" />
        </button>
      )}
    </div>
  );
}
