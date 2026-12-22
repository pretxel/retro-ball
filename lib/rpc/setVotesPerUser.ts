'use client';
import { getBrowserClient } from '@/lib/supabase/browser';
import { RpcError, extractCode } from './_shared';
import type { Session } from '@/lib/identity';

export async function setVotesPerUser(args: { session: Session; n: number }): Promise<void> {
  const supabase = getBrowserClient();
  const { error } = await supabase.rpc('rb_set_votes_per_user', {
    p_participant_id: args.session.participantId, p_token: args.session.token, p_n: args.n,
  });
  if (error) throw new RpcError(extractCode(error), error.message);
}
