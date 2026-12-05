import { useCallback, useEffect, useRef } from 'react';

const FLASH_INTERVAL_MS = 1000;

const alertTitle = (count) => `(${count}) New message${count === 1 ? '' : 's'}`;

// Flashes the browser tab title to signal new activity while the tab is in the background.
//
// Returns `notify`: call it for each new item (e.g. an incoming chat message). It does nothing
// while the tab is visible. While hidden, it bumps an unread count and alternates the tab title
// between "(N) New message(s)" and the page's own title. Coming back to the tab, or unmounting the
// component, stops the flashing, clears the count and restores the original title.
//
// Browsers throttle timers in background tabs, so after a few minutes hidden the alternation can
// slow down; the title still updates with the new count as each item arrives.
export function useTabTitleNotifier() {
  const countRef = useRef(0);
  const originalTitleRef = useRef(null);
  const intervalRef = useRef(null);

  const stop = useCallback(() => {
    if (intervalRef.current) {
      clearInterval(intervalRef.current);
      intervalRef.current = null;
    }
    if (originalTitleRef.current !== null) {
      document.title = originalTitleRef.current;
      originalTitleRef.current = null;
    }
    countRef.current = 0;
  }, []);

  const notify = useCallback(() => {
    if (!document.hidden) return;

    countRef.current += 1;
    if (originalTitleRef.current === null) {
      originalTitleRef.current = document.title;
    }
    document.title = alertTitle(countRef.current);

    if (!intervalRef.current) {
      intervalRef.current = setInterval(() => {
        document.title = document.title === originalTitleRef.current
          ? alertTitle(countRef.current)
          : originalTitleRef.current;
      }, FLASH_INTERVAL_MS);
    }
  }, []);

  useEffect(() => {
    const handleVisibilityChange = () => {
      if (!document.hidden) stop();
    };

    document.addEventListener('visibilitychange', handleVisibilityChange);
    return () => {
      document.removeEventListener('visibilitychange', handleVisibilityChange);
      stop();
    };
  }, [stop]);

  return notify;
}

export default useTabTitleNotifier;
