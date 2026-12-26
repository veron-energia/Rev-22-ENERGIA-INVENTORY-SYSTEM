import { defineConfig, type Plugin, type Rollup } from 'vite';
import react from '@vitejs/plugin-react';

/**
 * The first thing the app asks for is the account of whoever is signed in, from
 * the database's own address. This hint in index.html opens that connection
 * while the app's file is still on its way (571).
 */
const openDataConnection = (): Plugin => {
  let address = '';
  return {
    name: 'energia-open-data-connection',
    configResolved(config) { address = config.env.VITE_SUPABASE_URL ?? ''; },
    transformIndexHtml() {
      let origin: string;
      try { origin = new URL(address).origin; } catch { return []; }   // no address set: no hint
      return [{ tag: 'link', attrs: { rel: 'preconnect', href: origin, crossorigin: true }, injectTo: 'head' }];
    },
  };
};

/**
 * Which file a module goes into (571). A file's name carries a hash of what is in
 * it, and a page's file holds the names of the files it imports. With everything the
 * app starts with in one file, which also names every page, each release gave nearly
 * every file a new name and each device fetched the whole app again. So main.tsx and
 * App.tsx stand alone, and nothing imports from them: a release brings new names only
 * for what changed and for the pages (below), and the rest is still in the browser
 * ("not changed", no download).
 *
 * - vendor: the libraries the app starts with;
 * - icons: all icons, about 0.4 KB each, which were a file each;
 * - shell: the app's own code it starts with, and the pages share;
 * - survey-links: what a survey's window shares with the Health Surveys page. Left in
 *   the page's file, it would have the window ask for that file, whose name changes.
 */
const START = /\/(index\.html|src\/main\.tsx|src\/App\.tsx)$/;
const fileOf = (): Rollup.GetManualChunk => {
  let started: Set<string> | null = null;
  return (id, { getModuleIds, getModuleInfo }) => {
    if (id.includes('/node_modules/lucide-react/')) return 'icons';
    if (id.endsWith('/src/lib/survey/links.mjs')) return 'survey-links';
    if (id.endsWith('.css') || START.test(id)) return undefined;
    if (!started) {
      started = new Set();
      const reach = (from: string) => {
        if (started!.has(from)) return;
        started!.add(from);
        getModuleInfo(from)?.importedIds.forEach(reach);
      };
      Array.from(getModuleIds()).filter(each => START.test(each)).forEach(reach);
    }
    if (!started.has(id)) return undefined;
    return id.startsWith('\0') || id.includes('/node_modules/') ? 'vendor' : 'shell';
  };
};

/**
 * Every release gives every page's file a new name, changed or not (571). A tab that
 * was open before it finds the next page it opens for the first time gone, and loads
 * afresh (lib/staleChunks): so it did before 571, when every name was new. With names
 * by content alone it would stay on the old version until it meets a page that
 * changed. What the pages share, the libraries and the parts fetched on demand keep
 * their names unless they changed.
 */
const release = process.env.VERCEL_GIT_COMMIT_SHA?.slice(0, 7) || Date.now().toString(36);
const isPage = (id: string) => id.includes('/src/pages/');

export default defineConfig({
  plugins: [react(), openDataConnection()],
  server: { port: 3000 },
  build: { rollupOptions: { output: {
    manualChunks: fileOf(),
    chunkFileNames: file => `assets/[name]-[hash]${file.moduleIds.some(isPage) ? `-${release}` : ''}.js`,
  } } },
});
