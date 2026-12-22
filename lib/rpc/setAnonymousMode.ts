'use client';
import { getBrowserClient } from '@/lib/supabase/browser';
import { RpcError, extractCode } from './_shared';
import type { Session } from '@/lib/identity';

export async function setAnonymousMode(args: { session: Session; on: boolean }): Promise<void> {
  const supabase = getBrowserClient();
  const { error } = await supabase.rpc('rb_set_anonymous_mode', {
    p_participant_id: args.session.participantId, p_token: args.session.token, p_on: args.on,
  });
  if (error) throw new RpcError(extractCode(error), error.message);
}
