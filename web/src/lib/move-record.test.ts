// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { describe, it, expect } from 'vitest'
import { lastStone, moveCoordinates } from './move-record'

describe('moveCoordinates', () => {
  it('writes each stone as the board labels it, and a pass as null', () => {
    // Row 0 is the top row, so on a 9×9 board it reads as row 9.
    expect(moveCoordinates('B[0,0];W[8,8];B[pass];W[4,8]', 9)).toEqual([
      'A9',
      'J1',
      null,
      'J5',
    ])
  })

  it('leaves out entries it does not recognise or that fall off the board', () => {
    expect(moveCoordinates('B[1,1];junk;W[9,9]', 9)).toEqual(['B8'])
    expect(moveCoordinates('', 9)).toEqual([])
  })
})

describe('lastStone', () => {
  it('reads the last stone, and nothing after a pass', () => {
    expect(lastStone('B[1,2];W[3,4]')).toEqual({ color: 'W', row: 3, col: 4 })
    expect(lastStone('B[1,2];W[pass]')).toBeNull()
  })
})
