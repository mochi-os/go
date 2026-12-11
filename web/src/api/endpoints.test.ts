// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
// The draw and score actions are each a two-segment path under the game, and
// the game id stays in its own segment.
import { describe, expect, it, vi } from 'vitest'
import endpoints from './endpoints'

// The path helper itself, without the rest of the library, which needs a DOM.
vi.mock(
  '@mochi/web',
  async () => await import('@mochi/web/lib/request-path.ts')
)

const GAME = '0193a1b2c3d4e5f60718293a4b5c6d7e'
// Core keeps an encoded slash inside its segment, so only the dot segments
// and the empty id are refused.
const REFUSED = ['.', '..', '']

describe('game endpoints', () => {
  const builders = {
    drawOffer: [endpoints.game.drawOffer, `/${GAME}/-/draw/offer`],
    drawAccept: [endpoints.game.drawAccept, `/${GAME}/-/draw/accept`],
    drawDecline: [endpoints.game.drawDecline, `/${GAME}/-/draw/decline`],
    scoreAccept: [endpoints.game.scoreAccept, `/${GAME}/-/score/accept`],
    scoreResume: [endpoints.game.scoreResume, `/${GAME}/-/score/resume`],
  } as const

  it.each(Object.entries(builders))('%s keeps a game id as is', (_, entry) => {
    const [build, expected] = entry
    expect(build(GAME)).toBe(expected)
  })

  it.each(Object.entries(builders))('%s refuses a hostile id', (_, entry) => {
    const [build] = entry
    for (const id of REFUSED) expect(() => build(id)).toThrow()
  })

  it.each(Object.entries(builders))(
    '%s keeps a climb in an id inside the one segment',
    (_, entry) => {
      const [build, expected] = entry
      expect(build('../delete')).toBe(
        expected.replace(`/${GAME}/`, '/..%2Fdelete/')
      )
    }
  )
})
