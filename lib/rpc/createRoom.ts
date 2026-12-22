'use server';
import { cookies } from 'next/headers';
import { getServerClient } from '@/lib/supabase/server';
import { COOKIE_NAME, serializeSession, sessionCookieOptions } from '@/lib/identity';

export type ActionResult = { ok: true; redirectTo: string } | { ok: false; code: string };

export async function createRoomAction(_prev: ActionResult | null, formData: FormData): Promise<ActionResult> {
  const displayName = String(formData.get('displayName') ?? '').trim();
  if (!displayName) return { ok: false, code: 'display_name_required' };
  const supabase = await getServerClient();
  const { data, error } = await supabase.rpc('rb_create_room', { p_display_name: displayName });
  if (error || !data?.[0]) return { ok: false, code: error?.message ?? 'create_failed' };
  const { code, participant_id, participant_token } = data[0];
  const c = await cookies();
  c.set(
    COOKIE_NAME,
    serializeSession({ participantId: participant_id, token: participant_token }),
    sessionCookieOptions(code),
  );
  return { ok: true, redirectTo: `/r/${code}` };
}
