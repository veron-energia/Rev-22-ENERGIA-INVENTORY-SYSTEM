/**
 * Does this browser hold a sign-in? supabase-js keeps it in the browser's
 * storage under "sb-<project>-auth-token". Only a hint for what to fetch
 * first: whether the sign-in still counts is for AuthContext and the server.
 */
export function holdsSignIn(win: Window = window): boolean {
  try {
    return Object.keys(win.localStorage).some(key => /^sb-.+-auth-token$/.test(key));
  } catch {
    return false;   // storage switched off
  }
}
