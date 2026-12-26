import { onDemand } from './onDemand';

/** The library that writes an Excel file: fetched when something is exported (571). */
export const spreadsheets = onDemand(async () => {
  const { utils, writeFile } = await import('xlsx');   // named here, so the build leaves out what nothing uses
  return { utils, writeFile };
});
export type Spreadsheets = NonNullable<typeof spreadsheets.ready>;
