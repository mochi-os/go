// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { createFileRoute } from '@tanstack/react-router'
import { GoStats } from '@/features/go/stats'

export const Route = createFileRoute('/_authenticated/stats')({
  // The opponent whose games are listed. Without one it is the whole record.
  validateSearch: (search: Record<string, unknown>): { opponent?: string } =>
    typeof search.opponent === 'string' ? { opponent: search.opponent } : {},
  component: GoStats,
})
