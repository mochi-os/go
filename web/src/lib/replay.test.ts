// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { describe, it, expect } from 'vitest'
import { GoGame } from './go-engine'
import { replayPositions } from './replay'

function played(size: 9 | 13 | 19, moves: ([number, number] | 'pass')[]) {
  let game = new GoGame(size)
  const record: string[] = []
  for (const move of moves) {
    const color = game.turn === 'black' ? 'B' : 'W'
    if (move === 'pass') {
      game = game.pass()
      record.push(`${color}[pass]`)
    } else {
      game = game.place(move[0], move[1])
      record.push(`${color}[${move[0]},${move[1]}]`)
    }
  }
  return { record: record.join(';'), fen: game.board }
}

describe('replayPositions', () => {
  it('gives the empty board and the position after every move', () => {
    const { record, fen } = played(9, [[2, 2], [6, 6], 'pass', [4, 4]])
    const positions = replayPositions(9, record, fen)

    expect(positions).toHaveLength(5)
    expect(positions[0]).toEqual({
      fen: new GoGame(9).board,
      previousFen: null,
      lastMove: null,
    })
    expect(positions[1].lastMove).toEqual([2, 2])
    expect(positions[3].lastMove).toBeNull()
    expect(positions[4].fen).toBe(fen)
    expect(positions[4].previousFen).toBe(positions[3].fen)
  })

  it('replays a capture', () => {
    // Black surrounds the white stone at 1,1 and takes it.
    const { record, fen } = played(9, [
      [0, 1],
      [1, 1],
      [1, 0],
      [8, 8],
      [1, 2],
      [8, 7],
      [2, 1],
    ])
    const positions = replayPositions(9, record, fen)
    expect(positions).toHaveLength(8)
    expect(new GoGame(9, positions[7].fen).getStone(1, 1)).toBe('.')
  })

  it('offers nothing for a record that ends on other stones', () => {
    const { record } = played(9, [[2, 2]])
    const { fen } = played(9, [[3, 3]])
    expect(replayPositions(9, record, fen)).toEqual([])
  })

  it('offers nothing for a record that breaks a rule', () => {
    const { fen } = played(9, [[2, 2]])
    expect(replayPositions(9, 'W[2,2]', fen)).toEqual([])
    expect(replayPositions(9, 'B[2,2];W[2,2]', fen)).toEqual([])
    expect(replayPositions(9, 'B[9,9]', fen)).toEqual([])
    expect(replayPositions(9, 'B[two]', fen)).toEqual([])
  })

  it('offers nothing without moves or for a size go has no board for', () => {
    expect(replayPositions(9, '', new GoGame(9).board)).toEqual([])
    expect(replayPositions(7, 'B[1,1]', new GoGame(9).board)).toEqual([])
  })
})
