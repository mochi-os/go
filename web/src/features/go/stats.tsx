// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { useMemo } from 'react'
import { useSearch } from '@tanstack/react-router'
import { useLingui } from '@lingui/react/macro'
import { GameStatsPage, summariseGames, useAuthStore } from '@mochi/web'
import { isLiveStatus, type Game } from '@/api/games'
import { useGamesQuery } from '@/hooks/useGames'

export function GoStats() {
  const { t } = useLingui()
  const gamesQuery = useGamesQuery()
  const { identity: me } = useAuthStore()
  const { opponent } = useSearch({ from: '/_authenticated/stats' })

  const stats = useMemo(() => {
    const games: Game[] = gamesQuery.data?.games ?? []
    return summariseGames(
      games.map((game) => {
        const mine = game.identity === me
        return {
          id: game.id,
          status: game.status,
          winner: game.winner,
          updated: game.updated,
          opponents: [
            mine
              ? { id: game.opponent, name: game.opponent_name }
              : { id: game.identity, name: game.identity_name },
          ],
        }
      }),
      me ?? '',
      (record) => isLiveStatus(record.status)
    )
  }, [gamesQuery.data?.games, me])

  return (
    <GameStatsPage
      title={t`Statistics`}
      stats={stats}
      opponentId={opponent}
      isLoading={gamesQuery.isLoading || !me}
      error={gamesQuery.error}
      onRetry={gamesQuery.refetch}
      labels={{
        played: t`Played`,
        won: t`Won`,
        lost: t`Lost`,
        drawn: t`Drawn`,
        opponent: t`Opponent`,
        date: t`Date`,
        result: t`Result`,
        back: t`Statistics`,
        empty: t`No completed games`,
      }}
    />
  )
}
