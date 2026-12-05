export const HISTORY_FAST_INTERVAL = 60 * 1000;
export const HISTORY_FAST_THRESHOLD = 5 * 60 * 1000;
export const COLLAB_ACCESS_RECHECK_CHANNEL = 'collab:access-recheck';
export const LIVE_READ_TIMEOUT_MS = 3000;

// A save that drops a page below SHRINK_GUARD_RATIO of its text, when it had
// at least SHRINK_GUARD_MIN_CHARS, snapshots the previous version to history.
export const SHRINK_GUARD_MIN_CHARS = 1000;
export const SHRINK_GUARD_RATIO = 0.5;
