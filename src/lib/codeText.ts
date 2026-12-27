// What a secret code on stream says, the same on the «Codul secret» piece and on «Scena de mobil»: the header
// (which kind) and the line under the code (what it gives; owner, 20 Dec 2026).
export interface OverlayCode { code: string; sponsor: string | null; expires_at: string; screen_secs?: number | null; kind?: 'spin' | 'points' }

export const codeHead = (c: OverlayCode): string =>
  `COD SECRET · ${c.kind === 'points' ? `PUNCTE${c.sponsor ? ` ${c.sponsor.toUpperCase()}` : ''}` : 'ROTIRE BONUS'}`;
export const codeGives = (c: OverlayCode): string => (c.kind === 'points' ? '+1 intrare tombolă' : '+1 roată gratis');
/** Two codes can share a word (the automatic ASUS ones repeat): told apart by text + end time. */
export const codeKey = (c: OverlayCode): string => `${c.code}|${c.expires_at}`;
