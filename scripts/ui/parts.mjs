// The files the app fetches on demand (571, src/lib/onDemand), fetched through the
// test as by a browser with a long memory. What import() has answered for an address
// it answers again for as long as the page is open, "cannot be had" too: Chrome did
// that for years, newer ones ask again. The app must work in both, and here only a
// new address reaches the server after a failure.
//
// parts.hold(name) keeps a file on its way, parts.break(name) takes it off the server,
// parts.asked lists what the server was asked for ('again': under another address),
// and parts.newPage() forgets, as a page opened afresh does. A name is the last word
// of the import.
import { readFile } from 'node:fs/promises';

export function partsThroughTheTest() {
  const how = new Map(), asked = [], memory = new Map(), files = new Map();
  const answer = (name, query = '') => {
    const address = `https://energia.invalid/assets/${name}.js${query}`;
    if (!memory.has(address)) {
      asked.push(query ? `${name} again` : name);
      memory.set(address, (how.get(name) ?? (fetchIt => fetchIt()))(files.get(name), address));
    }
    return memory.get(address);
  };
  globalThis.__part = (path, fetchIt) => {
    const name = path.split('/').at(-1);
    files.set(name, fetchIt);
    return answer(name);
  };
  globalThis.__partAt = address => answer(...address.match(/^https:\/\/energia\.invalid\/assets\/(.+)\.js(\?.+)$/).slice(1));
  return {
    asked,
    newPage: () => memory.clear(),
    /** An esbuild plugin. */
    plugin: { name: 'parts through the test', setup(b) {
      b.onLoad({ filter: /\/src\/.*\.tsx?$/ }, async ({ path }) => {
        const text = await readFile(path, 'utf8');
        if (!/onDemand[<(]/.test(text)) return undefined;
        return { loader: path.endsWith('x') ? 'tsx' : 'ts', contents: text
          .replace(/import\('([^']+)'\)/g, "globalThis.__part('$1', () => import('$1'))")
          .replace('import(/* @vite-ignore */', 'globalThis.__partAt(') };
      });
    } },
    /** Keep it on its way until the answer is called. */
    hold(name) {
      let come; const there = new Promise(done => { come = done; });
      how.set(name, async fetchIt => { await there; return fetchIt(); });
      return come;
    },
    /** It cannot be had, until the answer is called. */
    break(name) {
      how.set(name, async (_, address) => { throw new TypeError(`Failed to fetch dynamically imported module: ${address}`); });
      return () => { how.delete(name); };
    },
  };
}
