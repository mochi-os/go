// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.

// A stone cannot be taken back, and on a phone a 19×19 point is smaller than a
// fingertip. So a tap shows the stone, and a second tap on it plays it. A
// mouse shows where it points before the press, and plays at once.

export interface ShownStone {
  row: number
  col: number
  /** The position it was shown on. A later one has moved on without it. */
  fen: string
}

/** What a press on a legal point does: play there, or show the stone first. */
export function pressPoint(
  shown: ShownStone | null,
  point: ShownStone,
  pointer: string
): 'play' | 'show' {
  if (pointer === 'mouse') return 'play'
  return shown !== null &&
    shown.row === point.row &&
    shown.col === point.col &&
    shown.fen === point.fen
    ? 'play'
    : 'show'
}
