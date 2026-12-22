'use client';
import { getBrowserClient } from '@/lib/supabase/browser';
import { RpcError, extractCode } from './_shared';
import type { Session } from '@/lib/identity';

export async function startTimer(args: { session: Session; seconds: number }): Promise<void> {
  const supabase = getBrowserClient();
  const { error } = await supabase.rpc('rb_start_timer', {
    p_participant_id: args.session.participantId, p_token: args.session.token, p_seconds: args.seconds,
  });
  if (error) throw new RpcError(extractCode(error), error.message);
}
