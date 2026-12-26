import { supabase } from './supabase';

/**
 * Several reads in one request (571).
 *
 * The database stands in Tokyo, so a page that asks many small questions
 * mostly waits for the road. A combined function answers them together, as
 * `{ part: { data, error } }`: each part gives exactly what its own read gives,
 * with the rights of whoever asks, and a part that fails leaves the others
 * alone.
 *
 * Every part also names its own read, the request the page made before. Those
 * go out, side by side, only where the database does not have the function
 * (571 not in yet, or taken out again), which is remembered until the app is
 * loaded again. A timeout, a server error or a lost connection is not that:
 * then every part says the error, and the page does what it does when its
 * reads fail.
 */
export type PartAnswer = { data: any; error: any };
/** One part's own read: a supabase query, or a promise of its answer. */
export type OwnRead = () => PromiseLike<{ data: any; error?: any }>;
export type OwnReads<P extends string> = Record<P, OwnRead>;
export type PartReads<P extends string> = Record<P, Promise<PartAnswer>>;

const absent = new Set<string>();
/** PostgREST's word, and Postgres's own, for a function that is not there. */
const isAbsent = (error: any) => error?.code === 'PGRST202' || error?.code === '42883';

/** supabase-js asks a table read again by itself after a lost connection, a 503
 *  or a 520; a combined read stands for table reads and is asked again alike. */
const ASK_AGAIN = [0, 503, 520];
const PAUSES = [1000, 2000, 4000];
async function ask(fn: string, args: Record<string, unknown>, again: boolean): Promise<any> {
  for (let n = 0; ; n++) {
    const answer: any = await supabase.rpc(fn, args);
    if (!again || !answer.error || n === PAUSES.length || !ASK_AGAIN.includes(answer.status)) return answer;
    await new Promise(resolve => setTimeout(resolve, PAUSES[n]));
  }
}

/** A read as `{ data, error }` whatever happens: it never throws. */
export async function settle(read: OwnRead): Promise<PartAnswer> {
  try {
    const { data, error } = await read();
    return { data: data ?? null, error: error ?? null };
  } catch (error) { return { data: null, error }; }
}

/** What `fn` answers, or null where the database does not have it. */
async function ifThere(fn: string, args: Record<string, unknown>, again: boolean): Promise<PartAnswer | null> {
  if (absent.has(fn)) return null;
  const answer = await settle(() => ask(fn, args, again));
  if (!isAbsent(answer.error)) return answer;
  absent.add(fn);
  return null;
}

/** A function of 571 that answers one question, or the read it stands for. */
export const askOr = async (fn: string, args: Record<string, unknown>, own: OwnRead): Promise<PartAnswer> =>
  await ifThere(fn, args, true) ?? settle(own);

/** One read for every part that builds on it, sent when the first of them asks. */
export function once(read: OwnRead): () => Promise<PartAnswer> {
  let sent: Promise<PartAnswer> | null = null;
  return () => (sent ??= settle(read));
}

/** A part this version of the function does not know yet is read by itself. */
const answered = (part: any) => !!part && typeof part === 'object' && !isAbsent(part.error)
  && !(part.error?.code === '22023' && String(part.error.message).startsWith('Unknown part'));

/**
 * Ask `fn` for these parts, and answer a promise for each. None of them ever
 * rejects. `named: false` for a function that always gives all its parts;
 * `again: false` where the page has always shown the first failure at once.
 */
export function readParts<P extends string>(fn: string, args: Record<string, unknown>, own: OwnReads<P>,
  { named = true, again = true }: { named?: boolean; again?: boolean } = {}): PartReads<P> {
  const names = Object.keys(own) as P[];
  const whole = ifThere(fn, named ? { ...args, p_parts: names } : args, again);
  return Object.fromEntries(names.map(name => [name, whole.then(answer => {
    if (answer?.error) return { data: null, error: answer.error };
    const part = answer?.data?.[name];
    return answered(part) ? { data: part.data ?? null, error: part.error ?? null } : settle(own[name]);
  })])) as PartReads<P>;
}

/** Wait for all of these parts. */
export async function allParts<P extends string>(reads: PartReads<P>): Promise<Record<P, PartAnswer>> {
  const answers = {} as Record<P, PartAnswer>;
  for (const name of Object.keys(reads) as P[]) answers[name] = await reads[name];
  return answers;
}

/** PostgREST's and Postgres's word for a table that is not there. */
const NO_TABLE = ['PGRST205', '42P01'];
/** Whether one of these could not be read. What this database does not have is
 *  not that: there is nothing of it to read. */
export const anyUnread = (answers: Record<string, PartAnswer>) =>
  Object.values(answers).some(({ error }) => error && !isAbsent(error) && !NO_TABLE.includes(error.code));

/** For tests: forget which functions the database did not have. */
export const forgetAbsent = () => absent.clear();
