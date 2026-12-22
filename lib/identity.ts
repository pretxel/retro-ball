export const COOKIE_NAME = 'retroball_pid';

/**
 * A participant's session. The id is public (it appears in cards and votes);
 * the token is the secret that proves ownership of it. Never log the token or
 * put it in a URL.
 */
export type Session = { participantId: string; token: string };

const SESSION_PATTERN = /^([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\.([0-9a-f]{64})$/;

export function serializeSession({ participantId, token }: Session): string {
  return `${participantId}.${token}`;
}

/** Returns null for anything malformed, including cookies that hold only an id. */
export function parseSession(value: string | null | undefined): Session | null {
  const match = value?.match(SESSION_PATTERN);
  return match ? { participantId: match[1], token: match[2] } : null;
}

export function sessionCookieOptions(code: string) {
  return {
    path: `/r/${code}`,
    httpOnly: true,
    sameSite: 'lax',
    secure: true,
    maxAge: 60 * 60 * 48, // 48h: room TTL is 24h, leeway covers reconnect
  } as const;
}
