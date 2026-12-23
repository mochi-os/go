// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { describe, expect, it } from 'vitest'
import { isMyTurn, type Game } from './games'

function game(fields: Partial<Game>): Game {
  return {
    status: 'active',
    black: 'me',
    fen: '........./........./........./........./........./........./........./........./......... b 0 0 - 0',
    ...fields,
  } as Game
}

describe('isMyTurn', () => {
  it('follows the side to move in the position', () => {
    expect(isMyTurn(game({}), 'me')).toBe(true)
    expect(isMyTurn(game({}), 'them')).toBe(false)
    const replied = game({
      fen: '........./........./........./........./........./........./........./........./......... w 0 0 - 0',
    })
    expect(isMyTurn(replied, 'me')).toBe(false)
    expect(isMyTurn(replied, 'them')).toBe(true)
  })

  it('is nobody’s turn once the game is not being played', () => {
    expect(isMyTurn(game({ status: 'scoring' }), 'me')).toBe(false)
  })
})
