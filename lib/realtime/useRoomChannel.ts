'use client';
import { useEffect } from 'react';
import type { Session } from '@/lib/identity';
import { extractCode } from '@/lib/rpc/_shared';
import { getBrowserClient } from '@/lib/supabase/browser';
import { useRoomStore } from './store';
import type { Card, Participant, Room, Vote } from './reducer';

const RETRY_MS = 2000;

/**
 * Keeps the store in sync with the room. The channel only says that something
 * changed; the data always comes from rb_get_room_state, which checks the
 * session and applies anonymous mode.
 */
export function useRoomChannel(roomId: string, { participantId, token }: Session) {
  const dispatch = useRoomStore((s) => s.dispatch);

  useEffect(() => {
    const supabase = getBrowserClient();

    let cancelled = false;
    let inFlight = false;
    let stale = false;
    let retry: ReturnType<typeof setTimeout> | undefined;

    // One request at a time, so an older snapshot can never overwrite a newer
    // one. Signals that arrive meanwhile collapse into a single re-read.
    async function refresh() {
      if (cancelled) return;
      if (inFlight) {
        stale = true;
        return;
      }
      clearTimeout(retry);
      inFlight = true;
      stale = false;
      const { data, error } = await supabase.rpc('rb_get_room_state', {
        p_participant_id: participantId,
        p_token: token,
      });
      inFlight = false;
      if (cancelled) return;
      const row = data?.[0];
      if (row?.room) {
        dispatch({
          kind: 'snapshot',
          room: row.room as Room,
          participants: (row.participants as Participant[]) ?? [],
          cards: (row.cards as Card[]) ?? [],
          votes: (row.votes as Vote[]) ?? [],
        });
      }
      if (stale) void refresh();
      else if (error && extractCode(error) !== 'not_in_room') retry = setTimeout(refresh, RETRY_MS);
    }

    void refresh();

    const channel = supabase
      .channel(`room:${roomId}`)
      .on('broadcast', { event: 'changed' }, () => void refresh())
      // Every status change, including (re)subscribing, may follow missed signals.
      .subscribe(() => void refresh());

    return () => {
      cancelled = true;
      clearTimeout(retry);
      supabase.removeChannel(channel);
    };
  }, [roomId, participantId, token, dispatch]);
}
