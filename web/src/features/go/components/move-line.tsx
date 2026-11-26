// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { Trans, useLingui } from '@lingui/react/macro'
import type { GameMessage } from '@/api/games'

interface MoveLineProps {
  message: GameMessage
  isSent: boolean
}

/** One row of the move log: a pass in its own sentence, a stone by its point. */
export function MoveLine({ message, isSent }: MoveLineProps) {
  const { t } = useLingui()

  // The server marks a pass with its event; rows stored before the marker
  // carry only the body "Pass". "You" takes its own sentence, since in many
  // languages the verb agrees with its subject.
  if (message.event === 'pass' || message.body === 'Pass') {
    const name = message.name
    return isSent ? t`You passed` : t`${name} passed`
  }

  // Board coordinates are language-neutral.
  const moveLabel = message.body
  const subject = isSent ? t`You` : message.name
  return (
    <Trans>
      {subject} played <span className='font-mono'>{moveLabel}</span>
    </Trans>
  )
}
