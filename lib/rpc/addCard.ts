'use client';
import { getBrowserClient } from '@/lib/supabase/browser';
import { RpcError, extractCode } from './_shared';
import type { Session } from '@/lib/identity';
import type { Card } from '@/lib/realtime/reducer';

export { RpcError };

export async function addCard(args: {
  session: Session; columnKey: 'mad' | 'sad' | 'glad'; body: string;
}): Promise<Card> {
  const supabase = getBrowserClient();
  const { data, error } = await supabase.rpc('rb_add_card', {
    p_participant_id: args.session.participantId, p_token: args.session.token,
    p_column_key: args.columnKey,
    p_body: args.body,
  });
  if (error) throw new RpcError(extractCode(error), error.message);
  return data as Card;
}
