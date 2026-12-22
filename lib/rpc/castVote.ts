'use client';
import { getBrowserClient } from '@/lib/supabase/browser';
import { RpcError, extractCode } from './_shared';
import type { Session } from '@/lib/identity';

export async function castVote(args: { session: Session; cardId: string }): Promise<void> {
  const supabase = getBrowserClient();
  const { error } = await supabase.rpc('rb_cast_vote', {
    p_participant_id: args.session.participantId, p_token: args.session.token, p_card_id: args.cardId,
  });
  if (error) throw new RpcError(extractCode(error), error.message);
}
