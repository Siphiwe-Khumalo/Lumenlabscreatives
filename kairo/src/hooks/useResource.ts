import { useEffect, useState } from 'react';

/**
 * Minimal data-loading hook with an in-memory cache keyed by `key`.
 * Cached results render instantly when a visitor navigates back.
 * (Phase 3 can swap this for a library such as TanStack Query.)
 */
type State<T> =
  | { status: 'loading'; data: undefined; error: undefined }
  | { status: 'success'; data: T; error: undefined }
  | { status: 'error'; data: undefined; error: Error };

const cache = new Map<string, unknown>();

export function useResource<T>(key: string, load: () => Promise<T>): State<T> & { retry: () => void } {
  const [attempt, setAttempt] = useState(0);
  const [state, setState] = useState<State<T>>(() =>
    cache.has(key)
      ? { status: 'success', data: cache.get(key) as T, error: undefined }
      : { status: 'loading', data: undefined, error: undefined },
  );

  useEffect(() => {
    if (cache.has(key)) {
      setState({ status: 'success', data: cache.get(key) as T, error: undefined });
      return;
    }
    let active = true;
    setState({ status: 'loading', data: undefined, error: undefined });
    load().then(
      (data) => {
        cache.set(key, data);
        if (active) setState({ status: 'success', data, error: undefined });
      },
      (error: unknown) => {
        if (active) setState({ status: 'error', data: undefined, error: error instanceof Error ? error : new Error(String(error)) });
      },
    );
    return () => {
      active = false;
    };
    // `load` is intentionally excluded: callers pass inline closures; `key` identifies the request.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, attempt]);

  return { ...state, retry: () => setAttempt((n) => n + 1) };
}
