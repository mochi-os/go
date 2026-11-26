// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { i18n } from '@lingui/core'
import { I18nProvider } from '@lingui/react'
import { renderToStaticMarkup } from 'react-dom/server'
import { beforeAll, describe, expect, it } from 'vitest'
import type { GameMessage } from '@/api/games'
import { MoveLine } from './move-line'

// No catalogue is loaded, so every message reads as its English source.
beforeAll(() => {
  i18n.load('en', {})
  i18n.activate('en')
})

function row(fields: Partial<GameMessage>): GameMessage {
  return {
    id: 'm1',
    game: 'g1',
    member: 'b1',
    name: 'Bob',
    body: 'D4',
    type: 'move',
    created: 0,
    ...fields,
  }
}

function line(message: GameMessage, isSent: boolean): string {
  return renderToStaticMarkup(
    <I18nProvider i18n={i18n}>
      <MoveLine message={message} isSent={isSent} />
    </I18nProvider>
  ).replace(/<[^>]+>/g, '')
}

describe('MoveLine', () => {
  it('words a marked pass as its own sentence', () => {
    expect(line(row({ event: 'pass', body: 'Pass' }), false)).toBe('Bob passed')
    expect(line(row({ event: 'pass', body: 'Pass' }), true)).toBe('You passed')
  })

  it('reads the marker, not the stored word', () => {
    expect(line(row({ event: 'pass', body: '' }), false)).toBe('Bob passed')
  })

  it('still words a row stored before the marker', () => {
    expect(line(row({ body: 'Pass' }), false)).toBe('Bob passed')
  })

  it('names the point of a stone', () => {
    expect(line(row({ body: 'D4' }), false)).toBe('Bob played D4')
    expect(line(row({ body: 'D4' }), true)).toBe('You played D4')
  })
})
