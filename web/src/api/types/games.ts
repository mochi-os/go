// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.

export function getOpponentName(game: Game, myIdentity: string): string {
  return game.identity === myIdentity ? game.opponent_name : game.identity_name
}

// A game in 'scoring' is waiting for both players to agree the count, or to
// play on. Listing it as completed told a player it was over while the board
// still asked them for an answer. The stats page counts by the same rule.
export function isLiveStatus(status: string): boolean {
  return status === 'active' || status === 'scoring'
}

export interface Game {
  id: string
  identity: string
  identity_name: string
  opponent: string
  opponent_name: string
  black: string
  board_size: number
  komi: number
  // 'scoring' is the agreement step after two passes: the score below is a
  // proposal, not a result, and the game is still live until both players
  // accept it. Either player can send it back to 'active' instead.
  status: 'active' | 'finished' | 'draw' | 'resigned' | 'scoring'
  winner: string | null
  // Only on the detail response; list rows never carry it.
  key?: string
  draw_offer: string | null
  // Identity of whoever has accepted the proposed score, or null.
  scoring: string | null
  score_black: number | null
  score_white: number | null
  fen: string
  previous_fen: string | null
  sgf: string
  captures_black: number
  captures_white: number
  updated: number
  created: number
}

/** Whose move it is, from the position the list row already carries. */
export function isMyTurn(game: Game, myIdentity: string): boolean {
  if (game.status !== 'active') return false
  const mine = game.black === myIdentity ? 'b' : 'w'
  return game.fen.split(' ')[1] === mine
}

type MessageType = 'message' | 'move' | 'system'

export interface GameMessage {
  id: string
  game: string
  member: string
  name: string
  body: string
  type: MessageType
  // For type 'system': the event kind (resign / draw_offer / draw_accept /
  // draw_decline / score_accept / score_agreed / score_resume); for type
  // 'move': 'pass' on a pass. Used to render localised text. Empty/absent on
  // legacy rows, which fall back to `body`.
  event?: string
  created: number
}

export interface GameViewResponse {
  game: Game
  identity: string
}

export interface GetGamesResponse {
  games: Game[]
}

export interface GetMessagesResponse {
  messages: GameMessage[]
  more?: boolean
  // Opaque "<created>:<id>" - created alone is not unique, so a
  // created-only cursor dropped rows sharing the page boundary's second.
  cursor?: string
}

export interface CreateGameResponse {
  id: string
  black: string
}

interface NewGameFriend {
  class: string
  id: string
  identity: string
  name: string
}

export interface GetNewGameResponse {
  friends: NewGameFriend[]
}

export interface SendMessageRequest {
  body: string
}

export interface SendMessageResponse {
  id: string
}

export interface MoveRequest {
  fen: string
  previous_fen?: string
  sgf: string
  captures_black: number
  captures_white: number
  move_label: string
}

export interface PassRequest {
  fen: string
  sgf: string
  status?: string
  winner?: string
  score_black?: number
  score_white?: number
}

export interface MoveResponse {
  id: string
}

export interface ResignResponse {
  success: boolean
}

export interface DeleteResponse {
  success: boolean
}

export interface DrawOfferResponse {
  success: boolean
}
