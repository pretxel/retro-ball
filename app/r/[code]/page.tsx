import { cookies } from 'next/headers';
import { redirect } from 'next/navigation';
import { getServerClient } from '@/lib/supabase/server';
import { COOKIE_NAME, parseSession } from '@/lib/identity';
import { extractCode } from '@/lib/rpc/_shared';
import { Board } from '@/components/board/Board';

export default async function BoardPage({ params }: { params: Promise<{ code: string }> }) {
  const { code } = await params;
  const c = await cookies();
  const session = parseSession(c.get(COOKIE_NAME)?.value);
  if (!session) redirect(`/r/${code}/join`);

  const supabase = await getServerClient();
  const { data: roomId, error } = await supabase.rpc('rb_resolve_room', {
    p_code: code,
    p_participant_id: session.participantId,
    p_token: session.token,
  });
  if (error && extractCode(error) === 'not_in_room') redirect(`/r/${code}/join`);
  if (error || !roomId) redirect('/');

  // The cookie is httpOnly, but its owner's browser calls the RPCs directly and
  // so needs the token. It is only ever rendered into that participant's page.
  return <Board roomId={roomId} session={session} />;
}
