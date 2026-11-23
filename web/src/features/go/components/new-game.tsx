// Copyright © 2026 Mochisoft OÜ
// SPDX-License-Identifier: AGPL-3.0-only
// This file is part of Mochi, licensed under the GNU AGPL v3 with the
// Mochi Application Interface Exception - see license.txt and license-exception.md.
import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from '@tanstack/react-router'
import { Trans, useLingui } from '@lingui/react/macro'
import {
  Button,
  GameNewGameDialog,
  Input,
  Label,
  cn,
  getErrorMessage,
  toast,
  type Person,
} from '@mochi/web'
import { useSidebarContext } from '@/context/sidebar-context'
import { useNewGameFriendsQuery, useCreateGameMutation } from '@/hooks/useGames'

// The chosen option of a group: an outline button with the primary tint, so
// the dialog's one solid button stays its primary action. The dark and hover
// tints replace the outline variant's own backgrounds for those states.
const SELECTED_OPTION =
  'bg-primary/10 text-primary hover:bg-primary/15 dark:bg-primary/10'

const BOARD_SIZES = [
  { value: 9, label: '9×9' },
  { value: 13, label: '13×13' },
  { value: 19, label: '19×19' },
] as const

const KOMI_PRESETS = [
  { value: '6.5', label: '6.5' },
  { value: '7.5', label: '7.5' },
  { value: '0', label: '0' },
] as const

export function NewGame() {
  const { t } = useLingui()
  const navigate = useNavigate()
  const { newGameDialogOpen: open, closeNewGameDialog } = useSidebarContext()
  const onOpenChange = (isOpen: boolean) => {
    if (!isOpen) closeNewGameDialog()
  }
  const [selectedFriend, setSelectedFriend] = useState<string>('')
  const [boardSize, setBoardSize] = useState<number>(19)
  const [komi, setKomi] = useState<string>('6.5')

  const { data, isLoading, error, refetch } = useNewGameFriendsQuery({
    enabled: open,
  })

  const createGameMutation = useCreateGameMutation({
    onSuccess: (data) => {
      onOpenChange(false)
      if (data.id) {
        navigate({ to: '/$gameId', params: { gameId: data.id } })
        toast.success(t`Game created`)
      }
    },
    onError: (error) => {
      toast.error(getErrorMessage(error, t`Failed to create game`))
    },
  })

  const friends = useMemo(() => data?.friends ?? [], [data?.friends])

  const friendsAsPeople: Person[] = useMemo(
    () => friends.map((f) => ({ id: f.id, name: f.name })),
    [friends]
  )

  const komiError = useMemo(() => {
    const v = Number.parseFloat(komi)
    if (Number.isNaN(v)) return t`Enter a valid number`
    if (v < 0 || v > 10) return t`Must be between 0 and 10`
    return null
  }, [komi, t])

  const handleCreateGame = () => {
    if (!selectedFriend) {
      toast.error(t`Please select a friend`)
      return
    }
    const komiValue = Number.parseFloat(komi)
    createGameMutation.mutate({
      opponent: selectedFriend,
      boardSize,
      komi: komiValue,
    })
  }

  useEffect(() => {
    if (!open) {
      setSelectedFriend('')
      setBoardSize(19)
      setKomi('6.5')
    }
  }, [open])

  return (
    <GameNewGameDialog
      open={open}
      onOpenChange={onOpenChange}
      friends={friendsAsPeople}
      isLoading={isLoading}
      error={error}
      onRetry={refetch}
      mode='single'
      value={selectedFriend}
      onChange={(value) => setSelectedFriend(value as string)}
      canSubmit={
        !!selectedFriend && !komiError && !createGameMutation.isPending
      }
      isSubmitting={createGameMutation.isPending}
      onSubmit={handleCreateGame}
      options={
        <>
          <div className='space-y-2'>
            <Label>
              <Trans>Board size</Trans>
            </Label>
            <div className='flex gap-2'>
              {BOARD_SIZES.map((size) => (
                <Button
                  key={size.value}
                  type='button'
                  variant='outline'
                  size='sm'
                  aria-pressed={boardSize === size.value}
                  onClick={() => setBoardSize(size.value)}
                  className={cn(
                    'flex-1',
                    boardSize === size.value && SELECTED_OPTION
                  )}
                >
                  {size.label}
                </Button>
              ))}
            </div>
          </div>

          <div className='space-y-2'>
            <Label htmlFor='komi-input'>
              <Trans>Komi</Trans>
            </Label>
            <div className='flex items-center gap-2'>
              {KOMI_PRESETS.map((preset) => (
                <Button
                  key={preset.value}
                  type='button'
                  variant='outline'
                  size='sm'
                  aria-pressed={komi === preset.value}
                  className={cn(
                    'shrink-0',
                    komi === preset.value && SELECTED_OPTION
                  )}
                  onClick={() => setKomi(preset.value)}
                >
                  {preset.label}
                </Button>
              ))}
              <Input
                id='komi-input'
                type='number'
                step='0.5'
                min='0'
                max='10'
                value={komi}
                onChange={(e) => setKomi(e.target.value)}
                aria-describedby={komiError ? 'komi-error' : undefined}
                className='flex-1'
              />
            </div>
            {komiError && (
              <p id='komi-error' className='text-destructive text-xs'>
                {komiError}
              </p>
            )}
          </div>
        </>
      }
      labels={{
        title: <Trans>New game</Trans>,
        description: <Trans>Start a new Go game</Trans>,
        opponentLabel: <Trans>Choose opponent</Trans>,
        emptyTitle: <Trans>No friends yet</Trans>,
        emptyHint: (
          <Trans>Add friends in the People app to start playing</Trans>
        ),
        addFriends: <Trans>Add friends</Trans>,
        placeholder: t`Select a friend`,
        emptyMessage: t`No friends found`,
        cancel: <Trans>Cancel</Trans>,
        submit: t`Start game`,
      }}
    />
  )
}
