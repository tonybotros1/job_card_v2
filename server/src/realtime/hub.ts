import type { ObjectId } from 'mongodb';
import type { WebSocket } from 'ws';

import type { AuthUser } from '../auth/tokens.js';

export interface CardChange {
  type: 'card';
  action: 'created' | 'updated' | 'deleted';
  id: string;
  branchId: string;
  /** Short text for the "new card" banner on other devices. */
  title?: string;
  by?: string;
}

interface Client {
  socket: WebSocket;
  user: AuthUser;
}

/**
 * Open connections of signed-in apps. A change to a card is sent to everyone
 * who may see that branch; clients then refresh what they show.
 */
class Hub {
  private readonly clients = new Set<Client>();

  add(socket: WebSocket, user: AuthUser): void {
    const client: Client = { socket, user };
    this.clients.add(client);
    socket.on('close', () => this.clients.delete(client));
    socket.on('error', () => this.clients.delete(client));
  }

  cardChanged(branchId: ObjectId, change: Omit<CardChange, 'type' | 'branchId'>): void {
    const message = JSON.stringify({ type: 'card', branchId: branchId.toHexString(), ...change } satisfies CardChange);
    for (const { socket, user } of this.clients) {
      const allowed = user.role === 'admin' || (user.branchId?.equals(branchId) ?? false);
      if (allowed && socket.readyState === socket.OPEN) socket.send(message);
    }
  }

  get size(): number {
    return this.clients.size;
  }
}

export const hub = new Hub();
