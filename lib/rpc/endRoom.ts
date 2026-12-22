'use client';
import { getBrowserClient } from '@/lib/supabase/browser';
import { RpcError, extractCode } from './_shared';
import type { Session } from '@/lib/identity';

export async function endRoom(args: { session: Session }): Promise<void> {
  const supabase = getBrowserClient();
  const { error } = await supabase.rpc('rb_end_room', { p_participant_id: args.session.participantId, p_token: args.session.token });
  if (error) throw new RpcError(extractCode(error), error.message);
}
