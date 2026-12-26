/**
 * A part of the app that only some presses need, in a file of its own (571):
 * the spreadsheet writer, the PDF of a copy, the world's phone numbers. The
 * page does not wait for it.
 *
 * load() fetches it when it is first asked for. `ready` is it, once it is here,
 * for a press that may not wait (a phone opens its share sheet only while the
 * tap counts). A fetch that fails is tried once more and then said where it was
 * needed. The page is not reloaded for it, as it is for the file of a page
 * (lib/staleChunks): what is typed on it stays.
 */
export interface OnDemand<T> { load: () => Promise<T>; readonly ready: T | undefined }

/** Only where nothing typed is lost by a reload; a form has words of its own (components/partOnDemand). */
export const PART_NOT_LOADED = 'A part of the app could not be loaded. Check the connection, reload the page and try again.';

let out = 0;
/** Is such a file on its way? Its failure is not one of a page's file. */
export const fetchingOnDemand = () => out > 0;

let again = 0;
/**
 * The second try. A browser may go on answering a failed import() from its memory
 * for as long as the page is open, as Chrome did for years; the same file under
 * another address is asked for anew. Its message names the file. Safari's names
 * none, and Safari asks again by itself. `fetchIt` answers with the file's own
 * exports, so either way it is the same part.
 */
const onceMore = <T>(fetchIt: () => Promise<T>) => (error: unknown): Promise<T> => {
  const [file] = /https?:\/\/[^\s?]+\.js\b/.exec(String((error as { message?: unknown } | null)?.message ?? '')) ?? [];
  if (!file) return fetchIt();
  const address = `${file}?again=${again += 1}`;
  return import(/* @vite-ignore */ address);
};

/** `fetchIt` is one import(): the part is what that file exports, or some of it. */
export function onDemand<T>(fetchIt: () => Promise<T>): OnDemand<T> {
  let ready: T | undefined;
  let coming: Promise<T> | null = null;
  const fetchTwice = async (): Promise<T> => {
    out += 1;
    try {
      return ready = await fetchIt().catch(onceMore(fetchIt));
    } catch {
      throw new Error(PART_NOT_LOADED);
    } finally { out -= 1; coming = null; }
  };
  return {
    load: () => (ready ? Promise.resolve(ready) : coming ??= fetchTwice()),
    get ready() { return ready; },
  };
}

/** Fetch it once the browser has nothing else to do, for what is likely to be pressed next. */
export function fetchWhenIdle(part: OnDemand<unknown>): () => void {
  const fetchIt = () => { part.load().catch(() => undefined); };   // said when it is needed
  if (part.ready) return () => undefined;
  if (typeof window.requestIdleCallback === 'function') {
    const id = window.requestIdleCallback(fetchIt, { timeout: 5000 });
    return () => window.cancelIdleCallback(id);
  }
  const id = setTimeout(fetchIt, 1500);   // Safari
  return () => clearTimeout(id);
}
