import { beforeEach, describe, expect, it, vi } from 'vitest';
import { act, renderHook, waitFor } from '@testing-library/react';
import { useRoomChannel } from '@/lib/realtime/useRoomChannel';
import { useRoomStore } from '@/lib/realtime/store';

const { rpc, handlers, removeChannel } = vi.hoisted(() => ({
  rpc: vi.fn(),
  removeChannel: vi.fn(),
  handlers: {} as { changed: () => void; status: () => void },
}));
vi.mock('@/lib/supabase/browser', () => ({
  getBrowserClient: () => {
    const channel = {
      on: (_type: string, _filter: unknown, cb: () => void) => { handlers.changed = cb; return channel; },
      subscribe: (cb: () => void) => { handlers.status = cb; return channel; },
    };
    return { rpc, removeChannel, channel: () => channel };
  },
}));

const session = { participantId: 'p1', token: 't1' };
const snapshot = (code: string) => ({
  data: [{ room: { id: 'r', code }, participants: [], cards: [], votes: [] }],
  error: null,
});

describe('useRoomChannel', () => {
  beforeEach(() => {
    rpc.mockReset();
    useRoomStore.getState().reset();
  });

  it('reads the room with the session token and re-reads on a change signal', async () => {
    rpc.mockResolvedValueOnce(snapshot('one')).mockResolvedValue(snapshot('two'));
    renderHook(() => useRoomChannel('r', session));
    await waitFor(() => expect(useRoomStore.getState().room?.code).toBe('one'));
    expect(rpc).toHaveBeenCalledWith('rb_get_room_state', { p_participant_id: 'p1', p_token: 't1' });

    act(() => handlers.changed());
    await waitFor(() => expect(useRoomStore.getState().room?.code).toBe('two'));
  });

  it('collapses signals received during a read into one more read', async () => {
    let finish!: (v: unknown) => void;
    rpc.mockReturnValueOnce(new Promise((r) => { finish = r; })).mockResolvedValue(snapshot('latest'));
    renderHook(() => useRoomChannel('r', session));
    handlers.changed();
    handlers.changed();
    handlers.changed();
    expect(rpc).toHaveBeenCalledTimes(1);

    await act(async () => finish(snapshot('old')));
    await waitFor(() => expect(useRoomStore.getState().room?.code).toBe('latest'));
    expect(rpc).toHaveBeenCalledTimes(2);
  });
});
