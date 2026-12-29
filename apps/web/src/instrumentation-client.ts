/** Wie oft jemand in der App schon weiterging. Next meldet es beim Klick und nicht erst, wenn die Seite da ist (lib/finanzen.ts). */
export let weitergegangen = 0;
export function onRouterTransitionStart() { weitergegangen++; }
