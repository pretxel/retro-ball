import { describe, it, expect } from 'vitest';
import { parseSession, serializeSession, sessionCookieOptions } from '@/lib/identity';

const session = { participantId: '11111111-1111-1111-1111-111111111111', token: 'ab'.repeat(32) };

describe('session cookie', () => {
  it('round-trips a session', () => {
    expect(parseSession(serializeSession(session))).toEqual(session);
  });

  it.each([
    ['missing', undefined],
    ['empty', ''],
    ['an id without a token', session.participantId],
    ['an empty token', `${session.participantId}.`],
    ['a truncated token', `${session.participantId}.abcd`],
    ['a malformed id', `nope.${session.token}`],
  ])('rejects a cookie that is %s', (_label, value) => {
    expect(parseSession(value)).toBeNull();
  });

  it('scopes the cookie to the room and hides it from scripts', () => {
    expect(sessionCookieOptions('123456')).toMatchObject({
      path: '/r/123456', httpOnly: true, secure: true, sameSite: 'lax',
    });
  });
});
