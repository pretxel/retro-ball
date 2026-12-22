import type { Database } from '@/lib/supabase/types';

export type Room = Database['public']['Tables']['rb_rooms']['Row'];
export type Participant = Database['public']['Tables']['rb_participants']['Row'];
export type Card = Database['public']['Tables']['rb_cards']['Row'];
export type Vote = Database['public']['Tables']['rb_votes']['Row'];

export type RoomState = {
  room: Room | null;
  participants: Participant[];
  cards: Card[];
  votes: Vote[];
};

export const initialState: RoomState = {
  room: null,
  participants: [],
  cards: [],
  votes: [],
};

export type RoomEvent =
  | { kind: 'snapshot'; room: Room; participants: Participant[]; cards: Card[]; votes: Vote[] }
  | { kind: 'card_insert'; card: Card }
  | { kind: 'card_update'; card: Card };

export function reducer(s: RoomState, e: RoomEvent): RoomState {
  switch (e.kind) {
    case 'snapshot':
      return { room: e.room, participants: e.participants, cards: e.cards, votes: e.votes };
    case 'card_insert':
      return s.cards.find((c) => c.id === e.card.id) ? s : { ...s, cards: [...s.cards, e.card] };
    case 'card_update':
      return { ...s, cards: s.cards.map((c) => (c.id === e.card.id ? e.card : c)) };
  }
}
