import { useEffect } from 'react';

const BRAND = 'KAIRO';

export function useDocumentTitle(title?: string) {
  useEffect(() => {
    document.title = title ? `${title} · ${BRAND}` : `${BRAND} · learn(); build(); repeat();`;
  }, [title]);
}
