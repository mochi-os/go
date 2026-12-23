// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { describe, expect, it } from 'vitest'
import { pressPoint } from './tap-to-place'

const point = { row: 3, col: 3, fen: 'a' }

describe('pressPoint', () => {
  it('plays at once with a mouse', () => {
    expect(pressPoint(null, point, 'mouse')).toBe('play')
  })

  it.each(['touch', 'pen'])('shows the stone first with %s', (pointer) => {
    expect(pressPoint(null, point, pointer)).toBe('show')
    expect(pressPoint(point, point, pointer)).toBe('play')
  })

  it('moves the shown stone when another point is tapped', () => {
    expect(pressPoint({ ...point, col: 4 }, point, 'touch')).toBe('show')
    expect(pressPoint({ ...point, row: 4 }, point, 'touch')).toBe('show')
  })

  it('forgets a stone shown on an earlier position', () => {
    expect(pressPoint({ ...point, fen: 'b' }, point, 'touch')).toBe('show')
  })
})
