// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { GoGame } from '@/lib/go-engine'

export interface ReplayPosition {
  fen: string
  previousFen: string | null
  /** The stone just played. Null at the start and after a pass. */
  lastMove: [number, number] | null
}

const ENTRY = /^([BW])\[(?:(\d+),(\d+)|pass)\]$/

/**
 * Every position of a game, the start first, for stepping through it once it
 * has ended. The record (see move-record.ts) is replayed from an empty board.
 * A record that breaks a rule, or that does not end on the stored stones, is
 * not this game's history, so it gives no replay at all.
 */
export function replayPositions(
  size: number,
  record: string,
  fen: string
): ReplayPosition[] {
  if (size !== 9 && size !== 13 && size !== 19) return []
  const entries = record.split(';').filter(Boolean)
  if (entries.length === 0) return []

  let board = new GoGame(size)
  const positions: ReplayPosition[] = [
    { fen: board.board, previousFen: null, lastMove: null },
  ]

  for (const entry of entries) {
    const match = ENTRY.exec(entry)
    if (!match) return []
    if ((match[1] === 'B') !== (board.turn === 'black')) return []

    const previousFen = board.board
    let lastMove: [number, number] | null = null
    if (match[2] === undefined) {
      board = board.pass()
    } else {
      lastMove = [Number(match[2]), Number(match[3])]
      if (lastMove[0] >= size || lastMove[1] >= size) return []
      try {
        board = board.place(lastMove[0], lastMove[1])
      } catch {
        return []
      }
    }
    positions.push({ fen: board.board, previousFen, lastMove })
  }

  // Stones only: the stored position's turn and pass count move on in
  // scoring, which the record does not show.
  const stones = (f: string) => f.split(' ')[0]
  if (stones(board.board) !== stones(fen)) return []
  return positions
}
